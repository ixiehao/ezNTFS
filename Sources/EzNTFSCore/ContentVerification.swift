import CryptoKit
import Darwin
import Foundation

/// Read-only content comparison for a source file and its affected copy.
/// Used after an interrupted write so the user can confirm a copy on the
/// recovered volume still matches the original source byte-for-byte.
public enum ContentVerification {

    public enum Outcome: Equatable, Sendable {
        case match(String)
        case mismatch(source: String, copy: String)
    }

    /// Streams the file through SHA-256 without modifying it.
    public static func sha256(of url: URL) throws -> String {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw EZError("无法只读打开文件：\(url.lastPathComponent)") }
        defer { _ = close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw EZError("所选项目不是普通文件：\(url.lastPathComponent)")
        }
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                throw EZError("读取文件失败：\(url.lastPathComponent)")
            }
            if count == 0 { break }
            hasher.update(data: Data(buffer[0..<count]))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Compares the content of `source` and `copy` by SHA-256.
    public static func compare(source: URL, copy: URL) throws -> Outcome {
        let sourceHash = try sha256(of: source)
        let copyHash = try sha256(of: copy)
        if sourceHash == copyHash { return .match(sourceHash) }
        return .mismatch(source: sourceHash, copy: copyHash)
    }
}
