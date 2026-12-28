import Foundation

nonisolated enum ScriptRunner {
    struct Output: Sendable {
        let stdout: String
        let stderr: String
        let status: Int32
    }

    @concurrent
    static func run(_ source: String, timeout: Double = 6) async -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = source
            .components(separatedBy: "\n")
            .flatMap { ["-e", $0] }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return Output(stdout: "", stderr: error.localizedDescription, status: -1)
        }

        nonisolated(unsafe) let proc = process
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if proc.isRunning {
                proc.terminate()
            }
        }

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let stdout = (String(data: stdoutData, encoding: .utf8) ?? "")
            .trimmingCharacters(in: CharacterSet.newlines)
        let stderr = (String(data: stderrData, encoding: .utf8) ?? "")
            .trimmingCharacters(in: CharacterSet.newlines)

        return Output(stdout: stdout, stderr: stderr, status: process.terminationStatus)
    }
}
