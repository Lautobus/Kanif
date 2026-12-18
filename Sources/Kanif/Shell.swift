import Foundation

/// Runs command-line tools (the bundled ones, macOS's own). Foundation only, so the download
/// pipeline that uses it can be checked outside the app.
enum Shell {
    /// Runs a command and returns what it printed and its error output, separately.
    /// `environment`: variables added to the inherited ones.
    static func runCapturing(_ path: String, _ arguments: [String],
                             environment: [String: String] = [:]) async -> (status: Int32, output: String, error: String) {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            if !environment.isEmpty { process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 } }
            let output = Pipe(), error = Pipe()
            process.standardOutput = output
            process.standardError = error
            // Read while running, so a long output cannot fill the pipe and block the process.
            final class Collected: @unchecked Sendable { var out = Data(); var err = Data() }
            let collected = Collected()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async { collected.out = output.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            group.enter()
            DispatchQueue.global().async { collected.err = error.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            process.terminationHandler = { finished in
                group.notify(queue: .global()) {
                    continuation.resume(returning: (finished.terminationStatus,
                                                    String(decoding: collected.out, as: UTF8.self),
                                                    String(decoding: collected.err, as: UTF8.self)))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: (-1, "", error.localizedDescription))
            }
        }
    }

    @discardableResult
    static func run(_ path: String, _ arguments: [String]) async -> (status: Int32, output: String) {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                let data = output.fileHandleForReading.readDataToEndOfFile()
                continuation.resume(returning: (finished.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: (-1, ""))
            }
        }
    }

    /// Runs a command and hands over each line it prints (output and errors) as it comes, on a
    /// background thread. Cancelling the task interrupts the command, as Ctrl-C would. Returns its
    /// exit status, once every line has been handed over.
    static func stream(_ path: String, _ arguments: [String], environment: [String: String] = [:],
                       onLine: @escaping @Sendable (_ line: String, _ isError: Bool) -> Void) async -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        if !environment.isEmpty { process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 } }
        process.standardInput = FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let group = DispatchGroup()
                for (pipe, isError) in [(output, false), (errors, true)] {
                    group.enter()
                    DispatchQueue.global().async {
                        let handle = pipe.fileHandleForReading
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
                    group.notify(queue: .global()) { continuation.resume(returning: finished.terminationStatus) }
                }
                do {
                    guard !Task.isCancelled else { throw CancellationError() }
                    try process.run()
                } catch {
                    // Never started: close the pipes so the readers stop.
                    try? output.fileHandleForWriting.close()
                    try? errors.fileHandleForWriting.close()
                    group.notify(queue: .global()) { continuation.resume(returning: -1) }
                }
            }
        } onCancel: {
            if process.isRunning { process.interrupt() }
        }
    }
}
