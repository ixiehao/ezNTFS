import Darwin
import Foundation

/// One foreground child per mount. Only its private stdout pipe carries
/// protocol records. stderr (which may contain filenames) is diagnostic only.
final class DriverSupervisor: @unchecked Sendable {
    private enum Status { case initial, ready, done, unopened, ioError, invalid }
    private let queue = DispatchQueue(label: "ezNTFS.driver.status")
    private let completion = DispatchGroup()
    private let process = Process()
    private let onReady: @Sendable () -> Void
    private let onFailure: @Sendable () -> Void
    private let batchAllocation: Bool

    // Confined to queue. The exit handler and the two EOFs can arrive in any order.
    private var pending = Data()
    private var status = Status.initial
    private var errors = Data()
    private var exitCode: Int32?
    private var signalled = false
    private var notified = false
    private var batchBytes: Int64 = 0

    init(executable: String, arguments: [String], environment: [String: String] = [:],
         batchAllocation: Bool = false,
         onReady: @escaping @Sendable () -> Void = {},
         onFailure: @escaping @Sendable () -> Void = {}) throws {
        self.onReady = onReady
        self.onFailure = onFailure
        self.batchAllocation = batchAllocation
        let records = Pipe(), diagnostics = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = records
        process.standardError = diagnostics
        var env = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8"]
        env.merge(environment) { _, override in override }
        env["EZNTFS_STATUS"] = "1"
        if batchAllocation { env["EZNTFS_STATUS_BATCH_BYTES"] = "1" }
        process.environment = env
        for pipe in [records, diagnostics] {
            let fd = pipe.fileHandleForReading.fileDescriptor
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw posixError("准备驱动状态通道") }
        }
        process.terminationHandler = { [weak self] child in
            guard let self else { return }
            let code = child.terminationStatus
            let signal = child.terminationReason != .exit
            self.queue.async {
                self.exitCode = code
                self.signalled = signal
                self.finishPart()
            }
        }
        completion.enter()
        completion.enter()
        completion.enter()
        do { try process.run() }
        catch {
            for _ in 0..<3 { completion.leave() }
            throw error
        }
        watch(records.fileHandleForReading, protocolStream: true)
        watch(diagnostics.fileHandleForReading, protocolStream: false)
    }

    var hasExited: Bool { completion.wait(timeout: .now()) == .success }
    var confirmedUnopened: Bool {
        queue.sync { hasExited && !signalled && exitCode != 0 && status == .unopened }
    }
    var isReady: Bool { queue.sync { status == .ready && exitCode == nil } }
    var liveBatchBytes: Int64? { queue.sync { status == .ready && exitCode == nil ? batchBytes : nil } }
    var reportedIOFailure: Bool { queue.sync { status == .ioError } }
    var diagnostic: String {
        queue.sync { String(decoding: errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    var failure: String? { queue.sync { problem } }

    /// A timeout leaves the driver running. Neither an exit code alone nor
    /// a DONE record without both EOFs suffices to confirm a clean teardown.
    func waitForCleanExit(timeout: TimeInterval = 10) throws {
        guard completion.wait(timeout: .now() + timeout) == .success else {
            throw EZError(failure ?? "尚未确认驱动已完成写入并正常退出。")
        }
        if let failure { throw EZError(failure) }
    }

    private var problem: String? {
        if status == .ioError { return "驱动报告写入或刷盘失败。" }
        if signalled { return "驱动意外终止。" }
        if status == .invalid { return "驱动状态记录不完整或无法识别。" }
        if let exitCode, exitCode != 0 { return "驱动退出码 \(exitCode)。" }
        if hasExited && status != .done { return "驱动没有确认写入已完成。" }
        return nil
    }

    private func notifyFailure() {
        guard !notified else { return }
        notified = true
        DispatchQueue.global(qos: .utility).async(execute: onFailure)
    }

    private func finishPart() {
        completion.leave()
        if hasExited, problem != nil, !(status == .unopened && !signalled && exitCode != 0) {
            notifyFailure()
        }
    }

    private func invalidate() {
        if status != .ioError { status = .invalid }
        notifyFailure()
    }

    private func consume(_ data: Data) {
        for byte in data {
            guard status != .ioError, status != .invalid else { return }
            if byte != 10 {
                guard pending.count < 48 else { invalidate(); return }
                pending.append(byte)
                continue
            }
            let record = String(decoding: pending, as: UTF8.self)
            let readyPrefix = "EZNTFS/1 READY "
            switch (status, record) {
            case (.initial, "EZNTFS/1 READY"):
                ready(batchAllocation ? VerifiedCopy.legacyBatchBytes : 0)
            case (.initial, let value) where batchAllocation && value.hasPrefix(readyPrefix):
                let digits = value.dropFirst(readyPrefix.count)
                guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }),
                      let bytes = Int64(digits), bytes > 0 else { invalidate(); return }
                ready(bytes)
            case (.ready, "EZNTFS/1 DONE"): status = .done
            case (.ready, "EZNTFS/1 UNOPENED"): status = .unopened
            case (_, "EZNTFS/1 ERROR"): status = .ioError; notifyFailure()
            default: invalidate()
            }
            pending.removeAll(keepingCapacity: true)
        }
    }

    private func ready(_ bytes: Int64) {
        batchBytes = bytes
        status = .ready
        DispatchQueue.global(qos: .utility).async(execute: onReady)
    }

    // Drain concurrently without a polling timer, blocking threads or unbounded
    // logs. The source retains itself and the pipe until EOF, then cancels.
    private func watch(_ handle: FileHandle, protocolStream: Bool) {
        let fd = handle.fileDescriptor
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setCancelHandler { try? handle.close() }
        source.setEventHandler { [self] in
            var bytes = [UInt8](repeating: 0, count: 8192)
            let count = Darwin.read(fd, &bytes, bytes.count)
            if count > 0 {
                if protocolStream { consume(Data(bytes.prefix(count))) }
                else { errors.append(contentsOf: bytes.prefix(min(count, 1800 - errors.count))) }
                return
            }
            if count < 0 && (errno == EINTR || errno == EAGAIN) { return }
            if count < 0 || (protocolStream && (!pending.isEmpty || status == .initial || status == .ready)) {
                invalidate()
            }
            source.cancel()
            finishPart()
        }
        source.resume()
    }
}
