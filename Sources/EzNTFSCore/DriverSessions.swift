import Darwin
import Foundation

final class DriverSessions: @unchecked Sendable {
    static let service = DriverSessions(directory: SystemDriver.support, requireProtectedPath: true)

    private struct Session {
        let target: ExternalVolume
        let uid: uid_t
        let path: String
        let process: DriverSupervisor
        let recoveryRecord: RecoveryGate.Record
        var fileSystemID: Data?

        func matches(_ volume: ExternalVolume) -> Bool {
            target.connection == volume.connection && target.partition == volume.partition
                && target.fingerprint == volume.fingerprint && target.wholeDisk == volume.wholeDisk
        }

        func manages(_ mount: VolumeMount) -> Bool {
            process.isReady && path == mount.path && fileSystemID != nil && fileSystemID == mount.fileSystemID
        }
    }

    private let recovery: RecoveryGate
    private let boot: UUID?
    private let lock = NSLock()
    private var active: [UInt64: [Session]] = [:]
    var hasActiveSessions: Bool { lock.withLock { !active.isEmpty } }
    private var unknown: EZError { EZError(Disks.ejectUnconfirmedMessage) }

    init(directory: URL, requireProtectedPath: Bool = false,
         boot: UUID? = MountedTransferSize.boot.flatMap(UUID.init(uuidString:))) {
        recovery = RecoveryGate(directory: directory, requireProtectedPath: requireProtectedPath)
        self.boot = boot
    }

    private func bootID() throws -> UUID {
        guard let boot else { throw unknown }
        return boot
    }

    private func checked(_ id: UInt64, uid: uid_t) throws -> [Session] {
        let list = active[id] ?? []
        guard list.allSatisfy({ $0.uid == uid }) else { throw unknown }
        if list.contains(where: { $0.process.reportedIOFailure }) {
            throw EZError(Disks.ejectWriteFailureMessage)
        }
        if list.contains(where: { $0.process.failure != nil && !$0.process.confirmedUnopened }) { throw unknown }
        return list
    }

    func status(_ id: UInt64, uid: uid_t) throws {
        try lock.withLock {
            let group = try checked(id, uid: uid)
            let state = try recovery.snapshot()
            let boot = try bootID()
            let expected = Set(group.map(\.recoveryRecord.version))
            let current = Set(state.records.filter { $0.boot == boot && $0.sessionConnection == id }.map(\.version))
            guard !state.hasLegacyEntries, expected == current else { throw EZError(Disks.pendingRecoveryMessage) }
        }
    }

    /// The block-storage object has disappeared. Only a complete clean exit or
    /// explicit unopened result can retire its records. The client may recheck
    /// while a still-running driver drains its final status.
    func statusAfterDisconnect(_ id: UInt64, partitionConnection: UInt64? = nil, uid: uid_t) throws {
        try lock.withLock {
            let group = try checked(id, uid: uid)
            func includes(_ session: Session) -> Bool {
                partitionConnection == nil || session.target.connection == partitionConnection
            }
            for session in group where includes(session) && session.process.hasExited {
                if !session.process.confirmedUnopened { try verifyExit(session.process) }
                try retire(session)
            }
            let remaining = try checked(id, uid: uid)
            let state = try recovery.snapshot()
            let expected = Set(remaining.map(\.recoveryRecord.version))
            let boot = try bootID()
            let current = Set(state.records.filter { $0.boot == boot && $0.sessionConnection == id }.map(\.version))
            guard !state.hasLegacyEntries, expected == current else { throw EZError(Disks.pendingRecoveryMessage) }
            guard !remaining.contains(where: includes) else { throw EZError(Disks.disconnectPendingMessage) }
        }
    }

    @discardableResult
    func status(_ target: ExternalVolume, uid: uid_t, confirmingMount: Bool = false) throws -> Int64 {
        try lock.withLock {
            let id = target.storageConnection
            let group = try checked(id, uid: uid)
            try reapExited(except: id)
            try recovery.check(target, boot: bootID(), trusting: group.map(\.recoveryRecord))

            if let index = group.firstIndex(where: { $0.matches(target) }) {
                let session = group[index]
                if session.fileSystemID == nil {
                    if session.process.hasExited {
                        if session.process.confirmedUnopened || session.process.failure == nil {
                            try retire(session)
                            if target.mount?.kind == "macfuse" { throw unknown }
                            throw EZError(Mounting.confirmationEndedMessage)
                        }
                        throw unknown
                    }
                    // The live target came from the kernel's mount table keyed by the
                    // verified partition. Bind only our original foreground launch.
                    guard let mount = target.mount, mount.kind == "macfuse" else {
                        throw EZError(Mounting.confirmationPendingMessage)
                    }
                    guard mount.path == session.path, let fsid = mount.fileSystemID else { throw unknown }
                    guard let batchBytes = session.process.liveBatchBytes else {
                        _ = try checked(id, uid: uid)
                        throw EZError(Mounting.confirmationPendingMessage)
                    }
                    active[id]?[index].fileSystemID = fsid
                    return mount.readOnly ? 0 : batchBytes
                }
                if let mount = target.mount, session.manages(mount), let batchBytes = session.process.liveBatchBytes {
                    return mount.readOnly ? 0 : batchBytes
                }
                if confirmingMount, target.mount?.kind != "macfuse" {
                    if session.process.hasExited, session.process.failure == nil {
                        try retire(session)
                        throw EZError(Mounting.confirmationEndedMessage)
                    }
                    throw EZError(Mounting.confirmationPendingMessage)
                }
            }
            if target.isWritable { throw unknown }
            if confirmingMount {
                if target.mount?.kind == "macfuse" { throw unknown }
                throw EZError(Mounting.confirmationEndedMessage)
            }
            return 0
        }
    }

    private func retire(_ session: Session) throws {
        let id = session.target.storageConnection
        guard var group = active[id], group.contains(where: { $0.process === session.process }) else { throw unknown }
        try recovery.retire(session.recoveryRecord)
        group.removeAll { $0.process === session.process }
        active[id] = group.isEmpty ? nil : group
    }

    private func reapExited(except storageConnection: UInt64) throws {
        // Finder can unmount outside ezNTFS. Retire only drivers whose complete
        // protocol and exit status prove a clean close or that no writer opened.
        let exited = active.values.flatMap { $0 }.filter {
            $0.target.storageConnection != storageConnection && $0.process.hasExited
        }
        for session in exited where session.process.confirmedUnopened || (try? verifyExit(session.process)) != nil {
            try retire(session)
        }
    }

    private func verifyExit(_ process: DriverSupervisor) throws {
        do { try process.waitForCleanExit(timeout: 10) }
        catch {
            throw EZError(process.reportedIOFailure ? Disks.ejectWriteFailureMessage : Disks.ejectUnconfirmedMessage)
        }
    }

    func launch(_ target: ExternalVolume, uid: uid_t, path: String, ntfsSerial: UInt64? = nil,
                start: () throws -> DriverSupervisor) throws -> DriverSupervisor {
        try lock.withLock {
            let id = target.storageConnection
            let previous = try checked(id, uid: uid)
            let boot = try bootID()
            try reapExited(except: id)
            try recovery.check(target, boot: boot, trusting: previous.map(\.recoveryRecord))
            for old in previous where old.target.partition == target.partition {
                if !old.process.confirmedUnopened { try verifyExit(old.process) }
                try retire(old)
            }
            let record = try recovery.arm(target, boot: boot, ntfsSerial: ntfsSerial)
            let process: DriverSupervisor
            do { process = try start() }
            catch {
                // DriverSupervisor throws only before a process has started.
                try recovery.retire(record)
                throw error
            }
            active[id, default: []].append(Session(target: target, uid: uid, path: path, process: process,
                                                   recoveryRecord: record))
            return process
        }
    }

    /// Opens a verification review for armed records on a reconnected volume.
    /// No in-memory session may still be running for that storage connection:
    /// the gate is only for records whose writer has ended (e.g. after a
    /// service restart or USB disconnect). Native read-only mount is required.
    func beginVerification(_ target: ExternalVolume, boot: UUID, observedSerial: UInt64?) throws -> RecoveryGate.Review {
        try lock.withLock {
            let id = target.storageConnection
            guard active[id]?.isEmpty != false, target.hasConfirmedNativeReadOnlyMount else {
                throw EZError(Disks.pendingRecoveryMessage)
            }
            return try recovery.beginReview(target, boot: boot, observedSerial: observedSerial)
        }
    }

    /// Re-checks the review is still current, re-confirms identity through the
    /// supplied closure, then archives the protection records. Identity drift,
    /// a second disconnect, or a vanished record fails closed.
    func completeVerification(_ review: RecoveryGate.Review, boot: UUID,
                              target: ExternalVolume, observedSerial: UInt64?,
                              confirm: (ExternalVolume) throws -> ExternalVolume = Disks.confirm) throws {
        try lock.withLock {
            let reviewed = review.recordVersions
            let prior = active.values.flatMap { $0 }.filter { reviewed.contains($0.recoveryRecord.version) }
            guard prior.allSatisfy({ $0.process.hasExited }) else {
                throw EZError(Disks.recoveryWriterBusyMessage)
            }
            try recovery.completeReview(review, boot: boot, target: target, observedSerial: observedSerial) {
                try confirm(target)
            }
            // Those records were durably archived by the review. Do not leave
            // stale failed sessions in memory or discard any unreviewed sibling.
            for id in Array(active.keys) {
                let remaining = (active[id] ?? []).filter { !reviewed.contains($0.recoveryRecord.version) }
                active[id] = remaining.isEmpty ? nil : remaining
            }
        }
    }

    func unopened(_ target: ExternalVolume, process: DriverSupervisor) throws {
        try lock.withLock {
            guard process.confirmedUnopened,
                  let old = active[target.storageConnection]?.first(where: { $0.process === process }) else { throw unknown }
            try retire(old)
        }
    }

    func bind(_ target: ExternalVolume, process: DriverSupervisor, mount: VolumeMount) throws {
        try lock.withLock {
            let id = target.storageConnection
            guard let i = active[id]?.firstIndex(where: { $0.process === process && $0.path == mount.path }),
                  mount.kind == "macfuse", let fsid = mount.fileSystemID, process.isReady else { throw unknown }
            active[id]?[i].fileSystemID = fsid
        }
    }

    // The caller holds the service operation lock through identity checks, both
    // diskutil operations and final verification. Never force an unmount.
    func eject(_ target: ExternalVolume, uid: uid_t, mounts: () throws -> [String: VolumeMount],
               unmount: () throws -> Void, ejectDisk: () throws -> Void) throws {
        try lock.withLock {
            let id = target.storageConnection
            let group = try checked(id, uid: uid)
            try reapExited(except: id)
            try recovery.check(target, boot: bootID(), trusting: group.map(\.recoveryRecord), wholeDisk: true)
            guard group.allSatisfy({ $0.target.wholeDisk == target.wholeDisk }),
                  !group.isEmpty || target.fileSystemConfirmed else { throw unknown }
            func onDisk() throws -> [String: VolumeMount] {
                try mounts().filter { $0.key == target.wholeDisk || $0.key.hasPrefix(target.wholeDisk + "s") }
            }
            let before = try onDisk()
            for (partition, mount) in before where mount.kind == "macfuse" {
                guard group.contains(where: { $0.target.partition == partition && $0.manages(mount) }) else { throw unknown }
            }
            if !group.isEmpty {
                do { if !before.isEmpty { try unmount() } }
                catch {
                    // An unmount may have released only some siblings. Keep all records for retry.
                    _ = try checked(id, uid: uid)
                    let after = try? onDisk()
                    let unchanged = after.map { mounts in
                        mounts.count == before.count && before.allSatisfy { partition, mount in
                            mounts[partition]?.matchesMount(mount) == true
                        }
                    } == true
                    let detail = error.localizedDescription
                    let lower = detail.lowercased()
                    if unchanged, group.allSatisfy({ session in
                        before[session.target.partition].map(session.manages) == true
                    }), lower.contains("busy") || lower.contains("dissented") || lower.contains("in use") {
                        throw EZError("\(Disks.ejectBusyMessage)\n\(detail)")
                    }
                    throw error
                }
                for s in group { try verifyExit(s.process) }
                guard try onDisk().isEmpty else { throw unknown }
            }
            try ejectDisk()
            for s in group { try retire(s) }
        }
    }
}

extension MountedDisk {
    func sessionMount() throws -> VolumeMount {
        var fs = statfs()
        guard statfs(path, &fs) == 0, fileSystemString(fs.f_mntfromname) == source,
              fileSystemString(fs.f_mntonname) == path, fileSystemString(fs.f_fstypename) == kind else {
            throw EZError(Disks.ejectUnconfirmedMessage)
        }
        var mount = VolumeMount(path: path, kind: kind, readOnly: readOnly)
        mount.fileSystemID = withUnsafeBytes(of: fs.f_fsid) { Data($0) }
        return mount
    }
}
