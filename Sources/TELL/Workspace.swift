import AppKit
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

enum Appearance: String, CaseIterable, Identifiable {
  case system, light, dark
  var id: Self { self }
  var scheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

enum WorkspacePanel: Identifiable, Equatable {
  case settings, rename, details, inspect
  var id: Self { self }
}

@Observable
final class Workspace {
  var chats = [Conversation()]
  var currentID: UUID
  var selectedID: UUID?
  var selectedPass = 0
  var draft = ""
  var issue: String?
  var showChats = false
  var showNetwork = true
  var compactNetwork = false
  var panel: WorkspacePanel?
  var deleteID: UUID?
  var renameValue = ""
  var focusRequest = 0
  var wantsDaytime = false
  var pendingQuestion: String?
  var authorizedDay: String?
  var hasPilot: Bool
  var hasApple: Bool
  var inspecting: Int?
  var revealed = [Int: String]()
  var engine: Engine { didSet { defaults.set(engine.rawValue, forKey: "engine") } }
  var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
  var recheck: Bool { didSet { defaults.set(recheck, forKey: "recheck") } }
  var useContext: Bool { didSet { defaults.set(useContext, forKey: "useContext") } }
  var activeID: UUID?
  var inspectableID: UUID?
  var copied: String?
  let player = Playback()

  @ObservationIgnored private let archive: Archive
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let client = ModelClient()
  @ObservationIgnored private var submission: Task<Void, Never>?
  @ObservationIgnored private var copyFeedback: Task<Void, Never>?
  @ObservationIgnored private var drafts = [UUID: String]()

  init(base: URL = LocalFiles.directory, defaults: UserDefaults = .standard, detect: Bool = true) {
    self.archive = Archive(base: base)
    self.defaults = defaults
    self.currentID = UUID()
    let connected = detect && LocalFiles.hasPilot
    hasPilot = connected
    hasApple = detect && SystemChat.available
    engine =
      connected ? (Engine(rawValue: defaults.string(forKey: "engine") ?? "") ?? .pilot) : .apple
    appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
    recheck = defaults.object(forKey: "recheck") as? Bool ?? true
    useContext = defaults.object(forKey: "useContext") as? Bool ?? true
    client.onEvent = { [weak self] in self?.receive($0) }
    client.onFailure = { [weak self] in self?.failed($0) }
    client.onClose = { [weak self] in self?.inspectableID = nil }
    do {
      let loaded = try archive.load()
      if !loaded.chats.isEmpty { chats = loaded.chats }
      if loaded.skipped > 0 {
        issue = "Couldn’t read \(loaded.skipped) saved chat(s). Their files were left intact."
      }
    } catch { issue = "Local history could not be opened. Check access to Application Support." }
    currentID = chats[0].id
    selectedID = chats[0].turns.last?.id
    selectedPass = max(0, (chats[0].turns.last?.passes.count ?? 1) - 1)
  }

  var currentIndex: Int { chats.firstIndex { $0.id == currentID } ?? 0 }
  var chat: Conversation { chats[currentIndex] }
  var selected: Turn? { chat.turns.first { $0.id == selectedID } ?? chat.turns.last }
  var pass: Pass? {
    guard let selected, selected.passes.indices.contains(selectedPass) else { return nil }
    return selected.passes[selectedPass]
  }
  var running: Bool { activeID != nil }
  var locked: Bool { running || inspecting != nil }
  var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
  var canSend: Bool { !locked && !trimmed.isEmpty && trimmed.count <= 6000 }
  var researchReady: Bool { hasPilot && engine == .pilot }
  var activeChat: Bool { selected?.phase.isRunning == true }
  var summary: String {
    if let selected, selected.phase.isRunning { return selected.status }
    return pass?.label ?? (selected?.status ?? "Ready")
  }

  func refreshAvailability() {
    hasPilot = LocalFiles.hasPilot
    hasApple = SystemChat.available
  }

  func choose(_ model: Engine) {
    guard !locked, model != engine else { return }
    disconnect()
    engine = model
    focusRequest += 1
  }

  private func save() {
    do { try archive.save(chat) } catch {
      issue = "Couldn’t save this chat locally. Check available disk space."
    }
  }

  func open(_ id: UUID) {
    guard !locked, chats.contains(where: { $0.id == id }) else { return }
    if id != currentID {
      drafts[currentID] = draft
      draft = drafts.removeValue(forKey: id) ?? ""
      revealed = [:]
      currentID = id
    }
    showChats = false
    selectedID = chat.turns.last?.id
    selectedPass = max(0, (chat.turns.last?.passes.count ?? 1) - 1)
    player.reset()
    focusRequest += 1
  }

  func newChat() {
    guard !locked else { return }
    if let existing = chats.first(where: { $0.turns.isEmpty }) {
      open(existing.id)
    } else {
      let fresh = Conversation()
      chats.append(fresh)
      open(fresh.id)
    }
    compactNetwork = false
  }

  func rename() {
    guard !chat.turns.isEmpty else { return }
    renameValue = chat.title
    panel = .rename
  }

  func commitName() {
    let text = renameValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return }
    chats[currentIndex].title = String(text.prefix(120))
    save()
    panel = nil
  }

  func pin(_ id: UUID) {
    guard let i = chats.firstIndex(where: { $0.id == id }) else { return }
    chats[i].pinned.toggle()
    do { try archive.save(chats[i]) } catch { issue = "Couldn’t update this chat." }
  }

  func delete(_ id: UUID) {
    guard !locked, let i = chats.firstIndex(where: { $0.id == id }) else { return }
    do { try archive.delete(id) } catch {
      issue = "Couldn’t delete this chat from disk."
      return
    }
    drafts[id] = nil
    chats.remove(at: i)
    if chats.isEmpty { chats = [Conversation()] }
    if currentID == id {
      disconnect()
      draft = ""
      open(chats[0].id)
      drafts[id] = nil
    }
    deleteID = nil
  }

  func export() {
    guard !chat.turns.isEmpty else { return }
    let savePanel = NSSavePanel()
    savePanel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
    savePanel.nameFieldStringValue =
      "TELL - "
      + String(chat.title.prefix(52))
      .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".md"
    let content = chat.markdown
    guard savePanel.runModal() == .OK, let url = savePanel.url else { return }
    do { try content.write(to: url, atomically: true, encoding: .utf8) } catch {
      issue = "Couldn’t write the exported conversation."
    }
  }

  func copy(_ text: String, key: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    copied = key
    copyFeedback?.cancel()
    copyFeedback = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
      self?.copied = nil
    }
  }

  func select(_ id: UUID, pass index: Int? = nil, present: Bool = false) {
    guard let turn = chat.turns.first(where: { $0.id == id }), !running || id == activeID else {
      return
    }
    player.reset()
    selectedID = id
    selectedPass = min(max(0, index ?? (turn.passes.count - 1)), max(0, turn.passes.count - 1))
    if present {
      showNetwork = true
      compactNetwork = true
    }
  }

  func send(_ provided: String? = nil) {
    let question = (provided ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !locked, !question.isEmpty, question.count <= 6000 else { return }
    refreshAvailability()
    if engine == .pilot && !hasPilot {
      issue = EngineFailure.missing.localizedDescription
      return
    }
    if engine == .apple && !hasApple {
      issue = EngineFailure.system.localizedDescription
      return
    }
    if hasPilot && !RunWindow.permitted(.now, explicitDay: authorizedDay) {
      if RunWindow.localParts(.now).minutes < 30 {
        issue = "Live chat resumes at 00:30 IST. Saved conversations can still be replayed."
      } else {
        pendingQuestion = question
        wantsDaytime = true
      }
      return
    }
    Cue.send.play()
    let history = useContext ? chat.safeHistory : []
    let turn = Turn(question: question, model: engine, recheck: researchReady && recheck)
    var edited = chats.remove(at: currentIndex)
    if edited.turns.isEmpty {
      edited.title = String(
        question.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(88))
    }
    edited.turns.append(turn)
    edited.updated = turn.date
    chats.insert(edited, at: 0)
    player.reset()
    if provided == nil || trimmed == question { draft = "" }
    issue = nil
    revealed = [:]
    selectedID = turn.id
    activeID = turn.id
    selectedPass = 0
    inspectableID = nil
    compactNetwork = false
    let request = Request(
      id: turn.id.uuidString, kind: "ask", question: question, recheck: turn.recheck,
      history: history)
    submit(request)
  }

  func approveToday() {
    guard let question = pendingQuestion else { return }
    pendingQuestion = nil
    authorizedDay = RunWindow.localParts(.now).key
    client.stop()
    send(question)
  }

  private func submit(_ request: Request) {
    submission = Task { [weak self] in
      guard let self else { return }
      do {
        try await client.send(request, engine: engine, explicitDay: authorizedDay)
      } catch is CancellationError {} catch {
        if !Task.isCancelled { failed(error.localizedDescription) }
      }
    }
  }

  func inspect(_ index: Int) {
    guard !locked, let turn = selected, turn.id == inspectableID,
      turn.passes.indices.contains(index), turn.passes[index].canInspect
    else { return }
    if revealed[index] != nil {
      panel = .inspect
      return
    }
    inspecting = index
    submit(Request(id: turn.id.uuidString, kind: "inspect", attempt: index))
  }

  private func receive(_ event: Event) {
    if event.kind == "draft" {
      guard let i = inspecting, let text = event.text, event.attempt == i,
        event.id == inspectableID?.uuidString
      else {
        failed(TraceError.invalid.localizedDescription)
        return
      }
      revealed[i] = text
      inspecting = nil
      panel = .inspect
      return
    }
    guard let id = activeID, let t = chat.turns.firstIndex(where: { $0.id == id }) else { return }
    let c = currentIndex
    do { try chats[c].turns[t].receive(event) } catch {
      failed(error.localizedDescription)
      return
    }
    if event.kind == "start" { selectedPass = chats[c].turns[t].passes.count - 1 }
    if event.kind == "result" && chats[c].turns[t].passes.count == 1
      && chats[c].turns[t].needsReview
    {
      Cue.review.play()
    }
    if event.kind == "done" {
      if chats[c].turns[t].passes.contains(where: \.canInspect) { inspectableID = id }
      activeID = nil
      save()
      focusRequest += 1
    }
  }

  func cancel() {
    guard locked else { return }
    failed(nil)
  }

  private func failed(_ message: String?) {
    submission?.cancel()
    client.stop()
    if let id = activeID, let t = chat.turns.firstIndex(where: { $0.id == id }) {
      let c = currentIndex
      chats[c].turns[t].phase = message == nil ? .cancelled : .failed
      chats[c].turns[t].error = message
      chats[c].turns[t].passes = []
      selectedPass = 0
      save()
    } else {
      issue = message
    }
    inspecting = nil
    activeID = nil
  }

  func disconnect() {
    if locked { cancel() }
    client.stop()
    revealed = [:]
    player.reset()
  }
}

@Observable
final class Playback {
  var index: Int?
  var playing = false
  var layer = 13
  var showsGrid = false
  var speed = 1.0
  @ObservationIgnored private var task: Task<Void, Never>?

  func reset() {
    pause()
    index = nil
    layer = 13
  }
  func pause() {
    task?.cancel()
    task = nil
    playing = false
  }
  func scrub(_ n: Int, count: Int) {
    pause()
    index = count == 0 ? nil : min(count - 1, max(0, n))
  }
  func toggle(_ samples: [Reading]) {
    if playing {
      pause()
      return
    }
    guard !samples.isEmpty else { return }
    let first = (index ?? samples.count) >= samples.count - 1 ? 0 : index ?? 0
    index = first
    playing = true
    task = Task { [weak self] in
      for i in (first + 1)..<samples.count {
        let delta = samples[i].seconds - samples[i - 1].seconds
        let delay = max(0.11, min(delta, 0.8)) / (self?.speed ?? 1)
        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
        self?.index = i
      }
      self?.playing = false
    }
  }
}
