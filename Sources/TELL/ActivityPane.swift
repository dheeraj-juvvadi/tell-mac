import SwiftUI

struct ActivityPane: View {
  @Bindable var workspace: Workspace
  let compact: Bool
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var explain = false
  private var player: Playback { workspace.player }
  private var pass: Pass? { workspace.pass }
  private var samples: [Reading] { pass?.samples ?? [] }
  private var position: Int { min(samples.count - 1, player.index ?? (samples.count - 1)) }
  private var frame: Reading? { samples.indices.contains(position) ? samples[position] : nil }
  private var apple: Bool { (workspace.selected?.model ?? workspace.engine) == .apple }
  private var prefix: Bool {
    frame != nil && (position < samples.count - 1 || pass?.verdict == nil)
  }
  private var value: Double? { prefix ? frame?.score : pass?.score }
  private var tint: Color {
    if prefix { return .linkInk }
    if pass?.verdict?.needsReview == true { return .warning }
    return .ink
  }

  var body: some View {
    GeometryReader { bounds in
      let pad: CGFloat = bounds.size.width < 385 ? 20 : 28
      let small = bounds.size.height < 675
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 8) {
          Spacer().frame(width: 76)
          Text("TELL").font(.system(size: 14, weight: .semibold)).tracking(0.5)
          Spacer()
          if compact {
            Button("Chat") { workspace.compactNetwork = false }
              .buttonStyle(.bordered).controlSize(.small)
          } else {
            ToolButton("sidebar.left", "Hide model activity") { workspace.showNetwork = false }
          }
        }
        .foregroundStyle(Color.secondaryInk)
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(DragSurface())

        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 6) {
            Text("Model activity").font(.system(size: small ? 17 : 19, weight: .semibold)).tracking(
              -0.3)
            Spacer()
            if !apple {
              Picker(
                "Visualization",
                selection: Binding(
                  get: { player.showsGrid },
                  set: {
                    player.showsGrid = $0
                    if !$0 && !NetworkLayout.overview.contains(player.layer) {
                      player.layer = pass?.probe ?? 13
                    }
                  })
              ) {
                Image(systemName: "point.3.connected.trianglepath.dotted").tag(false).help(
                  "Network"
                )
                .accessibilityLabel("Network")
                Image(systemName: "square.grid.3x3").tag(true).help("All 28 layers")
                  .accessibilityLabel("All 28 layers")
              }
              .labelsHidden().pickerStyle(.segmented).frame(width: 79)
              .help("Switch between seven representative layers and all 28 layers")
            }
          }
          .padding(.top, small ? 10 : 20)
          .padding(.bottom, small ? 14 : 22)

          if apple {
            VStack(spacing: 14) {
              Image(systemName: "apple.intelligence").font(.system(size: 34)).foregroundStyle(
                Color.secondaryInk)
              Text("Apple on-device").font(.system(size: 18, weight: .medium))
              Text(
                "This model shares its response text only. Layer readings and TELL scores require the local Qwen adapter."
              )
              .font(.system(size: 14)).lineSpacing(3).multilineTextAlignment(.center)
              .foregroundStyle(Color.secondaryInk)
              .frame(maxWidth: 288)
              if workspace.hasPilot && workspace.selected == nil {
                Button("Use Qwen3 1.7B") { workspace.choose(.pilot) }
              }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          } else {
            let chartWidth = max(180, bounds.size.width - pad * 2)
            VStack {
              Spacer(minLength: 0)
              LayerNetwork(
                frame: frame, probe: pass?.probe ?? 13, tint: tint,
                sampleIndex: max(0, position),
                live: player.playing || workspace.activeChat, apple: false, player: player
              )
              .frame(maxHeight: chartWidth * 0.97)
              Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .padding(.bottom, small ? 10 : 19)
          }
          Rule()
          if !apple {
            VStack(alignment: .leading, spacing: 6) {
              HStack(spacing: 5) {
                Text(prefix ? "Partial score" : "Probe score")
                  .font(.system(size: 13, weight: .medium))
                Button {
                  explain.toggle()
                } label: {
                  Image(systemName: "info.circle").font(.system(size: 12)).frame(
                    width: 20, height: 20)
                }
                .hoverButton().accessibilityLabel("About this score")
                .popover(isPresented: $explain, arrowEdge: .trailing) {
                  VStack(alignment: .leading, spacing: 8) {
                    Text("Reading the score").font(.headline)
                    Text(
                      "Higher scores favour release. The pilot uses a layer 13 readout and token statistics. Scores during generation are provisional."
                    )
                    Text(
                      "Below 0.30, TELL withholds the draft. From 0.30 to below 0.80 it flags it. At 0.80 and above, it releases the answer."
                    )
                    Text("These experimental thresholds do not establish accuracy.")
                      .foregroundStyle(.secondary)
                  }.font(.system(size: 13)).lineSpacing(3).padding(18).frame(width: 306)
                }
                Spacer()
                if workspace.selected?.passes.count == 2 {
                  Picker(
                    "Pass",
                    selection: Binding(
                      get: { workspace.selectedPass },
                      set: { i in
                        if let id = workspace.selectedID { workspace.select(id, pass: i) }
                      })
                  ) {
                    Text("First draft").tag(0)
                    Text("Recheck").tag(1)
                  }.labelsHidden().controlSize(.small).fixedSize().disabled(workspace.running)
                }
              }.foregroundStyle(Color.secondaryInk)
              HStack(spacing: 10) {
                Text(value?.formattedScore ?? "–")
                  .font(.system(size: small ? 30 : 36, weight: .medium)).tracking(-1.25)
                  .monospacedDigit()
                  .lineLimit(1).minimumScaleFactor(0.76)
                  .contentTransition(reduced ? .identity : .numericText())
                Spacer(minLength: 0)
                if prefix || workspace.activeChat {
                  HStack(spacing: 6) {
                    if workspace.activeChat { ProgressView().controlSize(.small) }
                    Text(
                      workspace.activeChat
                        ? (workspace.selected?.phase == .classifying
                          ? "Classifying"
                          : (workspace.selectedPass == 1
                            ? "Rechecking" : (frame == nil ? "Preparing" : "Generating")))
                        : (player.playing ? "Replaying" : "Partial draft"))
                  }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryInk)
                } else if let verdict = pass?.verdict {
                  StatusLabel(verdict: verdict, override: pass?.label)
                } else {
                  Text(workspace.selected == nil ? "Waiting for a question" : workspace.summary)
                    .font(.system(size: 13)).foregroundStyle(Color.secondaryInk)
                }
              }
              ScoreRuler(
                value: value, low: pass?.flagAt ?? 0.30, high: pass?.releaseAt ?? 0.80,
                tint: tint
              )
              .frame(height: 32).padding(.top, 5)
            }
            .padding(.vertical, small ? 11 : 18)
            Rule()
            transport.padding(.top, small ? 10 : 17)
          } else {
            HStack {
              StatusLabel(verdict: .unscored)
              Spacer()
              Text("Text only").foregroundStyle(Color.secondaryInk)
            }
            .padding(.top, 18)
          }
        }
        .padding(.horizontal, pad)
        .padding(.bottom, small ? 14 : 23)
      }
      .frame(width: bounds.size.width, height: bounds.size.height)
      .background {
        Color.instrument
        if !opaque {
          Sky().opacity(colorScheme == .dark ? 0.115 : 0.16)
            .mask(
              LinearGradient(
                stops: [
                  .init(color: .black, location: 0),
                  .init(color: .black.opacity(0.45), location: 0.56),
                  .init(color: .clear, location: 0.91),
                ], startPoint: .top, endPoint: .bottom)
            )
            .allowsHitTesting(false)
        }
      }
    }
  }

  private var transport: some View {
    HStack(spacing: 12) {
      Button {
        player.toggle(samples)
      } label: {
        HStack(spacing: 6) {
          Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 11))
          Text(
            player.playing
              ? "Pause" : player.index != nil && position < samples.count - 1 ? "Play" : "Replay")
        }.font(.system(size: 13, weight: .medium)).padding(.vertical, 7).padding(.horizontal, 4)
      }
      .hoverButton()
      .disabled(samples.count < 2 || workspace.running)
      .help("Play the measured scores in sequence")
      TokenTrack(samples: samples, position: position, player: player).frame(height: 32)
        .disabled(workspace.running || samples.isEmpty)
      Text("\(max(0,position+1)) / \(samples.count)")
        .font(.system(size: 12)).foregroundStyle(Color.secondaryInk).monospacedDigit()
        .help("Selected token / generated tokens")
      Menu {
        ForEach([0.5, 1.0, 2.0], id: \.self) { speed in
          Button {
            player.speed = speed
          } label: {
            if speed == player.speed {
              Label("\(speed.formatted())×", systemImage: "checkmark")
            } else {
              Text("\(speed.formatted())×")
            }
          }
        }
        Divider()
        Button("Last token") { player.reset() }
      } label: {
        Text("\(player.speed.formatted())×").font(.system(size: 12)).frame(minWidth: 20)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(samples.isEmpty)
        .help("Replay speed")
    }
  }
}

struct ScoreRuler: View {
  let value: Double?
  let low, high: Double
  var tint: Color
  var body: some View {
    GeometryReader { geo in
      let width = max(1, geo.size.width)
      ZStack(alignment: .topLeading) {
        Capsule().fill(Color.ink.opacity(0.1)).frame(height: 6)
        if let value {
          Capsule().fill(tint).frame(width: width * value, height: 6)
        }
        ForEach([low, high], id: \.self) { point in
          Rectangle().fill(Color.secondaryInk.opacity(0.85))
            .frame(width: 1.2, height: 12).position(x: point * width, y: 3)
          Text(point.formatted(.number.precision(.fractionLength(2))))
            .position(x: point * width, y: 22)
        }
        HStack {
          Text("0")
          Spacer()
          Text("1")
        }.offset(y: 15)
      }
      .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.secondaryInk)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "Flag threshold \(low.formattedScore). Release threshold \(high.formattedScore).")
  }
}

struct TokenTrack: View {
  let samples: [Reading]
  let position: Int
  let player: Playback
  @Environment(\.isEnabled) private var enabled
  @State private var hover: Int?
  func index(_ x: CGFloat, _ width: CGFloat) -> Int {
    max(0, min(samples.count - 1, Int(x / max(width, 1) * CGFloat(samples.count))))
  }

  var body: some View {
    GeometryReader { geo in
      Canvas { c, size in
        if samples.isEmpty {
          c.stroke(
            Path { p in
              p.move(to: CGPoint(x: 0, y: size.height / 2))
              p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            }, with: .color(.hairline), lineWidth: 1)
        } else {
          let dx = size.width / CGFloat(samples.count)
          let width = min(6, max(1.2, dx * 0.66))
          for (i, sample) in samples.enumerated() {
            let height = max(3, sample.score * (size.height - 6))
            let bar = CGRect(
              x: (CGFloat(i) + 0.5) * dx - width / 2, y: (size.height - height) / 2, width: width,
              height: height)
            let color =
              hover == i || i == position
              ? Color.ink : .secondaryInk.opacity(i < position ? 0.7 : 0.22)
            c.fill(Path(roundedRect: bar, cornerRadius: width / 2), with: .color(color))
          }
        }
      }
      .contentShape(Rectangle())
      .onContinuousHover { event in
        if case .active(let location) = event, enabled {
          hover = index(location.x, geo.size.width)
        } else {
          hover = nil
        }
      }
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { event in
          if enabled { player.scrub(index(event.location.x, geo.size.width), count: samples.count) }
        }
      )
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Score through the response")
      .accessibilityValue("Token \(position+1) of \(samples.count)")
      .accessibilityAdjustableAction { direction in
        player.scrub(position + (direction == .increment ? 1 : -1), count: samples.count)
      }
      .help("Drag to inspect each token. Intermediate scores are provisional.")
    }
  }
}
