import Foundation
import Testing

@testable import TELL

private func start(_ turn: inout Turn, score: Double = 0.43) throws {
  let id = turn.id.uuidString
  try turn.receive(
    Event(
      kind: "start", id: id, layers: 28, groups: 16, probe: 13, flagAt: 0.30, releaseAt: 0.80,
      contextTurns: 0, inputTokens: 21))
  try turn.receive(
    Event(
      kind: "sample", id: id, score: score, logp: -0.12,
      rms: Array(repeating: 0.25, count: Pass.width), seconds: 0.12))
  try turn.receive(Event(kind: "classifying", id: id))
}

@Test func recheckPreservesFirstWarning() throws {
  var turn = Turn(question: "Question", model: .pilot, recheck: true)
  let id = turn.id.uuidString
  try start(&turn)
  try turn.receive(
    Event(
      kind: "result", id: id, score: 0.43, seconds: 0.23, action: .flag, reason: "score",
      inspectable: true))
  #expect(turn.phase == .retrying)
  #expect(turn.response == nil)
  try start(&turn, score: 0.92)
  try turn.receive(
    Event(
      kind: "result", id: id, score: 0.92, seconds: 0.33, action: .release, reason: "score",
      text: "Reply"))
  #expect(turn.response == nil)
  try turn.receive(Event(kind: "done", id: id))
  #expect(turn.needsReview)
  #expect(turn.response == "Reply")
  let chat = Conversation(turns: [turn])
  #expect(chat.safeHistory.isEmpty)
  #expect(chat.markdown.contains("may be wrong"))
}

@Test func malformedResultsFailClosed() throws {
  var turn = Turn(question: "Short", model: .pilot, recheck: false)
  let id = turn.id.uuidString
  try start(&turn)
  #expect(throws: TraceError.self) {
    try turn.receive(
      Event(
        kind: "result", id: id, score: 0.43, seconds: 0.6, action: .flag, reason: "score",
        text: "Private"))
  }
  #expect(throws: TraceError.self) {
    try turn.receive(
      Event(
        kind: "result", id: id, score: 0.43, seconds: 0.6, action: .release, reason: "score",
        text: "Private"))
  }
  #expect(throws: TraceError.self) { try turn.receive(Event(kind: "done", id: id)) }
  #expect(turn.response == nil)
  #expect(!Conversation(turns: [turn]).markdown.contains("Private"))
}

@Test func badStreamIsRejected() throws {
  var turn = Turn(question: "Short", model: .pilot, recheck: false)
  #expect(throws: TraceError.self) { try turn.receive(Event(kind: "loading", id: "other")) }
  #expect(throws: TraceError.self) {
    try turn.receive(Event(kind: "appleText", id: turn.id.uuidString, text: "Not a pilot response"))
  }
  #expect(throws: TraceError.self) {
    try turn.receive(Event(kind: "sample", id: turn.id.uuidString, rms: [.nan]))
  }
}

@Test func systemTextNeverGetsAScore() throws {
  var turn = Turn(question: "Short", model: .apple, recheck: false)
  let id = turn.id.uuidString
  for text in ["A", "A sentence."] {
    try turn.receive(Event(kind: "appleText", id: id, text: text))
  }
  try turn.receive(Event(kind: "done", id: id))
  #expect(turn.response == "A sentence.")
  #expect(turn.final?.verdict == .unscored)
  #expect(turn.final?.score == nil)
  #expect(Conversation(turns: [turn]).safeHistory.count == 1)
}

@Test func historyRoundTrip() throws {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let archive = Archive(base: dir)
  #expect(try archive.load().chats.isEmpty)
  var turn = Turn(question: "An example", model: .pilot, recheck: false)
  let id = turn.id.uuidString
  try start(&turn)
  try turn.receive(
    Event(
      kind: "result", id: id, score: 0.43, seconds: 0.5, action: .flag, reason: "score",
      inspectable: true))
  try turn.receive(Event(kind: "done", id: id))
  let chat = Conversation(turns: [turn])
  try archive.save(chat)
  let restored = try #require(archive.load().chats.first)
  #expect(restored.turns.first?.final?.samples == turn.final?.samples)
  #expect(restored.turns.first?.final?.canInspect == false)
  #expect(restored.matches("EXAMPLE"))
  try archive.delete(chat.id)
  #expect(try archive.load().chats.isEmpty)
}

@Test func layerSelectionAndMagnitude() {
  let reading = Reading(seconds: 0.1, score: 0.4, logp: -1, rms: Array(repeating: 2, count: 448))
  #expect(NetworkLayout.magnitude(reading, layer: 13, group: 2, count: 8) == 2)
  #expect(NetworkLayout.magnitude(reading, layer: 28) == nil)
  #expect(NetworkLayout.index(at: -40, width: 410, grid: true) == 0)
  #expect(NetworkLayout.index(at: 205, width: 410, grid: false) == 13)
  #expect(NetworkLayout.index(at: 900, width: 410, grid: true) == 27)
}

@MainActor @Test func scrubbingInterruptsReplay() {
  let playback = Playback()
  let reading = Reading(seconds: 0.1, score: 0.45, logp: -0.2, rms: [])
  playback.toggle([reading, reading])
  #expect(playback.playing)
  playback.scrub(12, count: 2)
  #expect(!playback.playing)
  #expect(playback.index == 1)
  playback.reset()
  #expect(playback.index == nil)
}

@Test func localRunConsentIsDateBound() throws {
  let time = try #require(ISO8601DateFormatter().date(from: "2026-01-12T09:00:00Z"))
  #expect(!RunWindow.permitted(time, explicitDay: nil))
  #expect(RunWindow.permitted(time, explicitDay: "2026-01-12"))
  #expect(!RunWindow.permitted(time, explicitDay: "2026-01-11"))
  #expect(RunWindow.permitted(time.addingTimeInterval(-8 * 3600), explicitDay: nil))
}
