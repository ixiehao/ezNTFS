import Foundation
import Testing
@testable import EzNTFSCore

struct ContentVerificationTests {

    private func write(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ezntfs-content-\(UUID().uuidString).bin")
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func identicalContentMatches() throws {
        let source = try write("hello NTFS")
        let copy = try write("hello NTFS")
        defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: copy) }
        let outcome = try ContentVerification.compare(source: source, copy: copy)
        guard case .match(let hash) = outcome else {
            Issue.record("expected match, got \(outcome)")
            return
        }
        #expect(hash.count == 64)
    }

    @Test func alteredCopyMismatches() throws {
        let source = try write("hello NTFS")
        let copy = try write("hello NTFS!")
        defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: copy) }
        let outcome = try ContentVerification.compare(source: source, copy: copy)
        guard case .mismatch(let sourceHash, let copyHash) = outcome else {
            Issue.record("expected mismatch, got \(outcome)")
            return
        }
        #expect(sourceHash != copyHash)
    }

    @Test func missingFileFailsClosed() throws {
        let source = try write("hello NTFS")
        defer { try? FileManager.default.removeItem(at: source) }
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("ezntfs-missing-\(UUID().uuidString).bin")
        #expect(throws: Error.self) {
            _ = try ContentVerification.compare(source: source, copy: missing)
        }
    }
}
