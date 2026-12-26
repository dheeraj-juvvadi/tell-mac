import SwiftUI

struct HistoryView: View {
  @Bindable var workspace: Workspace
  @State private var query = ""
  @State private var onlyFlagged = false
  @FocusState private var focus: Bool
  private var matches: [Conversation] {
    workspace.chats.filter {
      !$0.turns.isEmpty && $0.matches(query) && (!onlyFlagged || $0.needsReview)
    }
    .sorted { $0.pinned != $1.pinned ? $0.pinned : $0.updated > $1.updated }
  }

  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Search chats", text: $query).textFieldStyle(.plain).focused($focus)
          .onSubmit { if let first = matches.first { workspace.open(first.id) } }
        ToolButton(onlyFlagged ? "flag.fill" : "flag", "Filter chats that need review", size: 13) {
          onlyFlagged.toggle()
        }.foregroundStyle(onlyFlagged ? Color.warning : .secondaryInk)
        ToolButton("square.and.pencil", "New chat", size: 14) { workspace.newChat() }
          .disabled(workspace.locked)
      }
      .padding(.leading, 6)
      Rule()
      if matches.isEmpty {
        ContentUnavailableView(
          onlyFlagged ? "No flagged chats" : query.isEmpty ? "No saved chats" : "No matches",
          systemImage: "text.bubble"
        )
        .frame(height: 156)
      } else {
        ScrollView {
          LazyVStack(spacing: 3) {
            ForEach(matches) { chat in
              Button {
                workspace.open(chat.id)
              } label: {
                HStack(spacing: 10) {
                  Image(
                    systemName: chat.pinned ? "pin.fill" : chat.needsReview ? "flag" : "bubble.left"
                  )
                  .foregroundStyle(chat.needsReview ? Color.warning : .secondaryInk).frame(
                    width: 17)
                  Text(chat.title).font(.system(size: 13)).lineLimit(1)
                  Spacer(minLength: 6)
                  Text(chat.updated, format: .dateTime.month(.abbreviated).day())
                    .foregroundStyle(.secondary).font(.system(size: 11))
                }.padding(.horizontal, 8).padding(.vertical, 9)
              }
              .hoverButton(workspace.currentID == chat.id)
              .disabled(workspace.locked)
              .contextMenu {
                Button(chat.pinned ? "Unpin" : "Pin") { workspace.pin(chat.id) }
                Button("Delete…", role: .destructive) {
                  workspace.showChats = false
                  workspace.deleteID = chat.id
                }
              }
            }
          }
        }.frame(height: min(310, CGFloat(matches.count) * 39))
      }
      if workspace.locked {
        Text("Finish or stop this response to switch chats.").font(.caption).foregroundStyle(
          .secondary)
      }
    }
    .padding(12).frame(width: 334)
    .onAppear { focus = true }
  }
}

struct Panel: View {
  @Bindable var workspace: Workspace
  let content: WorkspacePanel
  @AppStorage("sounds") private var sounds = true
  @AppStorage("playsReplaySound") private var replaySound = false
  @AppStorage("showWelcome") private var welcome = true

  private var title: String {
    switch content {
    case .settings: "Settings"
    case .rename: "Rename chat"
    case .details: "Response details"
    case .inspect: "Unreleased draft"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Text(title).font(.system(size: 19, weight: .semibold))
        Spacer()
        if content != .rename {
          Button("Done") { workspace.panel = nil }.keyboardShortcut(.defaultAction)
        }
      }
      switch content {
      case .settings: settings
      case .details: details
      case .inspect: inspection
      case .rename:
        TextField("Name", text: $workspace.renameValue)
          .textFieldStyle(.roundedBorder).onSubmit { workspace.commitName() }
        HStack {
          Spacer()
          Button("Cancel") { workspace.panel = nil }.keyboardShortcut(.cancelAction)
          Button("Save") { workspace.commitName() }.keyboardShortcut(.defaultAction)
            .disabled(workspace.renameValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }.padding(23).frame(minWidth: 340, idealWidth: 460, maxWidth: 500)
      .foregroundStyle(Color.ink)
      .preferredColorScheme(workspace.appearance.scheme)
  }

  private var settings: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text("Appearance")
          Spacer()
          Picker("Appearance", selection: $workspace.appearance) {
            ForEach(Appearance.allCases) { a in Text(a.rawValue.capitalized).tag(a) }
          }
          .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 216)
        }
        Toggle("Interface sounds", isOn: $sounds)
        Toggle("Play the review sound in replay", isOn: $replaySound).disabled(!sounds)
        Toggle("Use previous replies", isOn: $workspace.useContext)
        Text(
          "Only completed replies without a warning are included. TELL was tested on independent short answers. Chat context and retries are exploratory."
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Rule()
        HStack {
          Text("Local models").font(.headline)
          Spacer()
          Button("Refresh") { workspace.refreshAvailability() }.controlSize(.small)
        }
        ForEach(Engine.allCases) { engine in
          let available = engine == .pilot ? workspace.hasPilot : workspace.hasApple
          Button {
            workspace.choose(engine)
          } label: {
            HStack(spacing: 11) {
              Image(systemName: engine == .pilot ? "cpu" : "apple.logo").frame(width: 20)
              VStack(alignment: .leading, spacing: 3) {
                Text(engine.name).fontWeight(.medium)
                Text(
                  engine == .pilot
                    ? (available ? "TELL adapter · 4-bit MLX" : "Local adapter not installed")
                    : (available
                      ? "Apple Intelligence · Unscored" : "Apple Intelligence unavailable")
                )
                .font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              if workspace.engine == engine { Image(systemName: "checkmark") }
            }.padding(8)
          }.hoverButton(workspace.engine == engine).disabled(!available || workspace.locked)
        }
        if workspace.hasPilot {
          Toggle("Recheck risky drafts once", isOn: $workspace.recheck).disabled(workspace.locked)
          Text(
            "Qwen gets a written warning and a fresh attempt. The first warning stays visible even if the second draft is released."
          )
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          if workspace.authorizedDay != nil {
            Button("End daytime session") {
              workspace.authorizedDay = nil
              workspace.disconnect()
            }
            .disabled(workspace.locked)
          }
        }
        Rule()
        Text("Stored on this Mac").font(.headline)
        Text(
          "History and trace summaries are local. A held draft is available to inspect until the next question or two minutes of inactivity. Inspected text is never added to the chat archive."
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
          Button("Show welcome again") {
            workspace.panel = nil
            welcome = true
          }
          Spacer()
          Button("Unload model") { workspace.disconnect() }.disabled(workspace.locked)
        }
      }.toggleStyle(.switch).controlSize(.small).padding(.vertical, 4).padding(.trailing, 5)
    }.frame(height: 435)
  }

  @ViewBuilder private var details: some View {
    if let turn = workspace.selected, let pass = workspace.pass {
      VStack(alignment: .leading, spacing: 12) {
        Text(turn.question).font(.system(size: 15, weight: .medium)).lineLimit(3)
        if turn.passes.count > 1 {
          Picker(
            "Draft",
            selection: Binding(
              get: { workspace.selectedPass }, set: { workspace.select(turn.id, pass: $0) })
          ) {
            Text("First draft").tag(0)
            Text("Recheck").tag(1)
          }.pickerStyle(.segmented).labelsHidden()
        }
        Rule()
        LabeledContent("Model", value: turn.model.name)
        LabeledContent("Decision", value: pass.label)
        if turn.model == .pilot {
          LabeledContent("Final score", value: pass.score?.formattedScore ?? "Unscored")
          LabeledContent(
            "Input / output", value: "\(pass.inputTokens) / \(pass.samples.count) tokens")
          LabeledContent("Context", value: "\(pass.contextTurns) earlier replies")
          LabeledContent("Probe", value: "Layer \(pass.probe) of 0–27")
          if pass.peakBytes > 0 {
            LabeledContent(
              "Worker peak memory",
              value: ByteCountFormatter.string(
                fromByteCount: Int64(pass.peakBytes), countStyle: .memory))
          }
          LabeledContent("Generation", value: pass.seconds.duration)
          Rule()
          Text(
            "Each dot summarises the strength of a group of neural activations. The connecting lines show layer order, not learned weights. The grid shows 16 measurements per layer. The score uses the full layer 13 signal and token statistics."
          )
          .fixedSize(horizontal: false, vertical: true)
          Text(
            "Partial scores are for inspection only. The pilot thresholds are experimental and don’t establish factual accuracy."
          )
          .fixedSize(horizontal: false, vertical: true)
        } else {
          Text(
            "The system model does not expose its internal layers. Its answer was not scored by TELL."
          )
        }
      }.font(.system(size: 13)).lineSpacing(2).textSelection(.enabled)
    }
  }

  @ViewBuilder private var inspection: some View {
    if let text = workspace.revealed[workspace.selectedPass] {
      Label("This may be wrong. It was held for review.", systemImage: "flag.fill")
        .foregroundStyle(Color.warning).font(.system(size: 14, weight: .medium))
      ScrollView {
        Text(text).font(.system(size: 16)).lineSpacing(4).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
      }.frame(maxHeight: 245)
      Text("Visible only in this view. Excluded from chat history and export.")
        .font(.callout).foregroundStyle(.secondary)
    } else {
      Text("This draft has expired.")
    }
  }
}
