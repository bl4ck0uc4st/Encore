import Darwin
import Foundation

/// Runs a helper program in its own process group. Stopping it also stops whatever it started,
/// which matters because yt-dlp starts FFmpeg and Deno.
final class HelperProcess: @unchecked Sendable {
    struct Exit: Sendable, Equatable {
        var code: Int32
        var signal: Int32
        var isSuccess: Bool { code == 0 && signal == 0 }
    }

    private static let timers = DispatchQueue(label: "Encore.HelperProcess", qos: .userInitiated)
    private static let registry = NSLock()
    nonisolated(unsafe) private static var running: Set<pid_t> = []

    private let lock = NSLock()
    private var pid: pid_t = 0
    private var ended = false
    private var stopRequested = false

    /// Calls `output` and `errors` with whole lines, from background threads.
    func run(_ program: URL, _ arguments: [String], environment: [String: String],
             output: @escaping @Sendable (String) -> Void = { _ in },
             errors: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Exit {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                do {
                    try start(program, arguments, environment, output, errors) { continuation.resume(returning: $0) }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            self.stop()
        }
    }

    /// Runs to the end and returns everything printed to standard output.
    static func capture(_ program: URL, _ arguments: [String], environment: [String: String]) async throws -> (exit: Exit, output: String, errors: [String]) {
        let printed = LineLog(), complaints = LineLog()
        let exit = try await HelperProcess().run(program, arguments, environment: environment,
                                                 output: { printed.add($0) }, errors: { complaints.add($0) })
        try Task.checkCancellation()
        return (exit, printed.lines.joined(separator: "\n"), complaints.lines)
    }

    /// Asks politely first, so files get closed properly. While yt-dlp fetches several parts together it
    /// would only listen once each part is complete, so the firmer signals follow soon.
    func stop() {
        lock.lock()
        let first = !stopRequested
        stopRequested = true
        let running = pid > 0 && !ended
        if first, running { killpg(pid, SIGINT) }
        lock.unlock()
        guard first, running else { return }
        for (delay, signal) in [(0.4, SIGTERM), (2.0, SIGKILL)] {
            Self.timers.asyncAfter(deadline: .now() + delay) { self.send(signal) }
        }
    }

    /// Ends every program that's still running, at once. Without this, one could go on by itself after Encore has quit.
    static func endAll() {
        registry.lock()
        defer { registry.unlock() }
        running.forEach { killpg($0, SIGKILL) }
    }

    private static func note(_ child: pid_t, isRunning: Bool) {
        registry.lock()
        defer { registry.unlock() }
        if isRunning { running.insert(child) } else { running.remove(child) }
    }

    private func send(_ signal: Int32) {
        lock.lock()
        defer { lock.unlock() }
        if !ended { killpg(pid, signal) }
    }

    private func start(_ program: URL, _ arguments: [String], _ environment: [String: String],
                       _ output: @escaping @Sendable (String) -> Void, _ errors: @escaping @Sendable (String) -> Void,
                       _ completion: @escaping @Sendable (Exit) -> Void) throws {
        var outPipe: [Int32] = [-1, -1], errPipe: [Int32] = [-1, -1]
        guard pipe(&outPipe) == 0 else { throw Problem(.unknown, details: "Couldn't start \(program.lastPathComponent).") }
        guard pipe(&errPipe) == 0 else {
            outPipe.forEach { close($0) }
            throw Problem(.unknown, details: "Couldn't start \(program.lastPathComponent).")
        }
        for descriptor in outPipe + errPipe { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], 1)
        posix_spawn_file_actions_adddup2(&actions, errPipe[1], 2)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setpgroup(&attributes, 0)
        // Programs inherit which signals are blocked, and the threads that start them block nearly all.
        // Without this reset, asking yt-dlp to stop would do nothing.
        var blocked = sigset_t(), restored = sigset_t()
        sigemptyset(&blocked)
        sigemptyset(&restored)
        for signal in [SIGHUP, SIGINT, SIGQUIT, SIGPIPE, SIGALRM, SIGTERM, SIGCHLD] { sigaddset(&restored, signal) }
        posix_spawnattr_setsigmask(&attributes, &blocked)
        posix_spawnattr_setsigdefault(&attributes, &restored)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))

        let argv: [UnsafeMutablePointer<CChar>?] = ([program.path] + arguments).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }

        var child: pid_t = 0
        lock.lock()
        guard !stopRequested else {
            lock.unlock()
            (outPipe + errPipe).forEach { close($0) }
            throw CancellationError()
        }
        let status = posix_spawn(&child, program.path, &actions, &attributes, argv, envp)
        if status == 0 {
            pid = child
            Self.note(child, isRunning: true)
        }
        lock.unlock()
        close(outPipe[1])
        close(errPipe[1])
        guard status == 0 else {
            close(outPipe[0])
            close(errPipe[0])
            throw Problem(.toolMissing, details: "\(program.lastPathComponent) couldn't start: \(String(cString: strerror(status)))")
        }

        let readers = DispatchGroup()
        let number = child, readOutput = outPipe[0], readErrors = errPipe[0]
        Self.onThread(in: readers) { Self.read(readOutput, output) }
        Self.onThread(in: readers) { Self.read(readErrors, errors) }
        Self.onThread { completion(self.waitForEnd(of: number, readers)) }
    }

    /// These jobs do nothing but wait, so each gets its own thread. A shared queue runs out of
    /// threads when many downloads wait at once.
    private static func onThread(in group: DispatchGroup? = nil, _ work: @escaping @Sendable () -> Void) {
        group?.enter()
        Thread.detachNewThread {
            work()
            group?.leave()
        }
    }

    private func waitForEnd(of child: pid_t, _ readers: DispatchGroup) -> Exit {
        // This looks without collecting. Until the program is collected its number stays taken, so
        // the signals below can't reach a stranger.
        var details = siginfo_t()
        while waitid(P_PID, id_t(child), &details, WEXITED | WNOWAIT) == -1 && errno == EINTR {}
        // Anything it left running would keep the pipes open forever.
        killpg(child, SIGTERM)
        if readers.wait(timeout: .now() + 2) == .timedOut {
            killpg(child, SIGKILL)
            _ = readers.wait(timeout: .now() + 60)
        }
        lock.lock()
        ended = true
        lock.unlock()
        Self.note(child, isRunning: false)
        var status: Int32 = 0
        while waitpid(child, &status, 0) == -1 && errno == EINTR {}
        let signal = status & 0x7f
        return Exit(code: signal == 0 ? (status >> 8) & 0xff : -1, signal: signal)
    }

    private static func read(_ descriptor: Int32, _ line: (String) -> Void) {
        defer { close(descriptor) }
        var splitter = LineSplitter()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { break }
            autoreleasepool { splitter.add(buffer[0..<count], line) }
        }
        splitter.finish(line)
    }
}

/// Cuts a stream of bytes into lines. A single line can be several megabytes when it holds a
/// video's details, so already searched bytes aren't searched again.
struct LineSplitter {
    private var pending: [UInt8] = []

    mutating func add(_ bytes: ArraySlice<UInt8>, _ line: (String) -> Void) {
        var start = bytes.startIndex
        while let end = bytes[start...].firstIndex(where: { $0 == 10 || $0 == 13 }) {
            pending.append(contentsOf: bytes[start..<end])
            flush(line)
            start = end + 1
        }
        pending.append(contentsOf: bytes[start...])
    }

    mutating func finish(_ line: (String) -> Void) { flush(line) }

    private mutating func flush(_ line: (String) -> Void) {
        if !pending.isEmpty { line(String(decoding: pending, as: UTF8.self)) }
        pending.removeAll(keepingCapacity: true)
    }
}

/// Lines collected from a background thread.
final class LineLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    private let limit: Int

    init(limit: Int = .max) { self.limit = limit }

    func add(_ line: String) {
        lock.lock()
        stored.append(line)
        if stored.count > limit { stored.removeFirst(stored.count - limit) }
        lock.unlock()
    }

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}
