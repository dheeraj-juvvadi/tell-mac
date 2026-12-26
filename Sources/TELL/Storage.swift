import Foundation

nonisolated struct Archive {
  private let directory: URL
  init(base: URL = LocalFiles.directory) {
    directory = base.appendingPathComponent("Conversations", isDirectory: true)
  }

  func path(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".trace") }

  func load() throws -> (chats: [Conversation], skipped: Int) {
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let files = try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil)
    var chats = [Conversation]()
    var skipped = 0
    for file in files where file.pathExtension == "trace" {
      do {
        var chat = try PropertyListDecoder().decode(Conversation.self, from: Data(contentsOf: file))
        guard !chat.turns.isEmpty, file.lastPathComponent == path(chat.id).lastPathComponent,
          Set(chat.turns.map(\.id)).count == chat.turns.count
        else { throw TraceError.invalid }
        for i in chat.turns.indices {
          if chat.turns[i].phase.isRunning {
            chat.turns[i].phase = .cancelled
            chat.turns[i].passes = []
          }
          for j in chat.turns[i].passes.indices {
            chat.turns[i].passes[j].canInspect = false
            let pass = chat.turns[i].passes[j]
            guard (0..<Pass.layers).contains(pass.probe),
              pass.samples.count <= 64,
              pass.verdict?.needsReview != true || pass.answer == nil
            else { throw TraceError.invalid }
          }
        }
        chats.append(chat)
      } catch { skipped += 1 }
    }
    return (chats.sorted { $0.updated > $1.updated }, skipped)
  }

  func save(_ chat: Conversation) throws {
    guard !chat.turns.isEmpty else { return }
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let file = path(chat.id)
    try encoder.encode(chat).write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }

  func delete(_ id: UUID) throws {
    let file = path(id)
    if FileManager.default.fileExists(atPath: file.path) {
      try FileManager.default.removeItem(at: file)
    }
  }
}
