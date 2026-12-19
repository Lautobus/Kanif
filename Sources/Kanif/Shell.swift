import Foundation

/// Runs command-line tools (the bundled ones, macOS's own): the one way Kanif starts a process.
/// Foundation only, so the download pipeline that uses it can be checked outside the app.
enum Shell {
    /// What a command did: its exit status (-1 if it couldn't start), what it printed and its
    /// errors (the reason it couldn't start, then). Both are empty when its lines went to `onLine`.
    struct Result: Sendable {
        var status: Int32
        var output: String
        var error: String
    }

    /// How a command stops when the task running it is cancelled.
    enum Stop: Sendable {
        /// Ctrl-C; then, if it is still running, SIGTERM 5 seconds later and SIGKILL 10 seconds
        /// later: a tool that ignores Ctrl-C never keeps the work waiting for it (a retry, a quit).
        case interrupt
        /// A text typed on its input, for a tool that stops cleanly that way (screencapture's
        /// recording); Ctrl-C if it is still running 3 seconds later.
        case typing(String)
    }

    /// Runs a command until it ends, reading what it prints while it runs, so that a long output
    /// can't fill a pipe and block it. `onLine`: each line (output and errors) handed over as it
    /// comes, on a background thread, instead of kept. `environment`: variables added to the
    /// inherited ones. Cancelling the task stops the command (`stop`); it returns once every line
    /// has been read.
    @discardableResult
    static func run(_ path: String, _ arguments: [String], environment: [String: String] = [:], stop: Stop = .interrupt,
                    onLine: (@Sendable (_ line: String, _ isError: Bool) -> Void)? = nil) async -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        if !environment.isEmpty { process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 } }
        let input: Pipe? = if case .typing = stop { Pipe() } else { nil }
        process.standardInput = input ?? FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors

        final class Kept: @unchecked Sendable {
            let lock = NSLock()
            var output = Data(), error = Data()
        }
        let kept = Kept()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let group = DispatchGroup()
                for (pipe, isError) in [(output, false), (errors, true)] {
                    group.enter()
                    DispatchQueue.global().async {
                        let handle = pipe.fileHandleForReading
                        guard let onLine else {
                            let data = handle.readDataToEndOfFile()
                            kept.lock.withLock { if isError { kept.error = data } else { kept.output = data } }
                            group.leave()
                            return
                        }
                        var buffer = Data()
                        while case let data = handle.availableData, !data.isEmpty {
                            buffer.append(data)
                            // yt-dlp ends progress lines with a carriage return.
                            while let end = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                                let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
                                buffer.removeSubrange(buffer.startIndex...end)
                                if !line.isEmpty { onLine(line, isError) }
                            }
                        }
                        if !buffer.isEmpty { onLine(String(decoding: buffer, as: UTF8.self), isError) }
                        group.leave()
                    }
                }
                process.terminationHandler = { finished in
                    group.notify(queue: .global()) {
                        let (out, err) = kept.lock.withLock { (kept.output, kept.error) }
                        continuation.resume(returning: Result(status: finished.terminationStatus,
                                                              output: String(decoding: out, as: UTF8.self),
                                                              error: String(decoding: err, as: UTF8.self)))
                    }
                }
                do {
                    guard !Task.isCancelled else { throw CancellationError() }
                    try process.run()
                } catch {
                    // Never started: close the pipes so the readers stop.
                    try? output.fileHandleForWriting.close()
                    try? errors.fileHandleForWriting.close()
                    let reason = error is CancellationError ? "" : error.localizedDescription
                    group.notify(queue: .global()) { continuation.resume(returning: Result(status: -1, output: "", error: reason)) }
                }
            }
        } onCancel: {
            guard process.isRunning else { return }
            switch stop {
            case .interrupt:
                process.interrupt()
                let id = process.processIdentifier
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                    if process.isRunning { process.terminate() }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                    if process.isRunning { kill(id, SIGKILL) }
                }
            case .typing(let text):
                try? input?.fileHandleForWriting.write(contentsOf: Data(text.utf8))
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                    if process.isRunning { process.interrupt() }
                }
            }
        }
    }
}
