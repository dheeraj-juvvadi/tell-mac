import AppKit
import SwiftUI

extension Color {
  static func surface(_ light: Int, _ dark: Int) -> Color {
    func rgb(_ n: Int) -> NSColor {
      NSColor(
        srgbRed: Double((n >> 16) & 255) / 255,
        green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255, alpha: 1)
    }
    let day = rgb(light)
    let night = rgb(dark)
    return Color(
      nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
      })
  }
  static let paper = surface(0xFFFFFF, 0x1C1C1D)
  static let instrument = surface(0xF1F2F4, 0x252526)
  static let composer = surface(0xFFFFFF, 0x242425)
  static let ink = surface(0x202022, 0xF1F1F2)
  static let secondaryInk = surface(0x626368, 0xADADB1)
  static let muted = surface(0x73747A, 0xA2A2A7)
  static let bubble = surface(0xF3F3F4, 0x313133)
  static let warning = surface(0xA04D13, 0xF9AC65)
  static let linkInk = surface(0x24619B, 0x93BDEB)
  static let hairline = Color.ink.opacity(0.11)
  static let selection = Color.ink.opacity(0.065)
}

extension View {
  func hoverButton(_ selected: Bool = false) -> some View {
    buttonStyle(QuietButton(selected: selected))
  }

}

struct QuietButton: ButtonStyle {
  var selected = false
  func makeBody(configuration: Configuration) -> some View {
    InteractiveLabel(configuration: configuration, selected: selected)
  }

  struct InteractiveLabel: View {
    let configuration: ButtonStyle.Configuration
    let selected: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hovering = false
    var body: some View {
      configuration.label
        .contentShape(Rectangle())
        .background {
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(
              Color.ink.opacity(
                !enabled ? 0 : configuration.isPressed ? 0.14 : (selected || hovering ? 0.07 : 0)))
        }
        .opacity(enabled ? 1 : 0.42)
        .scaleEffect(!reduce && configuration.isPressed ? 0.97 : 1)
        .animation(
          reduce ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.12),
          value: configuration.isPressed
        )
        .onHover { hovering = $0 }
    }
  }
}

struct ToolButton: View {
  let symbol: String
  let label: String
  var size: CGFloat = 15
  let action: () -> Void

  init(_ symbol: String, _ label: String, size: CGFloat = 15, action: @escaping () -> Void) {
    self.symbol = symbol
    self.label = label
    self.size = size
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: size)).frame(width: 30, height: 30)
        .contentShape(Rectangle())
    }
    .hoverButton()
    .accessibilityLabel(label).help(label)
  }
}

struct Rule: View {
  @Environment(\.displayScale) var scale
  var body: some View { Rectangle().fill(Color.hairline).frame(height: 1 / scale) }
}

struct DragSurface: NSViewRepresentable {
  class Backdrop: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
      if event.clickCount == 2 {
        window?.performZoom(nil)
      } else {
        window?.performDrag(with: event)
      }
    }
  }
  func makeNSView(context: Context) -> Backdrop { Backdrop() }
  func updateNSView(_ nsView: Backdrop, context: Context) {}
}

struct StatusLabel: View {
  let verdict: Verdict?
  var override: String?
  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: verdict?.symbol ?? "circle.dotted").font(.system(size: 13))
      Text(override ?? verdict?.label ?? "Ready")
    }
    .font(.system(size: 13, weight: .medium))
    .foregroundStyle(verdict?.needsReview == true ? Color.warning : Color.secondaryInk)
  }
}
