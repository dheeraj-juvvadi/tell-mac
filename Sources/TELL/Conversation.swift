import Foundation

nonisolated enum Engine: String, Codable, CaseIterable, Identifiable {
  case pilot, apple
  var id: Self { self }
  var name: String { self == .pilot ? "Qwen3 1.7B" : "Apple on-device" }
}

nonisolated enum Verdict: String, Codable {
  case release, flag, withhold, unscored

  var label: String {
    switch self {
    case .release: "Released"
    case .flag: "Flagged"
    case .withhold: "Withheld"
    case .unscored: "Not scored"
    }
  }

  var symbol: String {
    switch self {
    case .release: "checkmark.circle"
    case .flag: "flag"
    case .withhold: "hand.raised"
    case .unscored: "minus.circle"
    }
  }

  var needsReview: Bool { self == .flag || self == .withhold }
}

nonisolated struct Reading: Codable, Equatable {
  let seconds: Double
  let score: Double
  let logp: Double
  let rms: [Float]

  init(seconds: Double, score: Double, logp: Double, rms: [Float]) {
    self.seconds = seconds
    self.score = score
    self.logp = logp
    self.rms = rms
  }

  // Binary property lists are much smaller with one contiguous buffer per sample.
  enum Key: CodingKey { case seconds, score, logp, rms }
  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: Key.self)
    seconds = try fields.decode(Double.self, forKey: .seconds)
    score = try fields.decode(Double.self, forKey: .score)
    logp = try fields.decode(Double.self, forKey: .logp)
    let data = try fields.decode(Data.self, forKey: .rms)
    guard data.count == Pass.width * MemoryLayout<Float>.size else { throw TraceError.invalid }
    var buffer = [Float](repeating: 0, count: Pass.width)
    _ = buffer.withUnsafeMutableBytes { data.copyBytes(to: $0) }
    guard buffer.allSatisfy({ $0.isFinite && $0 >= 0 }),
      (0...1).contains(score), logp.isFinite, seconds.isFinite
    else { throw TraceError.invalid }
    rms = buffer
  }

  func encode(to encoder: Encoder) throws {
    var fields = encoder.container(keyedBy: Key.self)
    try fields.encode(seconds, forKey: .seconds)
    try fields.encode(score, forKey: .score)
    try fields.encode(logp, forKey: .logp)
    try fields.encode(rms.withUnsafeBytes { Data($0) }, forKey: .rms)
  }
}

nonisolated struct Pass: Codable {
  static let layers = 28
  static let groups = 16
  static let width = layers * groups
  var inputTokens = 0
  var contextTurns = 0
  var probe = 13
  var flagAt = 0.3
  var releaseAt = 0.8
  var samples = [Reading]()
  var verdict: Verdict?
  var score: Double?
  var reason: String?
  var answer: String?
  var seconds: Double = 0
  var peakBytes = 0
  var canInspect = false

  var label: String {
    switch reason {
    case "length": "Token limit"
    case "empty": "No response"
    case "abstain": "Abstained"
    default: verdict?.label ?? "Generating"
    }
  }

  var summary: String {
    if reason == "length" {
      return "The model reached its token limit before finishing. Try asking for a shorter answer."
    }
    if reason == "abstain" { return "The model said it didn’t know the answer." }
    if reason == "empty" { return "The model returned an empty answer." }
    guard let score else { return "No score is available for this answer." }
    return
      "The draft scored \(score.formattedScore). TELL releases answers from \(releaseAt.formatted(.number.precision(.fractionLength(2)))) on this pilot."
  }
}

nonisolated enum TraceError: Error, LocalizedError {
  case invalid
  var errorDescription: String? {
    "The model sent an incomplete or incompatible response. No draft was released."
  }
}

nonisolated enum Phase: String, Codable {
  case starting, loading, generating, classifying, retrying, finished, cancelled, failed
  var isRunning: Bool {
    switch self {
    case .finished, .cancelled, .failed: false
    default: true
    }
  }
}

nonisolated struct Turn: Identifiable, Codable {
  var id = UUID()
  var date = Date()
  var question: String
  var model: Engine
  var recheck: Bool
  var phase: Phase = .starting
  var passes = [Pass]()
  var error: String?
  var response: String? { phase == .finished ? passes.last?.answer : nil }
  var seconds: Double { passes.reduce(0) { $0 + $1.seconds } }
  var needsReview: Bool { passes.contains { $0.verdict?.needsReview == true } }
  var final: Pass? { passes.last }
  var summary: String {
    guard let last = final else { return "" }
    if passes.count == 2, let a = passes.first?.score, let b = last.score, last.verdict != .release
    {
      let change =
        a == b
        ? "Both scored \(a.formattedScore)."
        : "The score \(b > a ? "rose" : "fell") from \(a.formattedScore) to \(b.formattedScore) on the second try."
      return "Both drafts scored below the release threshold. \(change)"
    }
    return last.summary
  }

  var status: String {
    switch phase {
    case .starting: "Connecting to \(model.name)…"
    case .loading: "Loading \(model.name)…"
    case .generating: passes.count > 1 ? "Writing a second draft…" : "Writing an answer…"
    case .classifying: "Checking the draft…"
    case .retrying: "Rechecking the question…"
    case .finished: final?.label ?? "Finished"
    case .cancelled: "Stopped"
    case .failed: "Couldn’t finish"
    }
  }

  // The wire contract keeps partial tokens and held drafts off the transcript.
  mutating func receive(_ event: Event) throws {
    guard phase.isRunning, event.id == id.uuidString else { throw TraceError.invalid }
    switch event.kind {
    case "loading":
      guard phase == .starting else { throw TraceError.invalid }
      phase = .loading
    case "start":
      guard model == .pilot, passes.count < 2,
        phase == .starting || phase == .loading || phase == .retrying,
        event.layers == Pass.layers, event.groups == Pass.groups,
        let probe = event.probe, (0..<Pass.layers).contains(probe),
        let low = event.flagAt, let high = event.releaseAt, 0 <= low, low < high, high <= 1,
        let inputs = event.inputTokens, inputs > 0, inputs <= 1024,
        let context = event.contextTurns, (0...6).contains(context)
      else { throw TraceError.invalid }
      passes.append(
        Pass(inputTokens: inputs, contextTurns: context, probe: probe, flagAt: low, releaseAt: high)
      )
      phase = .generating
    case "sample":
      guard phase == .generating, model == .pilot, let pass = final, pass.samples.count < 64,
        let score = event.score, (0...1).contains(score),
        let lp = event.logp, lp.isFinite, lp <= 1e-6,
        let time = event.seconds, time.isFinite, time >= (pass.samples.last?.seconds ?? 0),
        let rms = event.rms, rms.count == Pass.width,
        rms.allSatisfy({ $0.isFinite && $0 >= 0 })
      else { throw TraceError.invalid }
      passes[passes.count - 1].samples.append(
        Reading(seconds: time, score: score, logp: lp, rms: rms))
    case "classifying":
      guard phase == .generating, model == .pilot else { throw TraceError.invalid }
      phase = .classifying
    case "result":
      guard phase == .classifying, var pass = final, let action = event.action, action != .unscored,
        let time = event.seconds, time.isFinite, time >= (pass.samples.last?.seconds ?? 0),
        let reason = event.reason
      else { throw TraceError.invalid }
      if let score = event.score {
        let expected: Verdict =
          score >= pass.releaseAt ? .release : (score >= pass.flagAt ? .flag : .withhold)
        guard reason == "score", (0...1).contains(score), action == expected, !pass.samples.isEmpty
        else {
          throw TraceError.invalid
        }
      } else {
        guard ["empty", "length", "abstain"].contains(reason), action == .withhold else {
          throw TraceError.invalid
        }
      }
      if action == .release {
        guard let text = event.text, !text.isEmpty else { throw TraceError.invalid }
        pass.answer = text
      } else if event.text != nil {
        throw TraceError.invalid
      }
      pass.score = event.score
      pass.reason = reason
      pass.seconds = time
      pass.peakBytes = event.peakBytes ?? 0
      pass.verdict = action
      pass.canInspect = event.inspectable == true && action.needsReview && event.score != nil
      passes[passes.count - 1] = pass
      if recheck && passes.count == 1 && action.needsReview && pass.score != nil {
        phase = .retrying
      }
    case "appleText":
      guard model == .apple, let text = event.text else { throw TraceError.invalid }
      phase = .generating
      passes = [Pass(verdict: .unscored, answer: text, seconds: event.seconds ?? 0)]
    case "done":
      guard let final, final.verdict != nil, phase != .retrying,
        model != .apple || final.answer?.isEmpty == false
      else { throw TraceError.invalid }
      phase = .finished
    default: throw TraceError.invalid
    }
  }
}

nonisolated struct Conversation: Identifiable, Codable {
  var id = UUID()
  var title = "New chat"
  var updated = Date()
  var pinned = false
  var turns = [Turn]()

  var needsReview: Bool { turns.contains(where: \.needsReview) }
  var safeHistory: [ContextPair] {
    turns.compactMap { turn in
      guard let answer = turn.response, !turn.needsReview else { return nil }
      return ContextPair(question: turn.question, answer: answer)
    }.suffix(6).map { $0 }
  }

  func matches(_ text: String) -> Bool {
    text.isEmpty || title.localizedCaseInsensitiveContains(text)
      || turns.contains {
        $0.question.localizedCaseInsensitiveContains(text)
          || $0.response?.localizedCaseInsensitiveContains(text) == true
      }
  }

  var markdown: String {
    var lines = ["# \(title)", ""]
    for turn in turns {
      lines += [
        "## \(turn.question)", "",
        turn.response ?? (turn.phase == .finished ? turn.summary : turn.status), "",
      ]
      if turn.needsReview { lines += ["**Review suggested. This response may be wrong.**", ""] }
      let details = turn.passes.compactMap { pass -> String? in
        guard pass.verdict != nil else { return nil }
        return pass.label + (pass.score.map { " (\($0.formattedScore))" } ?? "")
      }
      lines += [
        "\(turn.model.name) · \((details.isEmpty ? [turn.status] : details).joined(separator: " → "))",
        "",
      ]
    }
    if turns.contains(where: { $0.model == .pilot }) {
      lines.append("Pilot scores are experimental and do not certify factual accuracy.")
    }
    return lines.joined(separator: "\n")
  }
}

nonisolated extension Double {
  var formattedScore: String {
    if self > 0.999 && self < 1 { return ">0.999" }
    if self > 0 && self < 0.001 { return "<0.001" }
    return formatted(.number.precision(.fractionLength(3)))
  }
  var duration: String { formatted(.number.precision(.fractionLength(1))) + " s" }
}

nonisolated struct ContextPair: Codable {
  let question: String
  let answer: String
}

nonisolated struct Request: Codable {
  var id: String
  var kind: String
  var question: String?
  var recheck: Bool?
  var history: [ContextPair]?
  var attempt: Int?
}

nonisolated struct Event: Codable {
  var kind: String
  var id: String
  var layers: Int?
  var groups: Int?
  var probe: Int?
  var flagAt: Double?
  var releaseAt: Double?
  var contextTurns: Int?
  var inputTokens: Int?
  var score: Double?
  var logp: Double?
  var rms: [Float]?
  var seconds: Double?
  var action: Verdict?
  var reason: String?
  var text: String?
  var message: String?
  var peakBytes: Int?
  var inspectable: Bool?
  var attempt: Int?
}
