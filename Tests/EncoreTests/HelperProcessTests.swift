import Darwin
import Foundation
import Testing
@testable import Encore

struct LineSplitterTests {
    private func lines(_ chunks: [String]) -> [String] {
        var splitter = LineSplitter(), found: [String] = []
        for chunk in chunks { splitter.add(ArraySlice(Array(chunk.utf8))) { found.append($0) } }
        splitter.finish { found.append($0) }
        return found
    }

    @Test func cutsLines() {
        #expect(lines(["one\ntwo\r\nthree"]) == ["one", "two", "three"])
        #expect(lines(["on", "e\nt", "", "wo\n"]) == ["one", "two"])
        #expect(lines(["10%\r20%\r30%"]) == ["10%", "20%", "30%"])
        #expect(lines(["\n\n", "\n"]).isEmpty)
        #expect(lines([]).isEmpty)
    }

    @Test func keepsLettersSplitBetweenChunks() {
        let bytes = Array("夜に駆ける 🎵\nnext\n".utf8)
        for size in 1...7 {
            var splitter = LineSplitter(), found: [String] = []
            for start in stride(from: 0, to: bytes.count, by: size) { splitter.add(bytes[start..<min(start + size, bytes.count)]) { found.append($0) } }
            splitter.finish { found.append($0) }
            #expect(found == ["夜に駆ける 🎵", "next"])
        }
    }

    @Test func takesVeryLongLines() {
        var splitter = LineSplitter(), found: [Int] = []
        let chunk = [UInt8](repeating: 97, count: 65_536)
        for _ in 0..<80 { splitter.add(chunk[...]) { found.append($0.utf8.count) } }
        splitter.add([10][...]) { found.append($0.utf8.count) }
        #expect(found == [80 * 65_536])
    }
}

@Suite(.timeLimit(.minutes(2)))
struct HelperProcessTests {
    private let shell = URL(filePath: "/bin/sh")
    private let environment = ["PATH": "/usr/bin:/bin"]

    private func isAlive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

    /// Waits a little for a stopped program to disappear from the list.
    private func isGone(_ pid: pid_t) async -> Bool {
        for _ in 0..<100 where isAlive(pid) { try? await Task.sleep(for: .milliseconds(20)) }
        return !isAlive(pid)
    }

    @Test func readsBothOutputsAndTheExitCode() async throws {
        let result = try await HelperProcess.capture(shell, ["-c", "echo one; echo oops >&2; printf two; exit 3"], environment: environment)
        #expect(result.output == "one\ntwo")
        #expect(result.errors == ["oops"])
        #expect(result.exit == HelperProcess.Exit(code: 3, signal: 0))
        #expect(!result.exit.isSuccess)
    }

    @Test func passesArgumentsAndEnvironmentUntouched() async throws {
        let odd = "a b \"c\" $HOME 'd' \\ ; | & * é"
        let result = try await HelperProcess.capture(shell, ["-c", "printf '%s|%s' \"$1\" \"$NOTE\"", "sh", odd], environment: ["NOTE": "x y"])
        #expect(result.output == odd + "|x y")
        #expect(result.exit.isSuccess)
    }

    @Test func readsMegabytesOnOneLine() async throws {
        let result = try await HelperProcess.capture(shell, ["-c", "head -c 6000000 /dev/zero | tr '\\0' 'a'; echo; echo end"], environment: environment)
        #expect(result.output.utf8.count == 6_000_004)
        #expect(result.output.hasSuffix("a\nend"))
    }

    @Test func explainsAMissingProgram() async {
        do {
            _ = try await HelperProcess.capture(URL(filePath: "/nowhere/tool"), [], environment: [:])
            Issue.record("it started")
        } catch {
            #expect(Problem.wrap(error).kind == .toolMissing)
        }
    }

    /// The program gets the polite signal, so it can close its files.
    @Test func stopsPolitely() async throws {
        let ready = Collector<String>()
        let start = ProcessInfo.processInfo.systemUptime
        let task = Task {
            try await HelperProcess().run(shell, ["-c", "trap 'echo closing; exit 5' INT; echo ready; while :; do sleep 0.05; done"], environment: environment,
                                          output: { ready.add($0) })
        }
        while ready.values.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        let exit = try await task.value
        #expect(exit == HelperProcess.Exit(code: 5, signal: 0))
        #expect(ready.values == ["ready", "closing"])
        #expect(ProcessInfo.processInfo.systemUptime - start < 1.9)
    }

    @Test func stopsWhateverTheProgramStarted() async throws {
        let printed = Collector<String>()
        let task = Task {
            try await HelperProcess().run(shell, ["-c", "sleep 300 & echo $!; wait"], environment: environment, output: { printed.add($0) })
        }
        while printed.values.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let grandchild = try #require(printed.values.first.flatMap { pid_t($0) })
        #expect(isAlive(grandchild))
        task.cancel()
        let exit = try await task.value
        #expect(!exit.isSuccess)
        #expect(await isGone(grandchild))
    }

    @Test func clearsAwayWhatAFinishedProgramLeftRunning() async throws {
        let start = ProcessInfo.processInfo.systemUptime
        let result = try await HelperProcess.capture(shell, ["-c", "sleep 300 & echo $!"], environment: environment)
        #expect(result.exit.isSuccess)
        #expect(await isGone(try #require(pid_t(result.output))))
        #expect(ProcessInfo.processInfo.systemUptime - start < 4)
    }

    /// yt-dlp puts off the polite signal until every part it's fetching is complete.
    @Test func doesntWaitLongForAnAnswer() async throws {
        let printed = Collector<String>()
        let task = Task {
            try await HelperProcess().run(shell, ["-c", "trap '' INT; echo ready; while :; do sleep 0.05; done"], environment: environment, output: { printed.add($0) })
        }
        while printed.values.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let start = ProcessInfo.processInfo.systemUptime
        task.cancel()
        let exit = try await task.value
        #expect(exit.signal == SIGTERM)
        #expect(ProcessInfo.processInfo.systemUptime - start < 1.5)
    }

    @Test func forcesAStubbornProgram() async throws {
        let printed = Collector<String>()
        let task = Task {
            try await HelperProcess().run(shell, ["-c", "trap '' INT TERM; echo ready; while :; do sleep 0.05; done"], environment: environment, output: { printed.add($0) })
        }
        while printed.values.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        let exit = try await task.value
        #expect(exit.signal == SIGKILL)
    }

    @Test func doesntStartWhenAlreadyCancelled() async throws {
        let mark = FileManager.default.temporaryDirectory.appending(path: "encore-\(UUID().uuidString)")
        let task = Task {
            try? await Task.sleep(for: .seconds(5))
            return try await HelperProcess().run(shell, ["-c", "touch \"$1\"", "sh", mark.path], environment: environment)
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: mark.path))
    }

    /// Far more than a shared queue has threads for.
    @Test func runsManyAtOnce() async throws {
        let start = ProcessInfo.processInfo.systemUptime
        let sum = try await withThrowingTaskGroup(of: Int.self) { group in
            for number in 0..<80 {
                group.addTask {
                    let result = try await HelperProcess.capture(shell, ["-c", "sleep 1; echo \(number)"], environment: environment)
                    return Int(result.output) ?? -1
                }
            }
            return try await group.reduce(0, +)
        }
        #expect(sum == (0..<80).reduce(0, +))
        #expect(ProcessInfo.processInfo.systemUptime - start < 15)
    }
}
