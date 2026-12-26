import AppKit
import SwiftUI

struct Composer: View {
  @Bindable var workspace: Workspace
  let compact: Bool
  let typing: FocusState<Bool>.Binding
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("sounds") private var sounds = true
  @State private var hoverSend = false
  @State private var choices = false
  @State private var permissions = false

  private var active: Bool { workspace.canSend || workspace.running }
  private var count: Int { workspace.trimmed.count }

  var body: some View {
    VStack(spacing: 9) {
      VStack(alignment: .leading, spacing: 18) {
        TextField(
          "", text: $workspace.draft,
          prompt: Text(workspace.chat.turns.isEmpty ? "Ask a question" : "Ask a follow-up")
            .foregroundColor(.muted), axis: .vertical
        )
        .font(.system(size: 16))
        .foregroundStyle(Color.ink)
        .lineLimit(1...6)
        .textFieldStyle(.plain)
        .accessibilityLabel("Message")
        .focused(typing)
        .onKeyPress(.return, phases: .down) { key in
          if key.modifiers.contains(.shift) || key.modifiers.contains(.option) { return .ignored }
          if workspace.canSend { workspace.send() }
          return .handled
        }
        .onSubmit { if workspace.canSend { workspace.send() } }
        .padding(.horizontal, 7).padding(.top, 8)
        HStack(spacing: compact ? 3 : 7) {
          ToolButton("plus", "Question ideas and chat options", size: 16) { choices.toggle() }
            .popover(isPresented: $choices, arrowEdge: .top) { quickOptions }
          if workspace.engine == .pilot { recheckMenu }
          Spacer(minLength: 2)
          engineMenu
          sendButton
        }.font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
      }
      .padding(12)
      .background(Color.composer, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 23, style: .continuous)
          .strokeBorder(Color.ink.opacity(typing.wrappedValue ? 0.20 : 0.12), lineWidth: 0.95)
          .allowsHitTesting(false)
      }
      .shadow(color: .black.opacity(0.045), radius: 6, y: 2)
      HStack(spacing: 6) {
        Image(systemName: "laptopcomputer").font(.system(size: 12))
        Text("On this Mac")
        if !workspace.useContext && !compact {
          Text("·")
          Text("Independent questions")
        }
        Spacer(minLength: 0)
        if count > 5400 {
          Text("\(count) / 6,000").monospacedDigit().foregroundStyle(
            count > 6000 ? Color.warning : .secondaryInk)
        } else {
          Button {
            permissions.toggle()
          } label: {
            Label("Private", systemImage: "lock")
              .font(.system(size: 12))
          }.buttonStyle(.plain).help("What stays on this Mac")
            .popover(isPresented: $permissions, arrowEdge: .top) {
              Text(
                "Chats and readings are saved on this Mac. Inspected drafts stay in memory and are excluded from history, context and exports."
              )
              .lineSpacing(3).padding(16).frame(width: 284)
            }
        }
        Button {
          sounds.toggle()
        } label: {
          Image(systemName: sounds ? "speaker.wave.2" : "speaker.slash")
            .font(.system(size: 12)).frame(width: 22, height: 21)
        }.hoverButton().help(sounds ? "Mute app sounds" : "Enable app sounds")
          .accessibilityLabel(sounds ? "Mute app sounds" : "Enable app sounds")
      }.font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
        .padding(.horizontal, 9)
    }
  }

  private var sendButton: some View {
    Button {
      if workspace.running { workspace.cancel() } else { workspace.send() }
    } label: {
      ZStack {
        Circle().fill(workspace.running ? Color.ink : Color.ink.opacity(active ? 0.055 : 0.04))
        if workspace.running {
          Image(systemName: "stop.fill").font(.system(size: 12)).foregroundStyle(Color.paper)
        } else {
          Plane().frame(width: 25)
            .rotationEffect(.degrees(hoverSend && !reduce && active ? -15 : -7))
            .offset(
              x: hoverSend && !reduce && active ? 1 : 0, y: hoverSend && !reduce && active ? -1 : 0
            )
            .animation(reduce ? nil : .spring(duration: 0.26, bounce: 0.12), value: hoverSend)
        }
      }
      .frame(width: 35, height: 35).contentShape(Circle())
    }.buttonStyle(.plain)
      .opacity(active ? 1 : 0.61)
      .disabled(!active)
      .accessibilityLabel(workspace.running ? "Stop generating" : "Send message")
      .help(workspace.running ? "Stop  Esc" : "Send  ↩  ·  New line  ⇧↩")
      .onHover { hoverSend = $0 }
  }

  private var quickOptions: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Try a question").font(.system(size: 13, weight: .semibold)).foregroundStyle(
        Color.secondaryInk
      )
      .padding(.horizontal, 8).padding(.vertical, 5)
      ForEach(Starter.allCases, id: \.self) { idea in
        Button {
          workspace.draft = idea.rawValue
          choices = false
          workspace.focusRequest += 1
        } label: {
          HStack {
            Image(systemName: idea.icon).frame(width: 18)
            Text(idea.rawValue).font(.system(size: 13)).lineLimit(3)
            Spacer(minLength: 0)
          }
          .padding(8)
        }.hoverButton()
      }
      Rule()
      Toggle("Use previous replies", isOn: $workspace.useContext)
        .toggleStyle(.switch).controlSize(.small).padding(8)
    }
    .padding(8).frame(width: 312)
  }

  private var engineMenu: some View {
    Menu {
      ForEach(Engine.allCases) { engine in
        Button {
          workspace.choose(engine)
        } label: {
          Label(
            engine.name + (engine == .pilot ? " · TELL pilot" : " · No probe"),
            systemImage: workspace.engine == engine
              ? "checkmark" : (engine == .pilot ? "cpu" : "apple.logo"))
        }
        .disabled(engine == .pilot ? !workspace.hasPilot : !workspace.hasApple)
      }
      Divider()
      Button("Model settings…") { workspace.panel = .settings }
    } label: {
      HStack(spacing: 5) {
        Text(workspace.engine.name).lineLimit(1).minimumScaleFactor(0.85)
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
      }.padding(.horizontal, 5).padding(.vertical, 6)
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .help("Choose model").accessibilityLabel("Model, \(workspace.engine.name)").disabled(
        workspace.locked)
  }

  private var recheckMenu: some View {
    Menu {
      Button {
        workspace.recheck = true
      } label: {
        Label(
          "Recheck once if risky",
          systemImage: workspace.recheck ? "checkmark" : "arrow.triangle.2.circlepath")
      }
      Button {
        workspace.recheck = false
      } label: {
        Label("Check only", systemImage: workspace.recheck ? "shield" : "checkmark")
      }
      Divider()
      Button("How checking works…") { workspace.panel = .settings }
    } label: {
      HStack(spacing: 5) {
        Image(systemName: workspace.recheck ? "checkmark.shield" : "shield").font(.system(size: 14))
        if !compact { Text(workspace.recheck ? "Recheck" : "Check only") }
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
      }.padding(.horizontal, 4).padding(.vertical, 6)
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .help(
        workspace.recheck
          ? "Warn the model and retry one scored, risky draft" : "Check the first draft only"
      )
      .accessibilityLabel(workspace.recheck ? "Recheck enabled" : "Check only").disabled(
        workspace.locked)
  }
}
