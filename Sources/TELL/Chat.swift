import SwiftUI

struct ChatPane: View {
  @Bindable var workspace: Workspace
  let compact: Bool
  let coversTitlebar: Bool
  @Environment(\.accessibilityReduceMotion) private var reduce
  @FocusState private var typing: Bool
  @State private var scrolledUp = false

  var body: some View {
    GeometryReader { geo in
      let margin: CGFloat = geo.size.width < 490 ? 15 : max(22, min(54, geo.size.width * 0.062))
      VStack(spacing: 0) {
        titlebar
        if workspace.chat.turns.isEmpty {
          empty
            .padding(.horizontal, margin)
        } else {
          transcript(margin: margin)
        }
        if let error = workspace.issue {
          HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(Color.warning)
            Text(error).font(.system(size: 13)).lineLimit(4)
            Spacer()
            ToolButton("xmark", "Dismiss", size: 12) { workspace.issue = nil }
          }.foregroundStyle(Color.secondaryInk)
            .frame(maxWidth: 712).padding(.horizontal, margin).padding(.bottom, 6)
        }
        Composer(workspace: workspace, compact: geo.size.width < 465, typing: $typing)
          .frame(maxWidth: 744).padding(.horizontal, margin)
          .padding(.bottom, geo.size.height < 670 ? 12 : 20).padding(.top, 8)
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .background(Color.paper)
      .onChange(of: workspace.focusRequest) { typing = true }
      .onAppear { typing = true }
    }
  }

  private var titlebar: some View {
    HStack(spacing: 5) {
      if coversTitlebar {
        Spacer().frame(width: 74)
        ToolButton("sidebar.left", "Show model activity") {
          if compact { workspace.compactNetwork = true } else { workspace.showNetwork = true }
        }
      }
      ToolButton("clock.arrow.circlepath", "Chat history  ⌘K") { workspace.showChats.toggle() }
        .popover(isPresented: $workspace.showChats, arrowEdge: .bottom) {
          HistoryView(workspace: workspace)
        }
      Text(workspace.chat.title)
        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink)
        .lineLimit(1).truncationMode(.tail)
        .onTapGesture(count: 2) { workspace.rename() }
        .help(workspace.chat.title)
      if !workspace.chat.turns.isEmpty {
        Menu {
          Button("Rename…", systemImage: "pencil") { workspace.rename() }
          Button(workspace.chat.pinned ? "Unpin" : "Pin", systemImage: "pin") {
            workspace.pin(workspace.currentID)
          }
          Button("Copy conversation", systemImage: "doc.on.doc") {
            workspace.copy(workspace.chat.markdown, key: "chat")
          }
          Button("Export Markdown…", systemImage: "square.and.arrow.up") { workspace.export() }
          Divider()
          Button("Delete chat…", systemImage: "trash", role: .destructive) {
            workspace.deleteID = workspace.currentID
          }
        } label: {
          Image(systemName: "ellipsis").font(.system(size: 14, weight: .medium)).frame(
            width: 24, height: 26)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          .help("Conversation actions").accessibilityLabel("Conversation actions")
          .disabled(workspace.locked)
      }
      Spacer(minLength: 3)
      ToolButton("square.and.pencil", "New chat  ⌘N") { workspace.newChat() }.disabled(
        workspace.locked)
      if !compact && !workspace.chat.turns.isEmpty {
        ToolButton("square.and.arrow.up", "Export conversation  ⇧⌘S") { workspace.export() }
          .disabled(workspace.locked)
      }
      if !compact && workspace.pass != nil {
        ToolButton("info.circle", "Response details  ⌘I") { workspace.panel = .details }
      }
      ToolButton("gearshape", "Settings  ⌘,") { workspace.panel = .settings }
    }
    .foregroundStyle(Color.secondaryInk)
    .padding(.horizontal, compact ? 10 : 17)
    .frame(height: 52)
    .background(DragSurface())
  }

  private var empty: some View {
    VStack(alignment: .leading, spacing: 22) {
      Spacer(minLength: 12)
      VStack(alignment: .leading, spacing: 16) {
        Plane().frame(width: 53).rotationEffect(.degrees(-9))
          .shadow(color: .orange.opacity(0.12), radius: 5, y: 4)
        Text("What would you like to ask?")
          .font(.system(size: compact ? 23 : 27, weight: .medium))
          .tracking(-0.7).fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 3) {
        ForEach(Starter.allCases, id: \.self) { item in
          Button {
            workspace.draft = item.rawValue
            typing = true
          } label: {
            HStack(spacing: 11) {
              Image(systemName: item.icon).font(.system(size: 15)).frame(width: 18)
              Text(item.rawValue).font(.system(size: 14)).multilineTextAlignment(.leading)
              Spacer(minLength: 8)
              Image(systemName: "arrow.up.left").font(.system(size: 12))
            }
            .padding(.horizontal, 9).padding(.vertical, 10)
          }.hoverButton().foregroundStyle(Color.secondaryInk)
        }
      }
      .padding(.leading, -8)
      Spacer(minLength: 16)
    }
    .frame(maxWidth: 470, maxHeight: .infinity)
  }

  private func transcript(margin: CGFloat) -> some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 28) {
          ForEach(workspace.chat.turns) { turn in
            ExchangeView(workspace: workspace, turn: turn, compact: compact)
              .id(turn.id)
          }
          Color.clear.frame(height: 1).id("end")
        }
        .frame(maxWidth: 728).frame(maxWidth: .infinity)
        .padding(.horizontal, margin + (compact ? 2 : 9)).padding(.top, 24)
      }
      .defaultScrollAnchor(.bottom, for: .initialOffset)
      .defaultScrollAnchor(.top, for: .alignment)
      .scrollIndicators(.automatic)
      .scrollEdgeEffectStyle(.soft, for: .all)
      .onScrollGeometryChange(for: Bool.self) { geometry in
        geometry.contentSize.height - geometry.visibleRect.maxY > 82
      } action: { _, value in
        scrolledUp = value
      }
      .onChange(of: workspace.chat.turns.last?.id) { _, _ in
        reader.scrollTo("end", anchor: .bottom)
      }
      .onChange(of: workspace.chat.turns.last?.final?.answer) { _, _ in
        if !scrolledUp { reader.scrollTo("end", anchor: .bottom) }
      }
      .onChange(of: workspace.chat.turns.last?.phase) { _, _ in
        if !scrolledUp { reader.scrollTo("end", anchor: .bottom) }
      }
      .overlay(alignment: .bottom) {
        if scrolledUp {
          Button {
            withAnimation(reduce ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.2)) {
              reader.scrollTo("end", anchor: .bottom)
            }
          } label: {
            Image(systemName: "arrow.down").padding(5)
          }
          .buttonStyle(.glass).buttonBorderShape(.circle)
          .accessibilityLabel("Scroll to latest response").padding(.bottom, 4)
        }
      }
      .id(workspace.currentID)
    }
  }
}

enum Starter: String, CaseIterable {
  case desert = "What is the largest desert on Earth?"
  case light = "How long does light take to reach Earth from the Sun?"
  case mountain = "Mount Jungfrau is in which European country?"
  var icon: String {
    switch self {
    case .desert: "globe.europe.africa"
    case .light: "sun.max"
    case .mountain: "mountain.2"
    }
  }
}

struct ExchangeView: View {
  @Bindable var workspace: Workspace
  let turn: Turn
  let compact: Bool
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var expanded = false
  @State private var questionHover = false
  var selected: Bool { turn.id == workspace.selectedID }
  private var last: Pass? { turn.final }

  var body: some View {
    VStack(alignment: .leading, spacing: 19) {
      HStack(alignment: .center, spacing: 8) {
        Spacer(minLength: compact ? 20 : 35)
        if questionHover && !workspace.running {
          ToolButton("pencil", "Edit and resend", size: 13) {
            workspace.draft = turn.question
            workspace.focusRequest += 1
          }.foregroundStyle(Color.muted)
        }
        Text(turn.question).font(.system(size: 15.5)).lineSpacing(3)
          .textSelection(.enabled)
          .padding(.horizontal, 17).padding(.vertical, 11)
          .background(Color.bubble, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
          .contextMenu {
            Button("Edit and resend") {
              workspace.draft = turn.question
              workspace.focusRequest += 1
            }
            Button("Copy question") { workspace.copy(turn.question, key: "question") }
          }
      }.onHover { questionHover = $0 }
      VStack(alignment: .leading, spacing: 10) {
        if turn.phase.isRunning {
          HStack(spacing: 9) {
            ProgressView().controlSize(.small)
            Text(turn.status).font(.system(size: 14, weight: .medium))
            if let count = last?.samples.count, count > 0 {
              Text("· \(count) tokens").monospacedDigit()
            }
          }.foregroundStyle(Color.secondaryInk)
          if turn.model == .apple, let text = last?.answer {
            Text(text).font(.system(size: 16)).lineSpacing(4).textSelection(.enabled)
          }
        } else if turn.phase == .cancelled || turn.phase == .failed {
          Label(
            turn.error ?? "Response stopped",
            systemImage: turn.phase == .failed ? "exclamationmark.circle" : "stop.circle"
          )
          .font(.system(size: 14)).foregroundStyle(Color.secondaryInk)
        } else {
          if turn.model == .pilot && (turn.passes.count > 1 || turn.needsReview) { stages }
          if let text = turn.response {
            Text(verbatim: text).font(.system(size: 16))
              .lineSpacing(4).textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
            if turn.needsReview {
              Label(
                "The first draft was flagged. This answer may still be wrong.", systemImage: "flag"
              )
              .foregroundStyle(Color.warning).font(.system(size: 13, weight: .medium))
            }
          } else if let pass = last {
            Label {
              Text(
                pass.reason == "score"
                  ? (pass.verdict == .flag ? "Answer flagged" : "Answer withheld") : pass.label)
            } icon: {
              Image(systemName: "flag")
            }
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.warning)
            Text(turn.summary).font(.system(size: 15.5)).lineSpacing(4).textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        if !turn.phase.isRunning { tools }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var stages: some View {
    Button {
      withAnimation(reduce ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.18)) {
        expanded.toggle()
      }
      workspace.select(turn.id)
    } label: {
      HStack(spacing: 6) {
        Text(turn.passes.count > 1 ? "Rechecked once" : "Checked by TELL")
        Text("· \(turn.seconds.duration)").monospacedDigit()
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium))
          .rotationEffect(.degrees(expanded ? 90 : 0))
      }.padding(.vertical, 3)
    }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
      .disabled(workspace.running)
    if expanded {
      VStack(alignment: .leading, spacing: 2) {
        ForEach(Array(turn.passes.enumerated()), id: \.offset) { i, pass in
          Button {
            workspace.select(turn.id, pass: i, present: true)
          } label: {
            HStack(spacing: 8) {
              Image(systemName: pass.verdict?.symbol ?? "circle.dotted")
                .foregroundStyle(
                  pass.verdict?.needsReview == true ? Color.warning : Color.secondaryInk)
              Text(i == 0 ? "First draft" : "Recheck")
              Spacer()
              Text(pass.label).foregroundStyle(Color.secondaryInk)
              Text(pass.score?.formattedScore ?? "–").monospacedDigit()
              Image(systemName: "chevron.right").font(.system(size: 10))
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
          }
          .hoverButton(selected && i == workspace.selectedPass)
        }
      }.font(.system(size: 13)).frame(maxWidth: 400)
        .transition(.opacity)
    }
  }

  private var tools: some View {
    HStack(spacing: 5) {
      if let response = turn.response {
        ToolButton(
          workspace.copied == turn.id.uuidString ? "checkmark" : "doc.on.doc", "Copy reply",
          size: 13
        ) {
          workspace.copy(response, key: turn.id.uuidString)
        }
      }
      if turn.model == .pilot && !turn.passes.isEmpty {
        Button {
          let pass = selected ? workspace.selectedPass : max(0, turn.passes.count - 1)
          workspace.select(turn.id, pass: pass, present: true)
          if selected && !compact { workspace.panel = .details }
        } label: {
          HStack(spacing: 5) {
            Image(systemName: turn.needsReview ? "waveform.path.ecg" : "checkmark.circle")
            Text(turn.needsReview ? "View trace" : "Released")
          }.padding(.vertical, 6).padding(.horizontal, 5)
        }.hoverButton().help("Show the measurements for this response")
        if turn.id == workspace.inspectableID {
          let options = turn.passes.indices.filter { turn.passes[$0].canInspect }
          if options.count == 1, let i = options.first {
            Button("Inspect draft") { openDraft(i) }.hoverButton()
              .padding(.horizontal, 4)
          } else if !options.isEmpty {
            Menu("Inspect draft") {
              ForEach(options, id: \.self) { i in
                Button(i == 0 ? "First draft" : "Recheck") { openDraft(i) }
              }
            }.menuStyle(.borderlessButton).fixedSize()
          }
        }
      }
      if turn.model == .apple && turn.phase == .finished {
        Text("Apple · Not scored").font(.system(size: 12))
      }
      ToolButton("arrow.clockwise", "Ask again with the selected model", size: 13) {
        workspace.send(turn.question)
      }
    }
    .disabled(workspace.locked)
    .foregroundStyle(Color.secondaryInk)
    .font(.system(size: 12.5))
  }

  private func openDraft(_ index: Int) {
    workspace.select(turn.id, pass: index)
    workspace.inspect(index)
  }
}
