import CryptoKit
import Darwin
import Foundation

// A macFUSE statfs recommendation need not equal its negotiated iosize.
// Remember successful mounts by boot and filesystem identity, never by label alone.
enum MountedTransferSize {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var sizes: [String: TransferSize] = [:]
    }
    private static let state = State()
    private static var defaults: UserDefaults? { UserDefaults(suiteName: "local.ezntfs.app") }
    private static let boot: String? = {
        var bytes = [CChar](repeating: 0, count: 128)
        var count = bytes.count
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &count, nil, 0) == 0 else { return nil }
        return bytes.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }()

    private static func key(_ fs: statfs) -> String {
        let id = withUnsafeBytes(of: fs.f_fsid) { Data($0).base64EncodedString() }
        let text = "\(boot ?? "process")|\(id)|\(fileSystemString(fs.f_mntfromname))|\(fileSystemString(fs.f_mntonname))"
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func size(for fs: statfs) -> TransferSize {
        state.lock.withLock {
            let key = key(fs)
            if let size = state.sizes[key] { return size }
            if boot != nil, let raw = defaults?.dictionary(forKey: "mountedTransferSizes")?[key] as? Int,
               let size = TransferSize(rawValue: raw) { return size }
            return .standard
        }
    }

    static func record(_ size: TransferSize, at mount: MountedDisk, persist: Bool) throws {
        var fs = statfs()
        guard statfs(mount.path, &fs) == 0,
              fileSystemString(fs.f_mntfromname) == mount.source,
              fileSystemString(fs.f_fstypename) == "macfuse" else {
            throw EZError("目标 NTFS 卷已离线或不可写。")
        }
        state.lock.withLock {
            let key = key(fs)
            state.sizes[key] = size
            if persist, boot != nil {
                var saved = defaults?.dictionary(forKey: "mountedTransferSizes") ?? [:]
                if saved.count >= 64 { saved.removeAll() }
                saved[key] = size.rawValue
                defaults?.set(saved, forKey: "mountedTransferSizes")
            }
        }
    }
}
