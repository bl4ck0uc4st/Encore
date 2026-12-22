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

    private static let workers = DispatchQueue(label: "Encore.HelperProcess", qos: .userInitiated, attributes: .concurrent)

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

    /// Asks politely first so partial files are left in a state that can resume.
    func stop() {
        lock.lock()
        let target = pid
        let first = !stopRequested
        stopRequested = true
        let running = target > 0 && !ended
        lock.unlock()
        guard running, first else { return }
        killpg(target, SIGINT)
        for (delay, signal) in [(3.0, SIGTERM), (6.0, SIGKILL)] {
            Self.workers.asyncAfter(deadline: .now() + delay) { [self] in
                lock.lock()
                let stillRunning = !ended
                lock.unlock()
                if stillRunning { killpg(target, signal) }
            }
        }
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
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)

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
        if status == 0 { pid = child }
        lock.unlock()
        close(outPipe[1])
        close(errPipe[1])
        guard status == 0 else {
            close(outPipe[0])
            close(errPipe[0])
            throw Problem(.toolMissing, details: "\(program.lastPathComponent) couldn't start: \(String(cString: strerror(status)))")
        }

        let group = DispatchGroup()
        let readOutput = outPipe[0], readErrors = errPipe[0]
        let box = ExitBox()
        Self.workers.async(group: group) { Self.read(readOutput, output) }
        Self.workers.async(group: group) { Self.read(readErrors, errors) }
        Self.workers.async(group: group) { [self] in
            var status: Int32 = 0
            while waitpid(child, &status, 0) == -1 && errno == EINTR {}
            lock.lock()
            ended = true
            lock.unlock()
            // A leftover grandchild would keep the pipes open forever.
            killpg(child, SIGTERM)
            let signal = status & 0x7f
            box.value = Exit(code: signal == 0 ? (status >> 8) & 0xff : -1, signal: signal)
        }
        group.notify(queue: Self.workers) { completion(box.value) }
    }

    private final class ExitBox: @unchecked Sendable { var value = Exit(code: -1, signal: 0) }

    private static func read(_ descriptor: Int32, _ line: (String) -> Void) {
        defer { close(descriptor) }
        var splitter = LineSplitter()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { break }
            splitter.add(buffer[0..<count], line)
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
