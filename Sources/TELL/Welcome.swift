import AppKit
import SwiftUI

enum Artwork {
  static func asset(_ name: String) -> URL? {
    if let url = Bundle.main.resourceURL?.appendingPathComponent(name),
      FileManager.default.fileExists(atPath: url.path)
    {
      return url
    }
    #if DEBUG
      let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
      return root.appendingPathComponent("Assets").appendingPathComponent(name)
    #else
      return nil
    #endif
  }
  static let sky = asset("Sky.jpg").flatMap(NSImage.init(contentsOf:))
}

enum Cue: String, CaseIterable {
  case lift = "Lift"
  case send = "Send"
  case review = "Review"
  private static var sounds: [String: NSSound] = [:]
  func play() {
    guard UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true,
      let url = Artwork.asset(rawValue + ".wav")
    else { return }
    let sound = Self.sounds[rawValue] ?? NSSound(contentsOf: url, byReference: false)
    guard let sound else { return }
    Self.sounds[rawValue] = sound
    if sound.isPlaying { sound.stop() }
    sound.volume = self == .lift ? 0.68 : 0.50
    sound.play()
  }
}

struct Plane: View {
  var body: some View {
    Canvas { c, size in
      let s = size.width / 160
      c.scaleBy(x: s, y: s)
      c.translateBy(x: 0, y: (size.height / s - 120) * 0.5)
      let tip = CGPoint(x: 155, y: 9)
      let far = CGPoint(x: 5, y: 31)
      let seam = CGPoint(x: 62, y: 61)
      let keel = CGPoint(x: 59, y: 96)
      let wing = CGPoint(x: 98, y: 112)
      let ridge = CGPoint(x: 74, y: 65)
      func fold(_ points: [CGPoint], _ a: Color, _ b: Color, _ start: CGPoint, _ end: CGPoint) {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        c.fill(
          path, with: .linearGradient(Gradient(colors: [a, b]), startPoint: start, endPoint: end))
      }
      func orange(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
      }
      fold([far, tip, seam], orange(255, 177, 79), orange(251, 83, 18), far, CGPoint(x: 73, y: 64))
      fold([seam, tip, keel], orange(188, 51, 5), orange(221, 61, 8), seam, keel)
      fold(
        [keel, tip, ridge], orange(145, 37, 4), orange(249, 94, 9), keel, CGPoint(x: 125, y: 25))
      fold([tip, ridge, wing], orange(255, 139, 36), orange(238, 65, 8), tip, wing)
      var crease = Path()
      crease.addLines([far, tip, ridge, wing])
      c.stroke(crease, with: .color(.white.opacity(0.56)), lineWidth: 0.95)
      var shade = Path()
      shade.addLines([wing, tip, seam, keel])
      c.stroke(shade, with: .color(orange(156, 50, 9).opacity(0.38)), lineWidth: 0.65)
    }
    .aspectRatio(4 / 3, contentMode: .fit)
  }
}

struct Sky: View {
  var body: some View {
    GeometryReader { size in
      if let sky = Artwork.sky {
        Image(nsImage: sky).resizable().interpolation(.high).scaledToFill()
          .frame(width: size.size.width, height: size.size.height).clipped()
      } else {
        LinearGradient(colors: [.blue, .white], startPoint: .top, endPoint: .bottom)
      }
    }.accessibilityHidden(true)
  }
}

struct Welcome: View {
  let finish: () -> Void
  @Environment(\.accessibilityReduceMotion) var reduce
  @State private var dragging = CGSize.zero
  @State private var launchOffset = CGSize.zero
  @State private var launched: Date?
  @State private var born = Date.now
  @State private var hovered = false
  @State private var ending = false
  @State private var departure: Task<Void, Never>?

  func fly(skip: Bool = false) {
    guard !ending else { return }
    ending = true
    if !skip { Cue.lift.play() }
    if reduce || skip {
      finish()
      return
    }
    launchOffset = dragging
    launched = .now
    departure = Task {
      do { try await Task.sleep(for: .milliseconds(870)) } catch { return }
      finish()
    }
  }

  var body: some View {
    GeometryReader { g in
      let size = g.size
      let side = min(size.width, size.height)
      let span = min(174, max(104, side * 0.204))
      TimelineView(.animation(minimumInterval: 1 / 60, paused: reduce)) { time in
        let age = reduce ? 0 : time.date.timeIntervalSince(born)
        let t = min(1, max(0, time.date.timeIntervalSince(launched ?? time.date) / 0.86))
        let fade = max(0, 1 - max(0, t - 0.29) / 0.67)
        let dx = t > 0 ? launchOffset.width : dragging.width
        let dy = t > 0 ? launchOffset.height : dragging.height
        let start = CGPoint(x: size.width * 0.5 + dx, y: size.height * 0.61 + dy)
        let bob = (reduce || dragging != .zero) ? 0 : 5.0 * sin(age * 2.25) * (1 - t)
        let pos = flightPosition(start, size, t, bob)
        let rotation =
          reduce
          ? 0
          : (-6.0 + cos(age * 1.85) * 3.5 + max(-20, min(20, dy * 0.07)) + t * 32 - 33
            * sin(t * Double.pi))
        ZStack {
          Sky().scaleEffect(1.015 + t * 0.13)
            .offset(x: reduce ? 0 : cos(age * 0.34) * 3, y: reduce ? 0 : sin(age * 0.5) * 2)
            .allowsHitTesting(false)
          Text("Tell")
            .font(.system(size: side * 0.204, weight: .medium, design: .serif))
            .tracking(-side * 0.008)
            .foregroundStyle(.white)
            .shadow(
              color: Color(red: 0.06, green: 0.21, blue: 0.35).opacity(0.14), radius: 10, y: 5
            )
            .position(x: size.width / 2 - side * 0.006, y: size.height * 0.342)
            .scaleEffect(1 + t * 0.06)
            .opacity(max(0, 1 - t * 2.8))
            .accessibilityLabel("TELL")
          if t > 0 {
            Canvas { ctx, _ in
              var line = Path()
              for i in 0...44 {
                let u = max(0, t - 0.40 + 0.38 * Double(i) / 44)
                let p = flightPosition(start, size, u, 0)
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
              }
              ctx.stroke(
                line, with: .color(.white.opacity(0.68)),
                style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [1.2, 8]))
            }
            .allowsHitTesting(false)
          }
          Plane()
            .frame(width: span)
            .shadow(color: Color(red: 0.2, green: 0.19, blue: 0.2).opacity(0.18), radius: 8, y: 11)
            .scaleEffect((hovered || dragging != .zero ? 1.08 : 1.0) * (1 - 0.55 * t))
            .scaleEffect(x: 1, y: reduce ? 1 : 0.97 + 0.03 * cos(age * 1.8) - t * 0.16)
            .rotationEffect(.degrees(rotation))
            .contentShape(Rectangle())
            .onHover { on in
              withAnimation(reduce ? nil : .spring(duration: 0.3, bounce: 0.16)) { hovered = on }
            }
            .gesture(
              DragGesture(minimumDistance: 0).onChanged { drag in
                guard !ending, !reduce else { return }
                dragging = CGSize(
                  width: min(size.width * 0.45, max(-size.width * 0.45, drag.translation.width)),
                  height: min(size.height * 0.28, max(-size.height * 0.48, drag.translation.height))
                )
              }.onEnded { _ in fly() }
            )
            .offset(x: pos.x - size.width / 2, y: pos.y - size.height / 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Open TELL")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { fly() }
          VStack(spacing: 16) {
            HStack {
              Spacer()
              Button("Skip") { fly(skip: true) }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(.white.opacity(0.16), in: Capsule())
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.3)) }
                .padding(16)
            }
            Spacer()
            Button {
              fly()
            } label: {
              HStack(spacing: 8) {
                Text(reduce ? "Open TELL" : "Click or flick the plane")
                  .font(.system(size: 14, weight: .medium))
                Image(systemName: "return").font(.system(size: 12))
              }.padding(.horizontal, 12).padding(.vertical, 8)
            }
            .keyboardShortcut(.return, modifiers: [])
            .buttonStyle(.plain)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.white.opacity(0.84), in: Capsule())
            .foregroundStyle(Color(red: 0.11, green: 0.16, blue: 0.22))
            .overlay { Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1) }
            .shadow(color: .black.opacity(0.08), radius: 9, y: 3)
            .padding(.bottom, max(34, size.height * 0.08))
          }.opacity(max(0, 1 - t * 6))
        }.frame(width: size.width, height: size.height)
          .opacity(fade)
          .preferredColorScheme(.light)
      }
    }.clipped().onDisappear { departure?.cancel() }
  }

  func flightPosition(_ start: CGPoint, _ size: CGSize, _ t: Double, _ bob: Double) -> CGPoint {
    let end = CGPoint(x: size.width * 1.10, y: -size.height * 0.08)
    let speed = 1 - pow(1 - t, 1.32)
    let x = start.x + (end.x - start.x) * speed
    let y =
      start.y + (end.y - start.y) * speed + 0.092 * size.height * sin(speed * Double.pi * 2) + bob
    return CGPoint(x: x, y: y)
  }
}
