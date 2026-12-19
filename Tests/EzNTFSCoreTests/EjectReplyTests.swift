@testable import EzNTFSCore
import Foundation
import Testing

// Both service transports share this one-shot reply path.
struct EjectReplyTests {
    @Test func statusAndEjectOverAnonymousXPC() throws {
        let service = TestService()
        let listener = NSXPCListener.anonymous()
        listener.delegate = service
        listener.resume()
        let client = NSXPCConnection(listenerEndpoint: listener.endpoint)
        client.remoteObjectInterface = NSXPCInterface(with: EzNTFSMountService.self)
        client.resume()
        defer {
            client.invalidate()
            listener.invalidate()
            withExtendedLifetime(service) {}
        }
        let proxy = try #require(client.remoteObjectProxy as? EzNTFSMountService)
        for failed in [false, true] {
            let request = Data([failed ? 1 : 0])
            let status = MountServiceClient.Reply()
            let eject = MountServiceClient.Reply()
            proxy.status(request: request, reply: status.finishStatus)
            proxy.eject(request: request, reply: eject.finish)
            for (reply, detail) in [(status, Disks.ejectWriteFailureMessage), (eject, Disks.ejectUnconfirmedMessage)] {
                do {
                    let bytes = try reply.wait(timeout: 5)
                    #expect(!failed)
                    #expect(bytes == (reply === status ? 536_870_912 : 0))
                } catch {
                    #expect(failed && error.localizedDescription == detail)
                }
            }
        }
        let access = MountServiceClient.Reply()
        proxy.access?(reply: access.finish)
        let accessReply = try access.waitMessage(timeout: 5)
        #expect(FullDiskAccessProbe.classify(accessReply) == .denied)
    }

    @Test func interruptionAndDriverErrorsCannotBecomeSuccess() throws {
        for detail in [Disks.ejectWriteFailureMessage, Disks.ejectUnconfirmedMessage, "connection lost"] {
            let response = MountServiceClient.Reply()
            response.finish(detail)
            response.finish(nil)
            do {
                try response.wait(timeout: 0.1)
                Issue.record("An unsafe eject became a success")
            } catch {
                #expect(error.localizedDescription == detail)
            }
        }
    }

    @Test func missingReplyThrowsAndConfirmedReplySurvivesConnectionTeardown() throws {
        let missing = MountServiceClient.Reply()
        #expect(throws: EZError.self) { try missing.wait(timeout: 0) }
        let confirmed = MountServiceClient.Reply()
        confirmed.finish(nil)
        confirmed.finish("connection invalidated")
        try confirmed.wait(timeout: 0.1)
    }
}

private final class TestService: NSObject, NSXPCListenerDelegate, EzNTFSMountService {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: EzNTFSMountService.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func status(request: Data, reply: @escaping @Sendable (String?, Int64) -> Void) {
        if request == Data([0]) {
            reply(nil, 536_870_912)
        } else {
            reply(Disks.ejectWriteFailureMessage, 0)
        }
    }
    func eject(request: Data, reply: @escaping @Sendable (String?) -> Void) {
        reply(request == Data([0]) ? nil : Disks.ejectUnconfirmedMessage)
    }
    func check(reply: @escaping @Sendable (String?) -> Void) { reply("Unexpected check") }
    @objc func access(reply: @escaping @Sendable (String?) -> Void) { reply(FullDiskAccessProbe.deniedToken) }
    func mount(request: Data, reply: @escaping @Sendable (String?) -> Void) { reply("Unexpected mount") }
}
