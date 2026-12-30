import Foundation

public struct CommandOutput: Equatable, Sendable {
    public let status: Int32
    public let output: String

    public init(status: Int32, output: String) {
        self.status = status
        self.output = output
    }
}

/// Runs short-lived read-only command-line tools and captures stdout/stderr.
public enum CommandRunner {
    public static func run(_ path: String, _ arguments: [String]) -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            return CommandOutput(status: process.terminationStatus, output: output)
        } catch {
            return CommandOutput(status: -1, output: "Failed to launch \(path): \(error.localizedDescription)")
        }
    }
}
