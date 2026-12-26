import AppKit
import SwiftUI

@main
enum Entry {
  static func main() {
    signal(SIGPIPE, SIG_IGN)
    if CommandLine.arguments.contains("--on-device-worker") {
      Task {
        await SystemChat.run()
        exit(0)
      }
      RunLoop.main.run()
      return
    }
    TellApp.main()
  }
}

final class Lifecycle: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
  }
}

struct TellApp: App {
  @NSApplicationDelegateAdaptor(Lifecycle.self) private var delegate
  @State private var workspace = Workspace()
  @AppStorage("showWelcome") private var welcome = true

  var body: some Scene {
    Window("TELL", id: "conversation") {
      MainView(workspace: workspace, welcome: $welcome)
        .frame(minWidth: 375, minHeight: 560)
        .ignoresSafeArea()
        .preferredColorScheme(welcome ? .light : workspace.appearance.scheme)
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in
          workspace.disconnect()
        }
    }
    .windowStyle(.hiddenTitleBar)
    .windowResizability(.contentMinSize)
    .defaultSize(width: 1220, height: 782)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("New Chat") {
          workspace.newChat()
          welcome = false
        }
        .keyboardShortcut("n").disabled(workspace.locked)
        Button("Chat History") { workspace.showChats.toggle() }
          .keyboardShortcut("k").disabled(welcome)
        Button("Export Markdown…") { workspace.export() }
          .keyboardShortcut("s", modifiers: [.command, .shift])
          .disabled(workspace.chat.turns.isEmpty || workspace.locked || welcome)
      }
      CommandGroup(replacing: .appSettings) {
        Button("Settings…") { workspace.panel = .settings }
          .keyboardShortcut(",").disabled(welcome)
      }
      CommandMenu("Chat") {
        Button("Focus Message") {
          workspace.focusRequest += 1
          workspace.compactNetwork = false
        }
        .keyboardShortcut("l").disabled(welcome)
        Button("Send Message") { workspace.send() }.keyboardShortcut(.return, modifiers: .command)
          .disabled(!workspace.canSend || welcome)
        Button("Stop Response") { workspace.cancel() }.keyboardShortcut(.escape, modifiers: [])
          .disabled(!workspace.locked)
        Divider()
        Button("Response Details") { workspace.panel = .details }
          .keyboardShortcut("i").disabled(workspace.pass == nil || welcome)
        Button("Toggle Model Activity") {
          workspace.showNetwork.toggle()
          workspace.compactNetwork.toggle()
        }.keyboardShortcut("b", modifiers: [.command, .option]).disabled(welcome)
        Button("Replay Trace") {
          if let pass = workspace.pass { workspace.player.toggle(pass.samples) }
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .disabled(workspace.running || (workspace.pass?.samples.count ?? 0) < 2 || welcome)
        Button("Unload Model") { workspace.disconnect() }.disabled(workspace.locked)
      }
      CommandGroup(replacing: .help) {
        Button("Show Welcome") { welcome = true }.disabled(workspace.locked)
      }
    }
  }
}

struct MainView: View {
  @Bindable var workspace: Workspace
  @Binding var welcome: Bool
  @State private var split: CGFloat = 0.41
  @State private var startSplit: CGFloat?
  @State private var resizing = false

  var body: some View {
    GeometryReader { g in
      let compact = g.size.width < 830
      let showLeft = compact ? workspace.compactNetwork : workspace.showNetwork
      let paneWidth =
        compact ? g.size.width : min(max(g.size.width * split, 344), g.size.width - 449)
      ZStack {
        HStack(spacing: 0) {
          if showLeft {
            ActivityPane(workspace: workspace, compact: compact)
              .frame(width: paneWidth)
          }
          if !compact || !showLeft {
            ChatPane(workspace: workspace, compact: compact, coversTitlebar: !showLeft)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        }
        if showLeft && !compact {
          Rectangle().fill(resizing ? Color.ink.opacity(0.22) : .hairline)
            .frame(width: resizing ? 2 : 0.7)
            .frame(width: 8).contentShape(Rectangle())
            .onHover { hovering in
              resizing = hovering
              if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
              DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { value in
                if startSplit == nil { startSplit = paneWidth }
                split = min(
                  0.6,
                  max(0.29, ((startSplit ?? paneWidth) + value.translation.width) / g.size.width))
              }.onEnded { _ in startSplit = nil }
            )
            .onTapGesture(count: 2) { split = 0.41 }
            .position(x: paneWidth, y: g.size.height * 0.5)
            .accessibilityLabel("Resize activity pane")
        }
      }
      .frame(width: g.size.width, height: g.size.height)
      .allowsHitTesting(!welcome)
      .accessibilityHidden(welcome)
      .overlay {
        if welcome {
          Welcome {
            welcome = false
            workspace.focusRequest += 1
          }
        }
      }
      .onChange(of: workspace.currentID) { workspace.compactNetwork = false }
      .onChange(of: workspace.player.playing) { before, after in
        if before && !after && workspace.player.index == (workspace.pass?.samples.count ?? 0) - 1
          && workspace.pass?.verdict?.needsReview == true
          && UserDefaults.standard.bool(forKey: "playsReplaySound")
        {
          Cue.review.play()
        }
      }
    }
    .foregroundStyle(Color.ink)
    .sheet(item: $workspace.panel) { panel in Panel(workspace: workspace, content: panel) }
    .alert(
      "Delete this chat?",
      isPresented: Binding(
        get: { workspace.deleteID != nil }, set: { if !$0 { workspace.deleteID = nil } }),
      presenting: workspace.deleteID
    ) { id in
      Button("Delete", role: .destructive) { workspace.delete(id) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("The conversation and its local recordings will be removed from this Mac.")
    }
    .alert("Run the model during the day?", isPresented: $workspace.wantsDaytime) {
      Button("Allow until midnight IST") { workspace.approveToday() }
      Button("Cancel", role: .cancel) { workspace.pendingQuestion = nil }
    } message: {
      Text(
        "This project normally runs models from 00:30 to 09:00 IST. Allow interactive chat today in this app session?"
      )
    }
  }
}
