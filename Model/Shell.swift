//
//  Shell.swift
//  NUPTool
//
//  Small helpers for running a command and collecting what it prints.
//

import Foundation

nonisolated struct ShellResult: Sendable {
    let status: Int32
    let output: String

    var succeeded: Bool { status == 0 }
}

nonisolated enum Shell {
    /// Runs `executable` to completion off the main thread, with stdout and stderr merged.
    static func run(_ executable: String, _ arguments: [String], environment: [String: String]? = nil) async -> ShellResult {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(filePath: executable)
            process.arguments = arguments
            if let environment { process.environment = environment }
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                return ShellResult(status: -1, output: error.localizedDescription)
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return ShellResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
        }.value
    }

    /// Reads a handle to its end off the main thread.
    static func readToEnd(_ handle: FileHandle) async -> String {
        await Task.detached {
            String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
        }.value
    }

    /// Starts `executable` and streams its merged stdout and stderr line by line.
    static func stream(_ executable: String, _ arguments: [String], environment: [String: String]? = nil,
                       currentDirectory: URL? = nil) throws -> RunningProcess {
        try RunningProcess(executable: executable, arguments: arguments, environment: environment, currentDirectory: currentDirectory)
    }

    /// Quotes a value for zsh, for the commands the setup screen shows.
    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// A child process whose output arrives as lines. Carriage returns end a line too,
/// so a progress counter redrawn in place (`\r`) arrives as a line per update.
nonisolated final class RunningProcess: @unchecked Sendable {
    let lines: AsyncStream<String>
    private let process = Process()
    private let exit: Task<Int32, Never>

    init(executable: String, arguments: [String], environment: [String: String]?, currentDirectory: URL?) throws {
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let (lines, lineContinuation) = AsyncStream<String>.makeStream()
        self.lines = lines
        let (exits, exitContinuation) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { finished in
            exitContinuation.yield(finished.terminationStatus)
            exitContinuation.finish()
        }
        exit = Task {
            var code: Int32 = -1
            for await status in exits { code = status }
            return code
        }

        try process.run()

        let handle = pipe.fileHandleForReading
        Thread.detachNewThread {
            var buffer = Data()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                    let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex...end)
                    if !line.isEmpty { lineContinuation.yield(line) }
                }
            }
            if !buffer.isEmpty { lineContinuation.yield(String(decoding: buffer, as: UTF8.self)) }
            lineContinuation.finish()
        }
    }

    /// The exit status, once the process has ended.
    func wait() async -> Int32 { await exit.value }

    /// SIGTERM.
    func terminate() {
        if process.isRunning { process.terminate() }
    }
}
