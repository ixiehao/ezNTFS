import Darwin
import Foundation

/// The service records an armed session before it launches a writer. Without
/// verified completion, a record survives process restarts and connection changes.
public struct RecoveryGate: Sendable {
    public struct Record: Codable, Equatable, Sendable {
        let version: UUID
        let boot: UUID
        let deviceConnection: UInt64
        let storageConnection: UInt64?
        let connection: UInt64
        let fingerprint: DiskFingerprint
        let volumeUUID: UUID?
        let ntfsSerial: UInt64?
        // Absent in records written through 0.5.12, including records whose
        // optional NTFS serial was omitted by the JSON encoder.
        let identityVersion: Int?

        var sessionConnection: UInt64 { storageConnection ?? deviceConnection }

        func isFromCurrentConnection(_ target: ExternalVolume, boot: UUID) -> Bool {
            guard self.boot == boot else { return false }
            return storageConnection.map { $0 == target.storageConnection }
                ?? (deviceConnection == target.deviceConnection)
        }

        func matches(_ target: ExternalVolume, wholeDisk: Bool) -> Bool {
            let attached = target.fingerprint
            let knownHardware = Self.identifiesHardware(fingerprint) && Self.identifiesHardware(attached)
            let sameHardware = knownHardware && fingerprint.serial == attached.serial
                && fingerprint.vendor == attached.vendor && fingerprint.product == attached.product
            if wholeDisk && (!knownHardware || sameHardware) { return true }
            if let volumeUUID, volumeUUID == target.volumeUUID { return true }
            if sameHardware && fingerprint == attached { return true }

            // A missing UUID or serial can be caused by a bridge change or by
            // macOS failing to identify the filesystem. Geometry is sufficient
            // to require review, and insufficient to clear a record.
            if volumeUUID != nil && target.volumeUUID != nil && knownHardware { return false }
            return fingerprint.partitionOffset == attached.partitionOffset
                && (fingerprint.partitionBytes == 0 || attached.partitionBytes == 0
                    || fingerprint.partitionBytes == attached.partitionBytes)
        }

        func verifyIdentity(_ target: ExternalVolume, observedSerial: UInt64?) throws {
            guard Self.identifiesHardware(fingerprint), Self.identifiesHardware(target.fingerprint),
                  fingerprint.partitionBytes > 0 else { throw EZError(Disks.recoveryHardwareUnknownMessage) }
            guard fingerprint == target.fingerprint else { throw EZError(Disks.recoveryIdentityMismatchMessage) }
            if let before = volumeUUID, let after = target.volumeUUID, before != after {
                throw EZError(Disks.recoveryIdentityMismatchMessage)
            }
            if let ntfsSerial, ntfsSerial != 0 {
                guard let observedSerial, observedSerial != 0 else {
                    throw EZError(Disks.recoverySerialUnreadableMessage)
                }
                guard ntfsSerial == observedSerial else { throw EZError(Disks.recoveryIdentityMismatchMessage) }
            } else if volumeUUID == nil || target.volumeUUID == nil {
                guard identityVersion == nil else {
                    throw EZError(Disks.recoveryIdentityHistoryMissingMessage)
                }
                // Older records may have no comparable filesystem identity.
                // The exact stable hardware and partition match above allows
                // an explicit review, using today's NTFS serial throughout
                // the independent integrity check and final remount.
                guard let observedSerial, observedSerial != 0 else {
                    throw EZError(Disks.recoverySerialUnreadableMessage)
                }
            }
        }

        private static func identifiesHardware(_ fingerprint: DiskFingerprint) -> Bool {
            fingerprint.canRemember && !fingerprint.serial.isEmpty
        }
    }

    public struct Review: Equatable, Sendable {
        fileprivate let records: [Record]
        fileprivate let boot: UUID
        fileprivate let connection: UInt64
        fileprivate let storageConnection: UInt64
        fileprivate let fileSystemID: Data?
        let observedSerial: UInt64?
        var recordVersions: Set<UUID> { Set(records.map(\.version)) }
    }

    struct Snapshot {
        let records: [Record]
        let hasLegacyEntries: Bool
    }

    private static let prefix = ".recovery-v1-"
    private let directory: URL
    private let requireProtectedPath: Bool
    private var pending: EZError { EZError(Disks.pendingRecoveryMessage) }

    init(directory: URL, requireProtectedPath: Bool) {
        self.directory = directory
        self.requireProtectedPath = requireProtectedPath
    }

    func snapshot() throws -> Snapshot {
        do {
            try validateDirectory()
            let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            let records = try names.filter { $0.hasPrefix(Self.prefix) }.map { name in
                let fd = open(path(name), O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
                guard fd >= 0 else { throw pending }
                let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                var info = stat()
                guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                      info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
                      info.st_size > 0, info.st_size <= 8192,
                      let data = try file.read(upToCount: 8193), data.count == info.st_size else { throw pending }
                let record = try JSONDecoder().decode(Record.self, from: data)
                guard name == filename(record) else { throw pending }
                return record
            }
            return Snapshot(records: records, hasLegacyEntries: names.contains { $0.hasPrefix(".session-") })
        } catch { throw pending }
    }

    func arm(_ target: ExternalVolume, boot: UUID, ntfsSerial: UInt64? = nil) throws -> Record {
        guard target.volumeUUID != nil || (ntfsSerial ?? 0) != 0 else {
            throw EZError(Disks.mountIdentityMissingMessage)
        }
        try validateDirectory()
        let record = Record(version: UUID(), boot: boot, deviceConnection: target.deviceConnection,
                            storageConnection: target.storageConnection,
                            connection: target.connection, fingerprint: target.fingerprint, volumeUUID: target.volumeUUID,
                            ntfsSerial: ntfsSerial, identityVersion: 1)
        let staged = path(".recovery-stage-\(record.version.uuidString)")
        let fd = open(staged, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw pending }
        defer { _ = unlink(staged) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: JSONEncoder().encode(record))
            try file.synchronize()
            try file.close()
        } catch { throw pending }
        // No process starts until the durable record is published. A crash
        // leaving only the staging name cannot have armed a writer.
        guard link(staged, path(filename(record))) == 0 else { throw pending }
        try synchronizeDirectory()
        return record
    }

    func retire(_ record: Record) throws {
        try validateDirectory()
        guard unlink(path(filename(record))) == 0 else { throw pending }
        try synchronizeDirectory()
    }

    func check(_ target: ExternalVolume, boot: UUID, trusting: [Record], wholeDisk: Bool = false) throws {
        let state = try snapshot()
        guard !state.hasLegacyEntries, trusting.allSatisfy(state.records.contains),
              !state.records.contains(where: { record in
                  !trusting.contains(record)
                      && (record.isFromCurrentConnection(target, boot: boot)
                          || record.matches(target, wholeDisk: wholeDisk))
              }) else { throw pending }
    }

    func beginReview(_ target: ExternalVolume, boot: UUID, observedSerial: UInt64? = nil) throws -> Review {
        let state = try snapshot()
        let matching = state.records.filter { $0.matches(target, wholeDisk: false) }
            .sorted { $0.version.uuidString < $1.version.uuidString }
        guard target.hasConfirmedNativeReadOnlyMount, !state.hasLegacyEntries, !matching.isEmpty,
              matching.allSatisfy({ !$0.isFromCurrentConnection(target, boot: boot) })
        else { throw pending }
        for record in matching { try record.verifyIdentity(target, observedSerial: observedSerial) }
        return Review(records: matching, boot: boot, connection: target.connection,
                      storageConnection: target.storageConnection, fileSystemID: target.mount?.fileSystemID,
                      observedSerial: observedSerial)
    }

    // The verifier is an internal service capability. Neither a successful
    // native read-only mount nor a user acknowledgement can clear the journal.
    func completeReview(_ review: Review, boot: UUID, target: ExternalVolume, observedSerial: UInt64? = nil,
                        independentlyVerify: () throws -> ExternalVolume) throws {
        guard try beginReview(target, boot: boot, observedSerial: observedSerial) == review else { throw pending }
        let verified = try independentlyVerify()
        guard try beginReview(verified, boot: boot, observedSerial: observedSerial) == review else { throw pending }
        for record in review.records {
            let name = filename(record)
            let archived = path(".reviewed" + name)
            guard renamex_np(path(name), archived, UInt32(RENAME_EXCL)) == 0 else { throw pending }
            try synchronizeDirectory()
        }
    }

    private func filename(_ record: Record) -> String { Self.prefix + record.version.uuidString }
    private func path(_ name: String) -> String { directory.appendingPathComponent(name).path }

    private func validateDirectory() throws {
        do {
            if requireProtectedPath { try SystemDriver.protectedPath(directory) }
        } catch { throw pending }
    }

    private func synchronizeDirectory() throws {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw pending }
        defer { _ = close(fd) }
        // The journal is on the local system volume. Flush the directory
        // transaction and the underlying device before arming a writer.
        guard fcntl(fd, F_FULLFSYNC, 0) == 0 else { throw pending }
    }
}
