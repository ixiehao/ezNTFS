@testable import EzNTFSCore
import Foundation
import Testing

struct DriverSupervisorTests {
    private func child(_ script: String, onFailure: @escaping @Sendable () -> Void = {}) throws -> DriverSupervisor {
        try DriverSupervisor(executable: "/bin/sh", arguments: ["-c", script], onFailure: onFailure)
    }

    private func receivedFailure(_ stream: AsyncStream<Void>) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                var events = stream.makeAsyncIterator()
                return await events.next() != nil
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                return false
            }
            let received = await group.next() ?? false
            group.cancelAll()
            return received
        }
    }

    @Test func cleanExitDrainsBothPipesAndIgnoresDiagnosticRecords() throws {
        let driver = try child("""
            test "$EZNTFS_STATUS" = 1 || exit 3
            printf 'EZNTFS/'
            echo '1 READY'
            echo 'EZNTFS/1 ERROR' >&2
            head -c 65536 /dev/zero >&2
            echo 'EZNTFS/1 DONE'
            """)
        try driver.waitForCleanExit()
        #expect(driver.hasExited && !driver.isReady && !driver.reportedIOFailure)
        #expect(driver.diagnostic.hasPrefix("EZNTFS/1 ERROR"))
        #expect(driver.diagnostic.utf8.count <= 1800)
    }

    @Test(arguments: [
        "exit 0",
        "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 DONE' >&2",
        "echo 'EZNTFS/1 DONE'",
        "echo 'EZNTFS/1 READY'; printf 'EZNTFS/1 DONE'",
        "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 DONE'; printf x",
        "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 DONE'; exit 1",
        "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 DONE'; kill -KILL $$",
        "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 DONE'",
        "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 UNOPENED'",
        "echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 UNOPENED'; kill -KILL $$",
        "echo 'EZNTFS/1 UNOPENED'; exit 12",
        "head -c 65536 /dev/zero",
    ])
    func incompleteOrContradictoryOutcomesNeverSucceed(script: String) throws {
        let driver = try child(script)
        #expect(throws: EZError.self) { try driver.waitForCleanExit() }
        #expect(driver.hasExited && !driver.confirmedUnopened && driver.failure != nil)
    }

    @Test func onlyExplicitNoOpenCanPermitRetry() throws {
        let driver = try child("echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 UNOPENED'; exit 12")
        #expect(throws: EZError.self) { try driver.waitForCleanExit() }
        #expect(driver.confirmedUnopened && !driver.reportedIOFailure)
    }

    @Test func errorRemainsVisibleEvenAfterDoneAndSuccessfulExit() async throws {
        let (notices, sender) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let driver = try child("echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 ERROR'; echo 'EZNTFS/1 DONE'",
                               onFailure: { sender.yield(()) })
        #expect(await receivedFailure(notices))
        #expect(throws: EZError.self) { try driver.waitForCleanExit() }
        #expect(driver.reportedIOFailure && !driver.confirmedUnopened)
    }

    @Test func timeoutDoesNotTerminateChild() throws {
        let driver = try child("echo 'EZNTFS/1 READY'; sleep 0.5; echo 'EZNTFS/1 DONE'")
        #expect(throws: EZError.self) { try driver.waitForCleanExit(timeout: 0.001) }
        try driver.waitForCleanExit()
    }

    @Test func oneLiveMountCannotSupplyAnotherMountsSuccessRecord() async throws {
        let (notices, sender) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let bad = try child("echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 ERROR'; sleep 0.5; exit 1",
                            onFailure: { sender.yield(()) })
        let good = try child("echo 'EZNTFS/1 READY'; echo 'EZNTFS/1 DONE'")
        #expect(await receivedFailure(notices))
        #expect(bad.reportedIOFailure && !bad.isReady)
        try good.waitForCleanExit()
        #expect(throws: EZError.self) { try bad.waitForCleanExit() }
        #expect(!good.reportedIOFailure)
    }
}
