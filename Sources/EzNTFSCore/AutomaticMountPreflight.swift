import Foundation

/// Tracks driver-status checks for automatic mounts. A failed status check never
/// authorizes a mount. Retries are bounded per attached volume and do not block
/// checks for other volumes while waiting for their next attempt.
public struct AutomaticMountPreflight {
    public struct Attempt: Equatable {
        fileprivate let connection: UInt64
        fileprivate let token: UUID
    }

    private enum Phase {
        case ready
        case checking(UUID)
        case retryAt(DispatchTime)
        case verified
        case exhausted(String, reported: Bool)
    }

    private struct Entry {
        let volume: ExternalVolume
        var phase: Phase = .ready
        var failures = 0
    }

    private static let retryDelays = [1, 2, 4]
    private var entries: [UInt64: Entry] = [:]

    public init() {}

    private static func sameAttachment(_ first: ExternalVolume, _ second: ExternalVolume) -> Bool {
        MountRequest(first).matches(second) && first.deviceConnection == second.deviceConnection
            && first.volumeUUID == second.volumeUUID
    }

    /// Keep state only for the current eligible inventory, including requests
    /// waiting for authorization or dependencies. Replacements get a new check.
    public mutating func updateCandidates(_ volumes: [ExternalVolume]) {
        var updated: [UInt64: Entry] = [:]
        for volume in volumes {
            if let entry = entries[volume.id], Self.sameAttachment(entry.volume, volume) {
                updated[volume.id] = entry
            } else {
                updated[volume.id] = Entry(volume: volume)
            }
        }
        entries = updated
    }

    public func tracks(_ volume: ExternalVolume) -> Bool {
        entries[volume.id].map { Self.sameAttachment($0.volume, volume) } ?? false
    }

    public func isVerified(_ volume: ExternalVolume) -> Bool {
        guard tracks(volume), case .verified = entries[volume.id]?.phase else { return false }
        return true
    }

    public func shouldCheck(_ volume: ExternalVolume, now: DispatchTime) -> Bool {
        guard tracks(volume), let entry = entries[volume.id] else { return false }
        switch entry.phase {
        case .ready: return true
        case .retryAt(let deadline): return now >= deadline
        default: return false
        }
    }

    public mutating func begin(_ volume: ExternalVolume, now: DispatchTime) -> Attempt? {
        guard shouldCheck(volume, now: now) else { return nil }
        let token = UUID()
        entries[volume.id]?.phase = .checking(token)
        return Attempt(connection: volume.id, token: token)
    }

    private func entry(for attempt: Attempt, matching current: ExternalVolume) -> Entry? {
        guard attempt.connection == current.id, let entry = entries[attempt.connection],
              Self.sameAttachment(entry.volume, current), case .checking(let token) = entry.phase,
              token == attempt.token else { return nil }
        return entry
    }

    /// Only the current outstanding check can authorize the current attachment.
    @discardableResult
    public mutating func succeeded(_ attempt: Attempt, matching current: ExternalVolume) -> Bool {
        guard entry(for: attempt, matching: current) != nil else { return false }
        entries[attempt.connection]?.phase = .verified
        return true
    }

    @discardableResult
    public mutating func failed(_ attempt: Attempt, matching current: ExternalVolume, detail: String,
                                now: DispatchTime) -> Bool {
        guard var entry = entry(for: attempt, matching: current) else { return false }
        if entry.failures < Self.retryDelays.count {
            entry.phase = .retryAt(now + .seconds(Self.retryDelays[entry.failures]))
            entry.failures += 1
        } else {
            entry.phase = .exhausted(detail, reported: false)
        }
        entries[attempt.connection] = entry
        return true
    }

    public mutating func discard(_ attempt: Attempt) {
        guard case .checking(let token) = entries[attempt.connection]?.phase,
              token == attempt.token else { return }
        entries.removeValue(forKey: attempt.connection)
    }

    public mutating func remove(_ id: UInt64) {
        entries.removeValue(forKey: id)
    }

    public mutating func removeAll() {
        entries.removeAll()
    }

    public var nextRetry: DispatchTime? {
        entries.values.compactMap { entry -> DispatchTime? in
            if case .retryAt(let deadline) = entry.phase { return deadline }
            return nil
        }.min()
    }

    public func failureDetail(for volume: ExternalVolume) -> String? {
        guard tracks(volume), case .exhausted(let detail, _) = entries[volume.id]?.phase else { return nil }
        return detail
    }

    /// Surface terminal failures once. Other candidates can continue to mount.
    public mutating func takeFailure() -> (volume: ExternalVolume, detail: String)? {
        for id in entries.keys.sorted() {
            guard let entry = entries[id], case .exhausted(let detail, reported: false) = entry.phase else { continue }
            entries[id]?.phase = .exhausted(detail, reported: true)
            return (entry.volume, detail)
        }
        return nil
    }
}
