@testable import EzNTFSCore
import Foundation
import Testing

struct TransferSizeTests {
    @Test func defaultsAndPersistence() throws {
        let domain = "local.ezntfs.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        #expect(TransferSize.load(from: defaults) == .large)
        for choice in TransferSize.allCases {
            choice.save(to: defaults)
            #expect(TransferSize.load(from: defaults) == choice)
        }
        defaults.set(Int.max, forKey: "transferSize")
        #expect(TransferSize.load(from: defaults) == .large)
    }

    @Test func requestRejectsUnsupportedSizesAndAcceptsOlderClients() throws {
        let volume = ExternalVolume(connection: 1, deviceConnection: 2,
                                    fingerprint: DiskFingerprint(serial: "fixture", vendor: 1, product: 2,
                                                                 partitionOffset: 512, partitionBytes: 1024),
                                    partition: "disk99s1", wholeDisk: "disk99", name: "Fixture", mount: nil,
                                    fileSystemConfirmed: true)
        for size in TransferSize.allCases {
            let data = try JSONEncoder().encode(MountRequest(volume, transferSize: size))
            #expect(try JSONDecoder().decode(MountRequest.self, from: data).transferSize == size)
        }
        let data = try JSONEncoder().encode(MountRequest(volume))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["transferSize"] = Int.max
        let invalid = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(MountRequest.self, from: invalid) }
        object.removeValue(forKey: "transferSize")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(MountRequest.self, from: legacy).transferSize == nil)
    }
}
