@testable import EzNTFSCore
import Darwin
import Foundation
import Testing

@Suite(.serialized)
struct DriverSessionTests {
    private let env = ProcessInfo.processInfo.environment
    private let boot = UUID()
    private let fm = FileManager.default
    private func target(_ n: UInt64, mount: VolumeMount? = nil) -> ExternalVolume {
        ExternalVolume(connection: n, deviceConnection: 1000,
            fingerprint: DiskFingerprint(serial: "image", vendor: 0, product: 0, partitionOffset: n, partitionBytes: 0),
            partition: "disk999s\(n)", wholeDisk: "disk999", name: "Test", mount: mount, fileSystemConfirmed: true)
    }
    private func directory() throws -> URL {
        let root = URL(fileURLWithPath: "/private/tmp/ezsector.\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return root
    }

    private func expectStatusError(_ message: String, _ status: () throws -> Int64) throws {
        do {
            _ = try status()
            Issue.record("Unexpected successful mount status")
        } catch let error as EZError {
            #expect(error.message == message)
        }
    }

    @Test func siblingFailureAndRestartCannotAuthorizeEject() throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let sessions = DriverSessions(directory: root, boot: boot)
        #expect(!sessions.hasActiveSessions)
        for n: UInt64 in [1,2] {
            let child = try sessions.launch(target(n), uid: getuid(), path: "mock", ntfsSerial: n) {
                try DriverSupervisor(executable: "/bin/sh", arguments: ["-c",
                    "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 \(n == 1 ? "DONE" : "ERROR")'"])
            }
            _ = try? child.waitForCleanExit()
        }
        // A dead driver may still carry a write failure. The service must keep
        // those in-memory sessions even when there are no live driver processes.
        #expect(sessions.hasActiveSessions)
        for manager in [sessions, DriverSessions(directory: root, boot: boot)] {
            #expect(throws: EZError.self) {
                try manager.eject(target(1), uid: getuid(), mounts: { [:] },
                                  unmount: { Issue.record("Unexpected unmount") },
                                  ejectDisk: { Issue.record("Unexpected eject") })
            }
        }
    }

    @Test func unmanagedSiblingIsRejected() throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        #expect(throws: EZError.self) {
            try DriverSessions(directory: root, boot: boot).eject(target(1), uid: getuid(), mounts: {
                ["disk999s2": VolumeMount(path: "mock", kind: "macfuse", readOnly: false)]
            }, unmount: { Issue.record("Unexpected unmount") }, ejectDisk: { Issue.record("Unexpected eject") })
        }
    }

    @Test(arguments: [true, false])
    func disconnectWaitsForFinalDriverStatus(clean: Bool) throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let stop = root.appendingPathComponent("stop")
        let sessions = DriverSessions(directory: root, boot: boot)
        let volume = target(1)
        let process = try sessions.launch(volume, uid: getuid(), path: "mock", ntfsSerial: 1) {
            try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", """
                echo 'EZNTFS/1 READY'
                while [ ! -f "$1" ]; do sleep 0.02; done
                printf 'EZNTFS/1 %s\\n' "$2"
                """, "driver", stop.path, clean ? "DONE" : "ERROR"])
        }
        defer { try? Data().write(to: stop); _ = try? process.waitForCleanExit(timeout: 2) }
        #expect(throws: EZError.self) {
            do { try sessions.statusAfterDisconnect(volume.deviceConnection, uid: getuid()) }
            catch { #expect(error.localizedDescription == Disks.disconnectPendingMessage); throw error }
        }
        try Data().write(to: stop)
        _ = try? process.waitForCleanExit(timeout: 2)
        let gate = RecoveryGate(directory: root, requireProtectedPath: false)
        if clean {
            try sessions.statusAfterDisconnect(volume.deviceConnection, uid: getuid())
            #expect(try gate.snapshot().records.isEmpty)
            #expect(!sessions.hasActiveSessions)
        } else {
            #expect(throws: EZError.self) { try sessions.statusAfterDisconnect(volume.deviceConnection, uid: getuid()) }
            #expect(try gate.snapshot().records.count == 1)
        }
    }

    @Test func busyEjectIsRetryableOnlyWhenEveryManagedMountRemainsLive() throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let stop = root.appendingPathComponent("stop")
        let sessions = DriverSessions(directory: root, boot: boot)
        var mount = VolumeMount(path: "mock", kind: "macfuse", readOnly: false)
        mount.fileSystemID = Data([1, 2, 3])
        let volume = target(1, mount: mount)
        let ready = DispatchSemaphore(value: 0)
        let process = try sessions.launch(volume, uid: getuid(), path: mount.path, ntfsSerial: 1) {
            try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", """
                echo 'EZNTFS/1 READY'
                while [ ! -f "$1" ]; do sleep 0.02; done
                echo 'EZNTFS/1 DONE'
                """, "driver", stop.path], onReady: { ready.signal() })
        }
        defer { try? Data().write(to: stop); _ = try? process.waitForCleanExit(timeout: 2) }
        try #require(ready.wait(timeout: .now() + .seconds(2)) == .success)
        try sessions.bind(volume, process: process, mount: mount)
        var mounts = [volume.partition: mount]
        for partial in [false, true] {
            do {
                try sessions.eject(volume, uid: getuid(), mounts: { mounts }, unmount: {
                    if partial { mounts.removeAll() }
                    throw EZError("Resource busy")
                }, ejectDisk: { Issue.record("Unexpected physical eject") })
                Issue.record("Unexpected successful eject")
            } catch {
                #expect(error.localizedDescription.hasPrefix(Disks.ejectBusyMessage) == !partial)
            }
        }
        #expect(try RecoveryGate(directory: root, requireProtectedPath: false).snapshot().records.count == 1)
    }

    @Test(arguments: [false, true])
    func lateConfirmationRequiresLiveDriverAndSameMount(reportIOFailure: Bool) throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let start = root.appendingPathComponent("start")
        let stop = root.appendingPathComponent("stop")
        let sessions = DriverSessions(directory: root, boot: boot)
        let path = root.appendingPathComponent("mount").path
        let uid = getuid()
        let ready = DispatchSemaphore(value: 0)
        let process = try sessions.launch(target(1), uid: uid, path: path, ntfsSerial: 1) {
            try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", """
                while [ ! -f "$1" ]; do sleep 0.02; done
                printf 'EZNTFS/1 READY 536870912\\n'
                while [ ! -f "$2" ]; do sleep 0.02; done
                printf 'EZNTFS/1 %s\\n' "$3"
                """, "driver", start.path, stop.path, reportIOFailure ? "ERROR" : "DONE"],
                batchAllocation: true, onReady: { ready.signal() })
        }
        defer {
            _ = fm.createFile(atPath: start.path, contents: Data())
            _ = fm.createFile(atPath: stop.path, contents: Data())
            _ = try? process.waitForCleanExit(timeout: 2)
        }
        var mount = VolumeMount(path: path, kind: "macfuse", readOnly: false)
        mount.fileSystemID = Data([1, 2])
        let mounted = target(1, mount: mount)
        try expectStatusError(Mounting.confirmationPendingMessage) {
            try sessions.status(target(1), uid: uid, confirmingMount: true)
        }
        try expectStatusError(Mounting.confirmationPendingMessage) {
            try sessions.status(mounted, uid: uid, confirmingMount: true)
        }
        try Data().write(to: start)
        try #require(ready.wait(timeout: .now() + .seconds(2)) == .success)
        try #require(process.isReady)
        try expectStatusError(Disks.ejectUnconfirmedMessage) {
            try sessions.status(target(2, mount: mount), uid: uid, confirmingMount: true)
        }
        try expectStatusError(Disks.ejectUnconfirmedMessage) {
            try sessions.status(mounted, uid: uid &+ 1, confirmingMount: true)
        }
        var wrongPath = VolumeMount(path: path + "-other", kind: "macfuse", readOnly: false)
        wrongPath.fileSystemID = mount.fileSystemID
        try expectStatusError(Disks.ejectUnconfirmedMessage) {
            try sessions.status(target(1, mount: wrongPath), uid: uid, confirmingMount: true)
        }
        if reportIOFailure {
            try Data().write(to: stop)
            _ = try? process.waitForCleanExit(timeout: 2)
            try #require(process.reportedIOFailure)
            try expectStatusError(Disks.ejectWriteFailureMessage) {
                try sessions.status(mounted, uid: uid, confirmingMount: true)
            }
        } else {
            #expect(try sessions.status(mounted, uid: uid, confirmingMount: true) == 536_870_912)
            mount.fileSystemID = Data([3, 4])
            try expectStatusError(Disks.ejectUnconfirmedMessage) {
                try sessions.status(target(1, mount: mount), uid: uid, confirmingMount: true)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_STATUS_DRIVER"] != nil),
          arguments: [512,4096])
    func supervisedImages(sector: Int) throws {
        let modes = env["EZNTFS_STATUS_FAULTS"] == "1" ? ["healthy", "write", "sync", "late", "close"] : ["healthy"]
        for mode in modes { try exercise(sector, mode) }
    }

    private func exercise(_ sector: Int, _ mode: String) throws {
        try #require(geteuid() != 0)
        let driver = try #require(env["EZNTFS_STATUS_DRIVER"])
        let templates = try #require(env["EZNTFS_STATUS_FIXTURES"])
        let root = try directory()
        let image = root.appendingPathComponent("\(sector).img")
        let path = root.appendingPathComponent("mount", isDirectory: true)
        let template = URL(fileURLWithPath: templates).appendingPathComponent(image.lastPathComponent)
        try #require(try fm.attributesOfItem(atPath: template.path)[.type] as? FileAttributeType == .typeRegular)
        try fm.copyItem(at: template, to: image)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: image.path)
        try fm.createDirectory(at: path, withIntermediateDirectories: false)
        let sessions = DriverSessions(directory: root, boot: boot)
        let v = target(1)
        func mounted() throws -> [String: VolumeMount] {
            let current = try MountedDisk.at(path.path)
            if current.source != image.path { return [:] }
            return [v.partition: try current.sessionMount()]
        }
        func release() throws {
            // System workers may briefly hold a private fixture. Recheck its
            // source before each ordinary unmount. Never retry I/O failures.
            for attempt in 0...5 {
                try #require(try mounted().count == 1)
                do {
                    _ = try Tool.run("/sbin/umount", [path.path])
                    return
                } catch let error as EZError where attempt < 5 && error.message.contains("Resource busy") {
                    Thread.sleep(forTimeInterval: 0.3)
                }
            }
        }
        // Never recursively remove a path while it could be mounted.
        defer {
            if (try? mounted().count) == 1 { try? release() }
            if rmdir(path.path) == 0 { try? fm.removeItem(at: root) }
        }
        func start() throws {
            let serial = try NTFSIntegrity.volumeSerial(reader: RawDeviceReader(path: image.path).read)
            try Mounting.startDriver(driver, source: image.path, destination: path, label: "EZGATE",
                                      uid: getuid(), gid: getgid(), target: v, ntfsSerial: serial, sessions: sessions)
        }
        try start()
        let payload = Data(repeating: 0x79, count: 4_194_311)
        let file = path.appendingPathComponent("payload.bin")
        let fd = open(file.path, O_CREAT | O_EXCL | O_RDWR, 0o600)
        try #require(fd >= 0)
        func trigger(_ name: String) throws { try Data().write(to: root.appendingPathComponent("fail-" + name)) }
        do {
            defer { _ = close(fd) }
            if mode == "write" { try trigger("write") }
            let written = payload.withUnsafeBytes { pwrite(fd, $0.baseAddress!, $0.count, 0) }
            if mode == "write" { #expect(written < payload.count) }
            else { try #require(written == payload.count) }
            if mode == "sync" { try trigger("sync") }
            let rc = fsync(fd)
            if mode == "sync" { #expect(rc != 0) }
            if mode == "healthy" || mode == "late" || mode == "close" { try #require(rc == 0) }
        }
        if mode == "late" { try trigger("sync") }
        if mode == "close" { try trigger("close") }
        var unmountOK = false
        var physicalEjectRequested = false
        func eject() throws {
            try sessions.eject(v, uid: getuid(), mounts: mounted, unmount: {
                try release()
                unmountOK = true
            }, ejectDisk: { physicalEjectRequested = true })
        }
        if mode == "healthy" {
            var replaced = try mounted()
            replaced[v.partition]?.fileSystemID = Data()
            #expect(throws: EZError.self) {
                try sessions.eject(v, uid: getuid(), mounts: { replaced },
                    unmount: { Issue.record("Wrong filesystem") }, ejectDisk: { Issue.record("Wrong filesystem") })
            }
            #expect(throws: EZError.self) {
                try sessions.eject(v, uid: getuid(), mounts: mounted,
                    unmount: { throw EZError("busy") }, ejectDisk: { Issue.record("Volume busy") })
            }
            try eject()
            #expect(unmountOK && physicalEjectRequested)
            try start()
            #expect(try Data(contentsOf: file) == payload)
            try eject()
        } else {
            do { try eject(); Issue.record("Fault was acknowledged as successful") }
            catch { #expect(error.localizedDescription.hasPrefix(Disks.ejectWriteFailureMessage)) }
            #expect(!physicalEjectRequested)
            if mode == "late" || mode == "close" { #expect(unmountOK) }
            #expect(throws: EZError.self) { try sessions.status(v.deviceConnection, uid: getuid()) }
            #expect(throws: EZError.self) { try DriverSessions(directory: root, boot: boot).status(v.deviceConnection, uid: getuid()) }
        }
        print("image \(sector) \(mode) unmounted=\(unmountOK) ejectAllowed=\(physicalEjectRequested)")
    }
}
