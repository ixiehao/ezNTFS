import CryptoKit
import Darwin
import Foundation

// A macFUSE statfs recommendation need not equal its negotiated iosize.
// Remember successful mounts by boot and filesystem identity, never by label alone.
enum MountedTransferSize {
    struct Settings {
        let size: TransferSize
        let batchBytes: Int64
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var mounts: [String: Settings] = [:]
    }
    private static let state = State()
    private static var defaults: UserDefaults? {
        let domain = "local.ezntfs.app"
        if Bundle.main.bundleIdentifier == domain { return .standard }
        return UserDefaults(suiteName: domain)
    }
    static let boot: String? = {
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

    static func settings(for fs: statfs) -> Settings {
        state.lock.withLock {
            let key = key(fs)
            if let settings = state.mounts[key] { return settings }
            if boot != nil {
                if let saved = defaults?.dictionary(forKey: "mountedIOSettings")?[key] as? [String: Any],
                   let raw = saved["transferSize"] as? Int, let size = TransferSize(rawValue: raw) {
                    return Settings(size: size, batchBytes: 0)
                }
                if let raw = defaults?.dictionary(forKey: "mountedTransferSizes")?[key] as? Int,
                   let size = TransferSize(rawValue: raw) {
                    return Settings(size: size, batchBytes: 0)
                }
            }
            return Settings(size: .standard, batchBytes: 0)
        }
    }

    static func record(_ size: TransferSize, batchBytes: Int64 = 0, at mount: MountedDisk, persist: Bool) throws {
        var fs = statfs()
        guard statfs(mount.path, &fs) == 0,
              fileSystemString(fs.f_mntfromname) == mount.source,
              fileSystemString(fs.f_mntonname) == mount.path,
              fileSystemString(fs.f_fstypename) == "macfuse",
              fs.f_flags & UInt32(MNT_RDONLY) == 0,
              withUnsafeBytes(of: fs.f_fsid, { Data($0) }) == mount.fileSystemID else {
            throw EZError("目标 NTFS 卷已离线或不可写。")
        }
        state.lock.withLock {
            let key = key(fs)
            state.mounts[key] = Settings(size: size, batchBytes: batchBytes)
            if persist, boot != nil {
                var saved = defaults?.dictionary(forKey: "mountedIOSettings") ?? [:]
                if saved.count >= 64 { saved.removeAll() }
                saved[key] = ["transferSize": size.rawValue]
                defaults?.set(saved, forKey: "mountedIOSettings")
            }
        }
    }
}
