import Foundation
import Darwin

/// What a finished child process left behind.
public struct CLIOutcome: Sendable {
    public var stdout: Data
    public var stderr: Data
    public var status: Int32
    public var timedOut: Bool
    public var duration: TimeInterval
    public var stdoutText: String { String(decoding: stdout, as: UTF8.self) }
    public var stderrText: String { String(decoding: stderr, as: UTF8.self) }
}

public enum CLIRunnerError: Error, Equatable {
    case notFound(String)
    case launchFailed
}

/// Runs a local CLI safely: an absolute path and an argument array (never a shell), the prompt on stdin,
/// a fresh empty temp working directory, a minimal environment, a timeout, and a kill on timeout or on
/// task cancellation.
public enum CLIRunner {
    /// Output beyond this is dropped (an answer is a few KB).
    static let maxOutput = 4 << 20
    private static let ignoreSIGPIPE: Void = { signal(SIGPIPE, SIG_IGN) }()

    /// The child's whole environment: HOME, PATH (the binary's folder + system folders), LANG, and USER
    /// (Claude Code finds its login in the Keychain by user name; without USER it reports "Not logged in").
    public static func childEnvironment(executable: URL, home: String = NSHomeDirectory(), user: String = NSUserName()) -> [String: String] {
        var dirs = [executable.deletingLastPathComponent().path]
        for d in ["/usr/bin", "/bin", "/usr/sbin", "/sbin"] where !dirs.contains(d) { dirs.append(d) }
        return ["HOME": home, "PATH": dirs.joined(separator: ":"), "LANG": "en_US.UTF-8", "USER": user]
    }

    /// Throws `CLIRunnerError.notFound` for a missing binary and `CancellationError` when the task was
    /// cancelled (the child is killed first). A timeout returns an outcome with `timedOut` set.
    public static func run(executable: URL, arguments: [String], stdin: Data?, environment: [String: String],
                           timeout: TimeInterval) async throws -> CLIOutcome {
        _ = ignoreSIGPIPE
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw CLIRunnerError.notFound(executable.path) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("macdict-ai-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Only an empty folder is removed (rmdir fails on anything inside, so nothing a child wrote is lost).
        defer { rmdir(dir.path) }
        let child = ChildRun(executable: executable, arguments: arguments, environment: environment, cwd: dir)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<CLIOutcome, Error>) in
                child.begin(cont, stdin: stdin, timeout: timeout)
            }
        } onCancel: {
            child.cancel()
        }
    }
}

/// One child process. All state behind one lock; the continuation resumes exactly once.
final class ChildRun: @unchecked Sendable {
    private let lock = NSLock()
    private let process = Process()
    private let outPipe = Pipe(), errPipe = Pipe(), inPipe = Pipe()
    private var out = Data(), err = Data()
    private var outEOF = false, errEOF = false, exited = false, graceOver = false
    private var timedOut = false, cancelled = false, finished = false, launched = false
    private var continuation: CheckedContinuation<CLIOutcome, Error>?
    private let start = Date()

    init(executable: URL, arguments: [String], environment: [String: String], cwd: URL) {
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = cwd
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = inPipe
    }

    func begin(_ cont: CheckedContinuation<CLIOutcome, Error>, stdin: Data?, timeout: TimeInterval) {
        lock.lock()
        if cancelled { lock.unlock(); cont.resume(throwing: CancellationError()); return }
        continuation = cont
        lock.unlock()

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in self?.read(h, isOut: true) }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in self?.read(h, isOut: false) }
        process.terminationHandler = { [weak self] _ in
            guard let self else { return }
            self.lock.lock(); self.exited = true; self.lock.unlock()
            // A grandchild may keep the pipes open after the child exits: don't wait for EOF forever.
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                self.lock.lock(); self.graceOver = true; self.lock.unlock()
                self.finishIfDone()
            }
            self.finishIfDone()
        }
        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            finish(throwing: CLIRunnerError.launchFailed)
            return
        }
        lock.lock(); launched = true; let cancelledMeanwhile = cancelled; lock.unlock()
        if cancelledMeanwhile { kill() }

        let writer = inPipe.fileHandleForWriting
        DispatchQueue.global().async {
            if let stdin, !stdin.isEmpty { try? writer.write(contentsOf: stdin) }
            try? writer.close()
        }
        // Wall-clock deadline: a plain `.now()` deadline does not count time the Mac spends asleep, so on a laptop that naps
        // (lid closed, maintenance sleep) a 180 s limit could stretch to many minutes.
        DispatchQueue.global().asyncAfter(wallDeadline: .now() + timeout) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let live = !self.exited && !self.finished
            if live { self.timedOut = true }
            self.lock.unlock()
            if live { self.kill() }
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let live = launched && !exited
        lock.unlock()
        if live { kill() }
    }

    /// SIGTERM, then SIGKILL if it is still there 1.5 s later (also its process group when it leads one).
    private func kill() {
        let pid = process.processIdentifier
        guard pid > 0 else { return }
        Darwin.kill(pid, SIGTERM)
        if getpgid(pid) == pid, pid != getpgrp() { killpg(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.process.isRunning else { return }
            Darwin.kill(pid, SIGKILL)
            if getpgid(pid) == pid, pid != getpgrp() { killpg(pid, SIGKILL) }
        }
    }

    private func read(_ h: FileHandle, isOut: Bool) {
        let d = h.availableData
        lock.lock()
        if d.isEmpty {
            h.readabilityHandler = nil
            if isOut { outEOF = true } else { errEOF = true }
        } else if isOut {
            if out.count < CLIRunner.maxOutput { out.append(d) }
        } else if err.count < CLIRunner.maxOutput {
            err.append(d)
        }
        lock.unlock()
        if d.isEmpty { finishIfDone() }
    }

    private func finishIfDone() {
        lock.lock()
        guard !finished, exited, (outEOF && errEOF) || graceOver, let cont = continuation else { lock.unlock(); return }
        finished = true
        continuation = nil
        let outcome = CLIOutcome(stdout: out, stderr: err, status: process.terminationStatus, timedOut: timedOut,
                                 duration: Date().timeIntervalSince(start))
        let wasCancelled = cancelled && !timedOut
        lock.unlock()
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        if wasCancelled { cont.resume(throwing: CancellationError()) } else { cont.resume(returning: outcome) }
    }

    private func finish(throwing error: Error) {
        lock.lock()
        guard !finished, let cont = continuation else { lock.unlock(); return }
        finished = true
        continuation = nil
        lock.unlock()
        cont.resume(throwing: error)
    }
}
