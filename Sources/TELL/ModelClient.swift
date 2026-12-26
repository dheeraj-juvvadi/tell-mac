import Darwin
import Foundation
import FoundationModels

nonisolated enum LocalFiles {
  static var directory: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("TELL", isDirectory: true)
  }
  static var executable: URL {
    directory.appendingPathComponent("Engine").resolvingSymlinksInPath()
  }
  static var hasPilot: Bool { FileManager.default.isExecutableFile(atPath: executable.path) }
}

nonisolated enum RunWindow {
  // The external pilot may limit automatic work to its local quiet hours.
  static func localParts(_ date: Date) -> (key: String, minutes: Int) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata") ?? .current
    let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    return (
      String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0),
      (c.hour ?? 0) * 60 + (c.minute ?? 0)
    )
  }
  static func permitted(_ date: Date, explicitDay: String?) -> Bool {
    let (key, minutes) = localParts(date)
    return (30..<540).contains(minutes) || (explicitDay == key && minutes >= 540)
  }
}

nonisolated enum EngineFailure: Error, LocalizedError {
  case missing, stopped, timeout, expired, busy, system, size
  var errorDescription: String? {
    switch self {
    case .missing: "The local TELL engine is unavailable. Choose another model or reconnect it."
    case .stopped: "The model stopped before completing its reply. Try sending the question again."
    case .timeout: "The model stopped responding. Please try again."
    case .expired: "That draft is no longer in memory. Run the question again to inspect it."
    case .busy: "The previous model is still closing. Please try again in a moment."
    case .system: "The on-device model is unavailable. Check Apple Intelligence in System Settings."
    case .size: "This message is too long. Shorten it and try again."
    }
  }
}

/// One low-priority process at a time. Only a private pipe carries chat content.
final class ModelClient {
  private var process: Process?
  private var input: FileHandle?
  private var receiver: Task<Void, Never>?
  private var timeout: Task<Void, Never>?
  private var activeEngine: Engine?
  private var generation = UUID()
  private var pending = false
  private var closing: Process?
  var onEvent: ((Event) -> Void)?
  var onFailure: ((String) -> Void)?
  var onClose: (() -> Void)?
  var running: Bool { process?.isRunning == true }

  func send(_ request: Request, engine: Engine, explicitDay: String?) async throws {
    guard !pending else { throw EngineFailure.busy }
    if request.kind == "inspect" && (!running || activeEngine != .pilot) {
      throw EngineFailure.expired
    }
    if !running || activeEngine != engine || engine == .apple {
      stop()
      for _ in 0..<100 where closing?.isRunning == true {
        try await Task.sleep(for: .milliseconds(25))
      }
      try Task.checkCancellation()
      guard closing?.isRunning != true else { throw EngineFailure.busy }
      try launch(engine, explicitDay: explicitDay)
    }
    guard let input else { throw EngineFailure.stopped }
    var data = try JSONEncoder().encode(request)
    data.append(10)
    guard data.count < 250 * 1024 else { throw EngineFailure.size }
    pending = true
    let id = generation
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(120)) } catch { return }
      guard let self, id == generation, pending else { return }
      fail(EngineFailure.timeout.localizedDescription)
    }
    do {
      try await Self.write(data, to: input)
    } catch {
      if id == generation { stop() }
      throw error
    }
  }

  @concurrent private static func write(_ data: Data, to input: FileHandle) async throws {
    try input.write(contentsOf: data)
  }

  private func launch(_ engine: Engine, explicitDay: String?) throws {
    let exe: URL
    let args: [String]
    switch engine {
    case .pilot:
      guard LocalFiles.hasPilot else { throw EngineFailure.missing }
      exe = LocalFiles.executable
      args = []
    case .apple:
      guard let executable = Bundle.main.executableURL else { throw EngineFailure.missing }
      exe = executable
      args = ["--on-device-worker"]
    }
    let process = Process()
    let source = Pipe()
    let sink = Pipe()
    var env = [
      "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
      "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8",
    ]
    if let explicitDay { env["TELL_AUTHORIZED_DAYTIME_DATE"] = explicitDay }
    process.environment = env
    process.executableURL = URL(fileURLWithPath: "/usr/bin/nice")
    process.arguments = ["-n", "10", exe.path] + args
    process.standardInput = source
    process.standardOutput = sink
    process.standardError = FileHandle.nullDevice
    process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    try process.run()
    self.process = process
    input = source.fileHandleForWriting
    activeEngine = engine
    let token = generation
    let output = sink.fileHandleForReading
    receiver = Task { [weak self] in
      do {
        for try await line in output.bytes.lines {
          guard let self, token == self.generation, !Task.isCancelled else { return }
          guard line.utf8.count < 512 * 1024 else { throw TraceError.invalid }
          let event = try JSONDecoder().decode(Event.self, from: Data(line.utf8))
          self.accept(event)
        }
        guard let self, token == self.generation else { return }
        if pending { fail(EngineFailure.stopped.localizedDescription) } else { stop() }
      } catch {
        guard let self, token == self.generation else { return }
        fail(TraceError.invalid.localizedDescription)
      }
    }
  }

  private func accept(_ event: Event) {
    guard pending else { return }
    if event.kind == "error" {
      fail(event.message ?? EngineFailure.stopped.localizedDescription)
      return
    }
    if ["draft", "done"].contains(event.kind) {
      pending = false
      timeout?.cancel()
    }
    onEvent?(event)
  }

  private func fail(_ message: String) {
    stop()
    onFailure?(message)
  }

  func stop() {
    generation = UUID()
    receiver?.cancel()
    receiver = nil
    timeout?.cancel()
    timeout = nil
    pending = false
    try? input?.close()
    input = nil
    if let process, process.isRunning {
      closing = process
      process.terminate()
    }
    process = nil
    activeEngine = nil
    onClose?()
  }
}

/// Public builds can answer with the system model even without a trace adapter.
/// Foundation Models exposes text, not the pilot's internal measurements.
enum SystemChat {
  static var available: Bool {
    if case .available = SystemLanguageModel.default.availability { return true }
    return false
  }

  static func run() async {
    guard let line = readLine(),
      let req = try? JSONDecoder().decode(Request.self, from: Data(line.utf8)),
      req.kind == "ask", let question = req.question
    else { return }

    func emit(_ event: Event) {
      if var bytes = try? JSONEncoder().encode(event) {
        bytes.append(10)
        try? FileHandle.standardOutput.write(contentsOf: bytes)
      }
    }

    let lockPath = LocalFiles.directory.appendingPathComponent("Model.lock")
    let fd = open(lockPath.path, O_CREAT | O_WRONLY, 0o600)
    defer { if fd >= 0 { close(fd) } }
    guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      emit(
        Event(
          kind: "error", id: req.id, message: "A local model is already running. Try again shortly."
        ))
      return
    }
    guard available else {
      emit(Event(kind: "error", id: req.id, message: EngineFailure.system.localizedDescription))
      return
    }
    let start = ProcessInfo.processInfo.systemUptime
    defer {
      var usage = rusage()
      getrusage(RUSAGE_SELF, &usage)
      let file = LocalFiles.directory.appendingPathComponent("System model metrics.txt")
      let report = "Last helper peak RSS in bytes \(usage.ru_maxrss)\n"
      try? Data(report.utf8).write(to: file, options: .atomic)
    }
    let context = (req.history ?? []).suffix(4).map {
      "User: \($0.question)\nAssistant: \($0.answer)"
    }
    .joined(separator: "\n").suffix(3200)
    let prompt =
      context.isEmpty ? question : "Earlier conversation:\n\(context)\n\nUser: \(question)"
    emit(Event(kind: "loading", id: req.id))
    do {
      let session = LanguageModelSession(
        instructions:
          "Give a helpful, concise response. If you are unsure, say so. Keep factual replies brief."
      )
      let stream = session.streamResponse(
        to: prompt, options: GenerationOptions(maximumResponseTokens: 512))
      for try await snapshot in stream {
        if Task.isCancelled { return }
        emit(
          Event(
            kind: "appleText", id: req.id, seconds: ProcessInfo.processInfo.systemUptime - start,
            text: snapshot.content))
      }
      emit(Event(kind: "done", id: req.id))
    } catch {
      let message =
        "Apple’s on-device model couldn’t finish this reply. Try a shorter or different question."
      emit(Event(kind: "error", id: req.id, message: message))
    }
  }
}
