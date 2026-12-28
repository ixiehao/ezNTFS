import Darwin
@testable import EzNTFSCore
import Foundation
import Testing

@Suite(.serialized)
struct CopyImageTests {
    #if EZNTFS_MONTEREY_PREVIEW
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"] != nil))
    func verifiesTheSameTestFileAfterRemounting() throws {
        let input = try #require(ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"])
        let base = URL(fileURLWithPath: try canonicalPath(FileManager.default.temporaryDirectory.path), isDirectory: true)
        let directory = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let image = directory.appendingPathComponent("test.img")
        let mount = directory.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let backing = try MountedDisk.at(mount.path)
        defer {
            do {
                try unmountTestImage(image, at: mount, backing: backing)
                try FileManager.default.removeItem(at: directory)
            } catch {
                Issue.record("Temporary image cleanup failed: \(error.localizedDescription)")
            }
        }
        _ = try Tool.run("/bin/cp", ["-c", input, image.path])
        try Mounting.mountImage(source: image.path, destination: mount, label: "EZNTFS-QA")
        let batch = try PreviewTestImage.writeSample(to: MountedDisk.at(mount.path))
        try unmountTestImage(image, at: mount, backing: backing)
        try Mounting.mountImage(source: image.path, destination: mount, label: "EZNTFS-QA")
        let remounted = try MountedDisk.at(mount.path)
        try PreviewTestImage.verifySample(in: batch, on: remounted)
        #expect(throws: (any Error).self) {
            try PreviewTestImage.verifySample(in: "../\(batch)", on: remounted)
        }
    }
    #endif

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_TEST_BATCH_ALLOCATION"] == "1"))
    func copiesFileAcrossAllocationBatches() throws {
        let environment = ProcessInfo.processInfo.environment
        let driver = try #require(environment["EZNTFS_TEST_DRIVER"])
        let fixture = try #require(environment["EZNTFS_TEST_IMAGE"])
        let base = URL(fileURLWithPath: try canonicalPath(FileManager.default.temporaryDirectory.path))
        let root = base.appendingPathComponent("ezntfs-batch-" + UUID().uuidString)
        let image = root.appendingPathComponent("fixture.img")
        let mount = root.appendingPathComponent("mount")
        let fs = FileManager.default
        try fs.createDirectory(at: mount, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let backing = try MountedDisk.at(root.path)
        defer {
            do {
                try unmountTestImage(image, at: mount, backing: backing)
                try fs.removeItem(at: root)
            } catch { Issue.record("Batch fixture cleanup failed: \(error.localizedDescription)") }
        }
        _ = try Tool.run("/bin/cp", ["-c", fixture, image.path])
        try Mounting.startDriver(driver, source: image.path, destination: mount, label: "EZNTFS-BATCH-QA",
                                 uid: getuid(), gid: getgid(), batchAllocation: true)
        let batchMiB = Int(environment["EZNTFS_TEST_BATCH_MIB"] ?? "64")
        try #require(batchMiB == 64 || batchMiB == 512)
        let batch = try #require(batchMiB) * 1_048_576
        let mounted = try MountedDisk.at(mount.path, batchBytes: Int64(batch))
        let stage = mount.appendingPathComponent(".ezntfs-\(UUID().uuidString.lowercased()).partial")
        try fs.createDirectory(at: stage, withIntermediateDirectories: false)
        let stageFile = stage.appendingPathComponent("probe.bin")
        let fd = open(stageFile.path, O_CREAT | O_EXCL | O_RDWR, 0o600)
        try #require(fd >= 0)
        do {
            defer { _ = close(fd) }
            try #require(ftruncate(fd, off_t(batch)) == 0)
            var info = stat()
            try #require(fstat(fd, &info) == 0)
            #expect(info.st_size == off_t(batch))
            #expect(info.st_blocks * 512 >= Int64(batch))
            var byte: UInt8 = 1
            #expect(pread(fd, &byte, 1, off_t(batch - 1)) == 1 && byte == 0)
        }
        try fs.removeItem(at: stage)

        let source = root.appendingPathComponent("video.bin")
        let payload = Data(repeating: 0xA5, count: batch + 1_048_576 + 37)
        try payload.write(to: source)
        let copy = try VerifiedCopy.run(sources: [source], directory: mount, expectedMount: mounted)
        #expect(copy.files == 1)
        #expect(try Data(contentsOf: copy.destination.appendingPathComponent("video.bin")) == payload)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"] != nil), arguments: TransferSize.allCases)
    func copyRemountAndMutationRegression(transferSize: TransferSize) async throws {
        let fixture = try #require(ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"])
        let base = URL(fileURLWithPath: try canonicalPath(FileManager.default.temporaryDirectory.path),
                       isDirectory: true)
        let root = base.appendingPathComponent("ezntfs-qa-" + UUID().uuidString, isDirectory: true)
        let target = root.appendingPathComponent("mount", isDirectory: true)
        let image = root.appendingPathComponent("fixture.img")
        let source = root.appendingPathComponent("source", isDirectory: true)
        let fs = FileManager.default
        try fs.createDirectory(at: target, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let backing = try MountedDisk.at(root.path)
        defer {
            do {
                try unmountTestImage(image, at: target, backing: backing)
                try fs.removeItem(at: root)
            } catch { Issue.record("Temporary image cleanup failed at \(root.path): \(error.localizedDescription)") }
        }
        try fs.createDirectory(at: source, withIntermediateDirectories: false)
        _ = try Tool.run("/bin/cp", ["-c", fixture, image.path])
        func attach() throws {
            try Mounting.mountImage(source: image.path, destination: target, label: "EZNTFS-QA",
                                    driver: ProcessInfo.processInfo.environment["EZNTFS_TEST_DRIVER"], transferSize: transferSize)
        }
        try attach()
        let mounted = try MountedDisk.at(target.path)
        #expect(mounted.transferSize == transferSize)

        let primary = source.appendingPathComponent("测试.txt")
        let orphan = source.appendingPathComponent("._独立文件")
        let collision = source.appendingPathComponent("._测试.txt")
        let data = Data(repeating: 65, count: 8 * 1_048_576 + 8192)
        try data.write(to: primary)
        try Data("literal file".utf8).write(to: orphan)
        let boundarySizes = [0, 1, 4095, 4 * 1_048_576 - 1, 4 * 1_048_576, 4 * 1_048_576 + 1]
        for size in boundarySizes {
            try Data(repeating: UInt8(truncatingIfNeeded: size), count: size)
                .write(to: source.appendingPathComponent("boundary-\(size).bin"))
        }
        _ = try Tool.run("/usr/bin/xattr", ["-w", "com.ezntfs.fixture", "metadata", primary.path])

        let first = try VerifiedCopy.run(sources: [source], directory: target, expectedMount: mounted)
        #expect(first.files == 2 + boundarySizes.count)
        let second = try VerifiedCopy.run(sources: [first.destination.appendingPathComponent("source")],
                                          directory: target, expectedMount: mounted)
        #expect(second.files == 2 + boundarySizes.count)

        // A batch containing only directories still needs a device sync and must
        // preserve the metadata of nested empty directories across remounts.
        let emptyTree = root.appendingPathComponent("empty-tree", isDirectory: true)
        let emptyChild = emptyTree.appendingPathComponent("nested", isDirectory: true)
        try fs.createDirectory(at: emptyChild, withIntermediateDirectories: true)
        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        _ = try Tool.run("/usr/bin/xattr", ["-w", "com.ezntfs.fixture", "directory metadata", emptyChild.path])
        for directory in [emptyChild, emptyTree] {
            try fs.setAttributes([.modificationDate: oldDate], ofItemAtPath: directory.path)
        }
        let emptyCopy = try VerifiedCopy.run(sources: [emptyTree], directory: target, expectedMount: mounted)
        #expect(emptyCopy.files == 0 && emptyCopy.bytes == 0 && emptyCopy.writeSeconds > 0)

        // An APFS companion can describe unrelated metadata even if its header is valid.
        let genuine = first.destination.appendingPathComponent("source/._测试.txt")
        try Data(contentsOf: genuine).write(to: collision)
        #expect(throws: EZError.self) {
            try VerifiedCopy.run(sources: [source], directory: target, expectedMount: mounted)
        }

        // macFUSE exposes the genuine sidecar as metadata; a literal collision must be rejected.
        try Data("literal collision".utf8).write(to: collision)
        for inputs in [[source], [collision, primary]] {
            #expect(throws: EZError.self) {
                try VerifiedCopy.run(sources: inputs, directory: target, expectedMount: mounted)
            }
        }
        try fs.removeItem(at: collision)

        let mutated = await Task.detached {
            try VerifiedCopy.run(sources: [primary], directory: target, expectedMount: mounted) { progress in
                guard progress.stage == .copying, progress.bytesDone == 0 else { return }
                do {
                    let handle = try FileHandle(forUpdating: primary)
                    defer { try? handle.close() }
                    var info = stat()
                    guard fstat(handle.fileDescriptor, &info) == 0 else { throw EZError("fstat") }
                    try handle.write(contentsOf: Data([66]))
                    var dates = [info.st_atimespec, info.st_mtimespec]
                    guard futimens(handle.fileDescriptor, &dates) == 0 else { throw EZError("futimens") }
                } catch { Issue.record("Fixture mutation failed: \(error)") }
            }
        }.result
        if case .success = mutated { Issue.record("Copy accepted a changed source with restored mtime.") }

        let shortSource = root.appendingPathComponent("truncated.bin")
        try data.write(to: shortSource)
        let shortTarget = target.appendingPathComponent("truncated")
        try fs.createDirectory(at: shortTarget, withIntermediateDirectories: false)
        #expect(throws: EZError.self) {
            try VerifiedCopy.run(sources: [shortSource], directory: shortTarget, expectedMount: mounted) { progress in
                guard progress.stage == .copying, progress.bytesDone == 0 else { return }
                do {
                    let handle = try FileHandle(forWritingTo: shortSource)
                    defer { try? handle.close() }
                    try handle.truncate(atOffset: UInt64(4 * 1_048_576 + 127))
                } catch { Issue.record("Fixture truncation failed: \(error)") }
            }
        }
        #expect(try fs.contentsOfDirectory(atPath: shortTarget.path).isEmpty)

        for stage in [CopyStage.copying, .checking] {
            let cancelledTarget = target.appendingPathComponent("cancel-during-\(stage.rawValue)")
            try fs.createDirectory(at: cancelledTarget, withIntermediateDirectories: false)
            let cancelled = await Task.detached {
                try VerifiedCopy.run(sources: [primary], directory: cancelledTarget, expectedMount: mounted) { progress in
                    guard progress.stage == stage else { return }
                    if stage == .copying && progress.bytesDone == 0 {
                        Thread.sleep(forTimeInterval: 0.18)
                    }
                    if progress.bytesDone == (stage == .copying ? transferSize.rawValue : 0) {
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                }
            }.result
            if case .failure(let error) = cancelled {
                #expect(error is CancellationError)
            } else {
                Issue.record("A cancelled copy was delivered.")
            }
            #expect(try fs.contentsOfDirectory(atPath: cancelledTarget.path).isEmpty)
        }

        for cancel in [false, true] {
            let directory = target.appendingPathComponent(cancel ? "cancel" : "continue")
            let displaced = directory.appendingPathExtension("moved")
            try fs.createDirectory(at: directory, withIntermediateDirectories: false)
            let moved = await Task.detached {
                try VerifiedCopy.run(sources: [primary], directory: directory, expectedMount: mounted) { progress in
                    guard progress.stage == .copying, progress.bytesDone == 0 else { return }
                    do {
                        let fs = FileManager()
                        let staging = try #require(fs.contentsOfDirectory(atPath: directory.path).first)
                        try fs.moveItem(at: directory, to: displaced)
                        let replacement = directory.appendingPathComponent(staging, isDirectory: true)
                        try fs.createDirectory(at: replacement, withIntermediateDirectories: true)
                        try data.write(to: replacement.appendingPathComponent("keep"))
                        if cancel { withUnsafeCurrentTask { $0?.cancel() } }
                    } catch { Issue.record("Fixture move failed: \(error)") }
                }
            }.result
            switch moved {
            case .success: Issue.record("Copy succeeded after its destination directory moved.")
            case .failure(let error): #expect((error is CancellationError) == cancel)
            }
            let replacement = try #require(fs.contentsOfDirectory(atPath: directory.path).first)
            let keptFile = directory.appendingPathComponent(replacement).appendingPathComponent("keep")
            #expect(try Data(contentsOf: keptFile) == data)
            #expect(try fs.contentsOfDirectory(atPath: displaced.path).isEmpty)
        }

        let later = source.appendingPathComponent("last")
        try Data([1, 2, 3]).write(to: later)
        let corruptTarget = target.appendingPathComponent("corruption")
        try fs.createDirectory(at: corruptTarget, withIntermediateDirectories: false)
        #expect(throws: EZError.self) {
            try VerifiedCopy.run(sources: [primary, later], directory: corruptTarget, expectedMount: mounted) { progress in
                guard progress.stage == .copying, progress.name == later.lastPathComponent, progress.bytesDone == 0 else { return }
                do {
                    let staging = try #require(FileManager().contentsOfDirectory(atPath: corruptTarget.path).first)
                    let file = corruptTarget.appendingPathComponent(staging).appendingPathComponent(primary.lastPathComponent)
                    let handle = try FileHandle(forUpdating: file)
                    defer { try? handle.close() }
                    try handle.seek(toOffset: 1)
                    try handle.write(contentsOf: Data([67]))
                } catch { Issue.record("Fixture corruption failed: \(error)") }
            }
        }
        #expect(try fs.contentsOfDirectory(atPath: corruptTarget.path).isEmpty)

        let changedSource = root.appendingPathComponent("changed-source")
        let changedTarget = target.appendingPathComponent("changed-target")
        try fs.createDirectory(at: changedSource, withIntermediateDirectories: false)
        try fs.createDirectory(at: changedTarget, withIntermediateDirectories: false)
        let earlier = changedSource.appendingPathComponent("a")
        try Data([1, 2, 3]).write(to: earlier)
        try Data([4, 5, 6]).write(to: changedSource.appendingPathComponent("b"))
        #expect(throws: EZError.self) {
            try VerifiedCopy.run(sources: [changedSource], directory: changedTarget, expectedMount: mounted) { progress in
                guard progress.stage == .copying, progress.name == "b", progress.bytesDone == 0 else { return }
                do {
                    let handle = try FileHandle(forWritingTo: earlier)
                    defer { try? handle.close() }
                    try handle.write(contentsOf: Data([9]))
                } catch { Issue.record("Could not modify the earlier source: \(error)") }
            }
        }
        #expect(try fs.contentsOfDirectory(atPath: changedTarget.path).isEmpty)

        let growingSource = root.appendingPathComponent("growing-source")
        let growingTarget = target.appendingPathComponent("growing-target")
        try fs.createDirectory(at: growingSource, withIntermediateDirectories: false)
        try fs.createDirectory(at: growingTarget, withIntermediateDirectories: false)
        try Data([1, 2, 3]).write(to: growingSource.appendingPathComponent("first"))
        #expect(throws: EZError.self) {
            try VerifiedCopy.run(sources: [growingSource], directory: growingTarget, expectedMount: mounted) { progress in
                guard progress.stage == .copying, progress.bytesDone == 0 else { return }
                do { try Data([4]).write(to: growingSource.appendingPathComponent("added")) }
                catch { Issue.record("Could not add a source file: \(error)") }
            }
        }
        #expect(try fs.contentsOfDirectory(atPath: growingTarget.path).isEmpty)

        let verifySource = root.appendingPathComponent("verify-source")
        let verifyTarget = target.appendingPathComponent("verify-target")
        try fs.createDirectory(at: verifySource, withIntermediateDirectories: false)
        try fs.createDirectory(at: verifyTarget, withIntermediateDirectories: false)
        try Data([1, 2, 3]).write(to: verifySource.appendingPathComponent("a"))
        try Data([4, 5, 6]).write(to: verifySource.appendingPathComponent("b"))
        #expect(throws: EZError.self) {
            try VerifiedCopy.run(sources: [verifySource], directory: verifyTarget, expectedMount: mounted) { progress in
                guard progress.stage == .checking, progress.name == "b", progress.bytesDone == 0 else { return }
                do {
                    let stage = try #require(FileManager().contentsOfDirectory(atPath: verifyTarget.path).first)
                    let first = verifyTarget.appendingPathComponent(stage).appendingPathComponent("verify-source/a")
                    let handle = try FileHandle(forUpdating: first)
                    defer { try? handle.close() }
                    try handle.write(contentsOf: Data([9]))
                } catch { Issue.record("Could not change a verified file: \(error)") }
            }
        }
        #expect(try fs.contentsOfDirectory(atPath: verifyTarget.path).isEmpty)

        let existing = second.destination.appendingPathComponent("source/测试.txt")
        let open = try FileHandle(forReadingFrom: existing)
        #expect(throws: EZError.self) { try Tool.run("/sbin/umount", [target.path]) }
        try open.close()
        try unmountTestImage(image, at: target, backing: backing)
        try attach()
        #expect(try Data(contentsOf: existing) == data)
        for size in boundarySizes {
            let output = second.destination.appendingPathComponent("source/boundary-\(size).bin")
            #expect(try Data(contentsOf: output) == Data(repeating: UInt8(truncatingIfNeeded: size), count: size))
        }
        #expect(try Data(contentsOf: second.destination.appendingPathComponent("source/._独立文件"))
            == Data("literal file".utf8))
        let xattr = try Tool.run("/usr/bin/xattr", ["-p", "com.ezntfs.fixture", existing.path])
        #expect(String(decoding: xattr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "metadata")
        let copiedTree = emptyCopy.destination.appendingPathComponent("empty-tree", isDirectory: true)
        let copiedChild = copiedTree.appendingPathComponent("nested", isDirectory: true)
        #expect(try fs.contentsOfDirectory(atPath: copiedChild.path).isEmpty)
        for directory in [copiedChild, copiedTree] {
            let attributes = try fs.attributesOfItem(atPath: directory.path)
            #expect(attributes[.modificationDate] as? Date == oldDate)
        }
        let directoryXattr = try Tool.run("/usr/bin/xattr", ["-p", "com.ezntfs.fixture", copiedChild.path])
        #expect(String(decoding: directoryXattr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "directory metadata")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_STATUS_FAULTS"] == "1"
                   && ProcessInfo.processInfo.environment["EZNTFS_STATUS_DRIVER"] != nil
                   && ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"] != nil))
    func batchSyncFailureDoesNotPublishDirectoryCopy() throws {
        let environment = ProcessInfo.processInfo.environment
        let driver = try #require(environment["EZNTFS_STATUS_DRIVER"])
        let fixture = try #require(environment["EZNTFS_TEST_IMAGE"])
        let fs = FileManager.default
        let base = URL(fileURLWithPath: try canonicalPath(fs.temporaryDirectory.path))
        let root = base.appendingPathComponent("ezntfs-sync-" + UUID().uuidString)
        let mount = root.appendingPathComponent("mount", isDirectory: true)
        let target = mount.appendingPathComponent("target", isDirectory: true)
        let image = root.appendingPathComponent("fixture.img")
        let empty = root.appendingPathComponent("empty", isDirectory: true)
        let fault = root.appendingPathComponent("fail-sync")
        try fs.createDirectory(at: mount, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let backing = try MountedDisk.at(root.path)
        defer {
            try? fs.removeItem(at: fault)
            do {
                try unmountTestImage(image, at: mount, backing: backing)
                try fs.removeItem(at: root)
            } catch { Issue.record("Sync fixture cleanup failed: \(error.localizedDescription)") }
        }
        try fs.createDirectory(at: empty, withIntermediateDirectories: false)
        _ = try Tool.run("/bin/cp", ["-c", fixture, image.path])
        try Mounting.mountImage(source: image.path, destination: mount, label: "EZNTFS-SYNC-QA", driver: driver)
        let mounted = try MountedDisk.at(mount.path)
        try fs.createDirectory(at: target, withIntermediateDirectories: false)
        try Data().write(to: fault)
        do {
            _ = try VerifiedCopy.run(sources: [empty], directory: target, expectedMount: mounted)
            Issue.record("A directory batch was published despite a device sync failure.")
        } catch let error as EZError {
            #expect(error.message.hasPrefix(Disks.ejectWriteFailureMessage))
            #expect(error.message.contains("同步暂存副本"))
        }
        #expect(try fs.contentsOfDirectory(atPath: target.path).isEmpty)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"] != nil))
    func fullVolumeCleansPartialCopyAndAllowsRetry() throws {
        let fixture = try #require(ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"])
        let fs = FileManager.default
        let base = URL(fileURLWithPath: try canonicalPath(fs.temporaryDirectory.path), isDirectory: true)
        let root = base.appendingPathComponent("ezntfs-full-" + UUID().uuidString)
        let mount = root.appendingPathComponent("mount")
        let image = root.appendingPathComponent("fixture.img")
        try fs.createDirectory(at: mount, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let backing = try MountedDisk.at(root.path)
        defer {
            do {
                try unmountTestImage(image, at: mount, backing: backing)
                try fs.removeItem(at: root)
            } catch { Issue.record("Full-volume fixture cleanup failed: \(error.localizedDescription)") }
        }
        _ = try Tool.run("/bin/cp", ["-c", fixture, image.path])
        func attach() throws {
            try Mounting.mountImage(source: image.path, destination: mount, label: "EZNTFS-FULL-QA",
                                    driver: ProcessInfo.processInfo.environment["EZNTFS_TEST_DRIVER"])
        }
        try attach()
        let mounted = try MountedDisk.at(mount.path)
        let target = mount.appendingPathComponent("output")
        try fs.createDirectory(at: target, withIntermediateDirectories: false)
        let source = root.appendingPathComponent("source.bin")
        let contents = Data(repeating: 83, count: 12 * 1_048_576 + 127)
        try contents.write(to: source)
        func freeBytes() throws -> Int64 {
            let attributes = try fs.attributesOfFileSystem(forPath: mount.path)
            return try #require(attributes[.systemFreeSize] as? NSNumber).int64Value
        }
        let filler = mount.appendingPathComponent("filler.bin")
        try Data().write(to: filler, options: .withoutOverwriting)
        let fillBytes = try freeBytes() - 6 * 1_048_576
        try #require(fillBytes > 0)
        let handle = try FileHandle(forWritingTo: filler)
        do {
            let block = Data(repeating: 70, count: 4 * 1_048_576)
            var remaining = fillBytes
            while remaining > 0 {
                let amount = Int(min(remaining, Int64(block.count)))
                try handle.write(contentsOf: block.prefix(amount))
                remaining -= Int64(amount)
            }
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        let available = try freeBytes()
        try #require(available >= 4 * 1_048_576 && available < 8 * 1_048_576)
        do {
            _ = try VerifiedCopy.run(sources: [source], directory: target, expectedMount: mounted)
            Issue.record("A full NTFS volume accepted an oversized copy.")
        } catch let error as EZError {
            #expect(error.message.contains("No space left on device"))
        }
        #expect(try fs.contentsOfDirectory(atPath: target.path).isEmpty)
        try fs.removeItem(at: filler)
        let retried = try VerifiedCopy.run(sources: [source], directory: target, expectedMount: mounted)
        #expect(retried.files == 1)
        try unmountTestImage(image, at: mount, backing: backing)
        try attach()
        #expect(try Data(contentsOf: retried.destination.appendingPathComponent("source.bin")) == contents)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"] != nil))
    func copiesAppleDoubleDirectoriesWithinAndBetweenNTFSVolumes() throws {
        let fixture = try #require(ProcessInfo.processInfo.environment["EZNTFS_TEST_IMAGE"])
        let driver = ProcessInfo.processInfo.environment["EZNTFS_TEST_DRIVER"]
        let fs = FileManager.default
        let base = URL(fileURLWithPath: try canonicalPath(fs.temporaryDirectory.path), isDirectory: true)
        let root = base.appendingPathComponent("ezntfs-metadata-" + UUID().uuidString, isDirectory: true)
        try fs.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let backing = try MountedDisk.at(root.path)
        let targets = ["first", "second"].map { root.appendingPathComponent($0, isDirectory: true) }
        let images = targets.map { $0.appendingPathExtension("img") }
        var createdMounts: [(target: URL, image: URL)] = []
        defer {
            do {
                for (target, image) in createdMounts {
                    try unmountTestImage(image, at: target, backing: backing)
                }
                try fs.removeItem(at: root)
            } catch { Issue.record("Temporary image cleanup failed at \(root.path): \(error.localizedDescription)") }
        }
        for (target, image) in zip(targets, images) {
            try fs.createDirectory(at: target, withIntermediateDirectories: false)
            createdMounts.append((target, image))
            _ = try Tool.run("/bin/cp", ["-c", fixture, image.path])
            try Mounting.mountImage(source: image.path, destination: target, label: "EZNTFS-QA", driver: driver)
        }
        let left = try MountedDisk.at(targets[0].path)
        let right = try MountedDisk.at(targets[1].path)
        #expect(left.device != right.device)

        let source = root.appendingPathComponent("资料", isDirectory: true)
        let empty = source.appendingPathComponent("项目/空目录", isDirectory: true)
        try fs.createDirectory(at: empty, withIntermediateDirectories: true)
        let file = source.appendingPathComponent("项目/文件.txt")
        let contents = Data("独立验证".utf8)
        try contents.write(to: file)
        let attribute = "com.ezntfs.fixture"
        let values = [("项目", "folder-metadata"), ("项目/空目录", "empty-metadata"), ("项目/文件.txt", "file-metadata")]
        for (relative, value) in values {
            _ = try Tool.run("/usr/bin/xattr", ["-w", attribute, value, source.appendingPathComponent(relative).path])
        }

        let initial = try VerifiedCopy.run(sources: [source], directory: targets[0], expectedMount: left)
        let copiedSource = initial.destination.appendingPathComponent(source.lastPathComponent)
        #expect(fs.fileExists(atPath: copiedSource.appendingPathComponent("._项目").path))
        #expect(fs.fileExists(atPath: copiedSource.appendingPathComponent("项目/._空目录").path))

        for (target, mount) in zip(targets, [left, right]) {
            let result = try VerifiedCopy.run(sources: [copiedSource], directory: target, expectedMount: mount)
            #expect(result.files == 1)
            let destination = result.destination.appendingPathComponent(source.lastPathComponent)
            #expect(try Data(contentsOf: destination.appendingPathComponent("项目/文件.txt")) == contents)
            #expect(try fs.contentsOfDirectory(atPath: destination.appendingPathComponent("项目/空目录").path).isEmpty)
            for (relative, value) in values {
                let output = try Tool.run("/usr/bin/xattr", ["-p", attribute, destination.appendingPathComponent(relative).path])
                #expect(String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == value)
            }
        }
    }

}

func unmountTestImage(_ image: URL, at mount: URL, backing: MountedDisk) throws {
    // macOS workers can briefly hold files open even after the test closes its handles and windows.
    for attempt in 0...10 {
        let observed = try MountedDisk.at(mount.path)
        if observed == backing { return }
        guard observed.path == mount.path, observed.source == image.path, observed.kind == "macfuse" else {
            throw EZError("Unexpected mount identity during test image cleanup.")
        }
        do { _ = try Tool.run("/sbin/umount", [mount.path], queryTimeout: 2) }
        catch {
            if try MountedDisk.at(mount.path) == backing { return }
            guard attempt < 10 else { throw error }
            Thread.sleep(forTimeInterval: 1)
            continue
        }
        guard try MountedDisk.at(mount.path) == backing else {
            throw EZError("Could not confirm the temporary image was unmounted.")
        }
        if attempt > 0 { print("Temporary image unmounted after retry (\(attempt)).") }
        return
    }
}
