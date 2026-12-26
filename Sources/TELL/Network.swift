import SwiftUI

/// A schematic of the residual stream. Edges indicate order, never inferred attention.
nonisolated enum NetworkLayout {
  static let overview = [0, 4, 9, 13, 18, 22, 27]
  static let nodeCounts = [4, 8, 8, 8, 8, 8, 4]
  static let heightFactors = [0.46, 0.82, 0.94, 1.0, 0.94, 0.82, 0.46]

  static func magnitude(_ frame: Reading?, layer: Int, group: Int = 0, count: Int = 1) -> Double? {
    guard let frame, frame.rms.count == Pass.width, (0..<Pass.layers).contains(layer),
      count > 0, Pass.groups % count == 0, (0..<count).contains(group)
    else { return nil }
    let size = Pass.groups / count
    let start = layer * Pass.groups + group * size
    let values = frame.rms[start..<(start + size)]
    return sqrt(values.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(size))
  }

  static func level(_ frame: Reading?, layer: Int, group: Int, count: Int) -> Double {
    guard let rms = magnitude(frame, layer: layer, group: group, count: count),
      let baseline = magnitude(frame, layer: layer), baseline > 0
    else { return 0 }
    return min(1, max(0, (rms / baseline - 0.24) / 1.35))
  }

  static func index(at x: CGFloat, width: CGFloat, grid: Bool) -> Int {
    let length = grid ? Pass.layers : overview.count
    let fraction = min(1, max(0, (x - 12) / max(width - 24, 1)))
    let index = Int((fraction * CGFloat(length - 1)).rounded())
    return grid ? index : overview[index]
  }
}

struct LayerNetwork: View {
  let frame: Reading?
  var probe: Int
  var tint: Color
  var sampleIndex: Int
  var live: Bool
  var apple: Bool
  let player: Playback
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.colorSchemeContrast) private var contrast
  @State private var hovered: Int?

  var body: some View {
    VStack(spacing: 10) {
      GeometryReader { geometry in
        let grid = player.showsGrid
        let selected = hovered ?? player.layer
        Canvas { context, size in
          if grid {
            gridDrawing(&context, size: size, selected: selected)
          } else {
            networkDrawing(&context, size: size, selected: selected)
          }
        }
        .contentShape(Rectangle())
        .onContinuousHover { point in
          switch point {
          case .active(let location):
            hovered = NetworkLayout.index(at: location.x, width: geometry.size.width, grid: grid)
          case .ended: hovered = nil
          }
        }
        .gesture(
          DragGesture(minimumDistance: 0).onChanged { value in
            player.layer = NetworkLayout.index(
              at: value.location.x, width: geometry.size.width, grid: grid)
          }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
          grid ? "All 28 layers" : "Network overview, seven representative layers"
        )
        .accessibilityValue(readout(selected))
        .accessibilityAdjustableAction { direction in
          let indices = grid ? Array(0..<Pass.layers) : NetworkLayout.overview
          let i = indices.firstIndex(of: player.layer) ?? 0
          player.layer =
            indices[min(indices.count - 1, max(0, i + (direction == .increment ? 1 : -1)))]
        }
      }
      HStack(spacing: 5) {
        if !apple {
          let l = hovered ?? player.layer
          Text("Layer \(l)").fontWeight(.medium).foregroundStyle(Color.ink)
          if l == probe {
            Text("·").foregroundStyle(Color.muted)
            Text("Probe").foregroundStyle(tint)
          }
          Spacer()
          if let value = NetworkLayout.magnitude(frame, layer: l) {
            Text("RMS \(value.formatted(.number.precision(.fractionLength(3))))").monospacedDigit()
              .help("Root mean square of all 2,048 residual values in this layer.")
          } else {
            Text("28 layers")
          }
        } else {
          Text("Text only").fontWeight(.medium)
          Spacer()
          Text("No layer access")
        }
      }.font(.system(size: 12)).foregroundStyle(Color.secondaryInk)
    }
  }

  private func readout(_ layer: Int) -> String {
    guard let value = NetworkLayout.magnitude(frame, layer: layer) else {
      return "Waiting for readings"
    }
    return
      "Layer \(layer), root mean square \(value.formatted(.number.precision(.fractionLength(3))))"
  }

  private func networkDrawing(_ c: inout GraphicsContext, size: CGSize, selected: Int) {
    let w = max(1, size.width - 24)
    let h = max(1, size.height - 42)
    let layers = NetworkLayout.overview
    let lineStrength = contrast == .increased ? 1.5 : 1.0
    let activeColumn = !reduce && live && frame != nil ? sampleIndex % layers.count : -1
    let pointSize = min(5.0, max(2.8, w / 94))
    var previous = [CGPoint]()
    var nodes = [(CGPoint, Int, Int, Double)]()
    for (i, layer) in layers.enumerated() {
      let height = h * CGFloat(NetworkLayout.heightFactors[i])
      let count = NetworkLayout.nodeCounts[i]
      let x = 12 + CGFloat(i) * w / CGFloat(layers.count - 1)
      var column = [CGPoint]()
      for j in 0..<count {
        let y: CGFloat = 10 + (h - height) * 0.5 + CGFloat(j) * height / CGFloat(count - 1)
        let point = CGPoint(x: x, y: y)
        let factor = NetworkLayout.level(frame, layer: layer, group: j, count: count)
        nodes.append((point, layer, i, factor))
        column.append(point)
        let centre = Double(j) / Double(count - 1)
        for (k, a) in previous.enumerated() {
          let distance = abs(Double(k) / Double(previous.count - 1) - centre)
          if distance > 0.61 { continue }
          let delta = (x - a.x) * 0.36
          var path = Path()
          path.move(to: a)
          path.addCurve(
            to: point, control1: CGPoint(x: a.x + delta, y: a.y),
            control2: CGPoint(x: x - delta, y: y))
          let emphasized = layer == selected || (i > 0 && layers[i - 1] == selected)
          let opacity =
            (0.075 + (1.0 - distance) * 0.09 + factor * 0.08) * (frame == nil ? 0.62 : 1.0)
          let color = emphasized && frame != nil ? tint : Color.ink
          c.stroke(
            path, with: .color(color.opacity(opacity * lineStrength)),
            lineWidth: distance == 0 ? 1 : 0.74)
        }
      }
      if !apple {
        let chosen = selected == layer
        let text = Text("\(layer)").font(.system(size: 11, weight: chosen ? .semibold : .regular))
          .foregroundStyle(chosen ? tint : .secondaryInk)
        c.draw(text, at: CGPoint(x: x, y: size.height - 9))
      }
      previous = column
    }
    for (point, layer, column, factor) in nodes {
      let isSelected = layer == selected
      let accent = isSelected || column == activeColumn
      let radius = pointSize * (frame == nil ? 0.82 : 0.62 + factor * 0.84)
      let bounds = CGRect(
        x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
      c.fill(Path(ellipseIn: bounds.insetBy(dx: -1.5, dy: -1.5)), with: .color(.instrument))
      let path = Path(ellipseIn: bounds)
      let shade = accent ? tint : Color.ink
      if frame == nil {
        c.stroke(
          path, with: .color(shade.opacity(isSelected && !apple ? 0.84 : 0.36)), lineWidth: 1.05)
      } else {
        c.fill(path, with: .color(shade.opacity(accent ? 0.98 : min(0.95, 0.35 + 0.6 * factor))))
        if isSelected {
          c.stroke(
            Path(ellipseIn: bounds.insetBy(dx: -2.5, dy: -2.5)), with: .color(tint.opacity(0.35)),
            lineWidth: 0.9)
        }
      }
    }
  }

  private func gridDrawing(_ c: inout GraphicsContext, size: CGSize, selected: Int) {
    let dx = max(1, (size.width - 24) / CGFloat(Pass.layers - 1))
    let dy = max(1, (size.height - 44) / CGFloat(Pass.groups - 1))
    let tile = min(dx * 0.77, dy * 0.8)
    for l in 0..<Pass.layers {
      let x = 12 + CGFloat(l) * dx
      if selected == l {
        let line = CGRect(x: x - dx / 2, y: 0, width: dx, height: size.height - 24)
        c.fill(Path(roundedRect: line, cornerRadius: 4), with: .color(tint.opacity(0.11)))
      }
      for j in 0..<Pass.groups {
        let value = NetworkLayout.level(frame, layer: l, group: j, count: Pass.groups)
        let box = CGRect(
          x: x - tile / 2, y: 10 + CGFloat(j) * dy - tile / 2, width: tile, height: tile)
        c.fill(
          Path(roundedRect: box, cornerRadius: tile * 0.25),
          with: .color(
            (l == selected ? tint : Color.ink).opacity(frame == nil ? 0.11 : 0.10 + 0.9 * value)))
      }
      if l == selected || (l.isMultiple(of: 5) && abs(l - selected) >= 3) {
        c.draw(
          Text("\(l)").font(.system(size: 11)).foregroundStyle(
            l == selected ? tint : .secondaryInk),
          at: CGPoint(x: x, y: size.height - 9))
      }
    }
  }
}
