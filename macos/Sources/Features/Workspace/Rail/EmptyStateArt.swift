import SwiftUI

/// The empty-state drawings: small pixel-block pictures in the icon's mint, each block lit
/// with the icon's teal glow. Drawn on a 26 by 21 block grid, the same grid as the Figma set
/// ("Bench empty states, bit").
enum EmptyStateArt: CaseIterable {
    case preview
    case unplugged
    case simulator
    case folder
    case search
    case exited
    case phone
    case phoneAway

    static let columns = 26
    static let rows = 21

    /// The lit blocks, as column and row pairs.
    var blocks: Set<EmptyStateBlock> {
        var grid = EmptyStateGrid()
        switch self {
        case .preview:
            grid.roundedRect(1, 1, 24, 19)
            grid.row(1, 24, 5)
            for x in [4, 6, 8] { grid.set(x, 3) }
        case .unplugged:
            grid.column(9, 2, 6)
            grid.column(15, 2, 6)
            grid.roundedRect(7, 7, 17, 14)
            grid.column(12, 15, 19)
        case .simulator:
            grid.roundedRect(5, 1, 14, 19)
            grid.row(8, 11, 17)
            grid.row(18, 22, 2)
            grid.set(21, 3)
            grid.set(20, 4)
            grid.set(19, 5)
            grid.row(18, 22, 6)
        case .folder:
            grid.row(2, 8, 3)
            grid.set(9, 4)
            grid.row(10, 23, 5)
            grid.column(1, 4, 18)
            grid.column(24, 6, 18)
            grid.row(2, 23, 19)
            grid.column(12, 9, 15)
            grid.row(9, 15, 12)
        case .search:
            grid.ring(centerX: 10, centerY: 9, radius: 7)
            grid.line(15, 14, 21, 20)
            grid.line(16, 14, 22, 20)
        case .exited:
            grid.line(6, 5, 11, 10)
            grid.line(11, 10, 6, 15)
            grid.line(7, 5, 12, 10)
            grid.line(12, 10, 7, 15)
            grid.row(15, 21, 14)
            grid.row(15, 21, 15)
        case .phone:
            // A phone with Run's play mark on its screen.
            grid.roundedRect(8, 1, 17, 19)
            grid.row(11, 14, 3)
            grid.row(11, 14, 17)
            grid.column(11, 7, 13)
            grid.column(12, 8, 12)
            grid.column(13, 9, 11)
            grid.set(14, 10)
        case .phoneAway:
            // A phone with its cable lying unplugged beside it.
            grid.roundedRect(2, 1, 11, 19)
            grid.row(5, 8, 3)
            grid.row(5, 8, 17)
            grid.row(14, 16, 9)
            grid.row(14, 16, 11)
            grid.column(14, 9, 11)
            grid.roundedRect(17, 7, 21, 13)
            grid.row(22, 24, 10)
        }
        return grid.blocks
    }
}

struct EmptyStateBlock: Hashable {
    var x: Int
    var y: Int
}

/// Plots lines and shapes onto the block grid.
private struct EmptyStateGrid {
    var blocks: Set<EmptyStateBlock> = []

    mutating func set(_ x: Int, _ y: Int) {
        guard x >= 0, y >= 0, x < EmptyStateArt.columns, y < EmptyStateArt.rows else { return }
        blocks.insert(EmptyStateBlock(x: x, y: y))
    }

    mutating func row(_ x0: Int, _ x1: Int, _ y: Int) {
        for x in x0...x1 { set(x, y) }
    }

    mutating func column(_ x: Int, _ y0: Int, _ y1: Int) {
        for y in y0...y1 { set(x, y) }
    }

    /// A rectangle outline with its four corner blocks left out.
    mutating func roundedRect(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
        row(x0 + 1, x1 - 1, y0)
        row(x0 + 1, x1 - 1, y1)
        column(x0, y0 + 1, y1 - 1)
        column(x1, y0 + 1, y1 - 1)
    }

    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
        let steps = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            set(Int((Double(x0) + Double(x1 - x0) * t).rounded()),
                Int((Double(y0) + Double(y1 - y0) * t).rounded()))
        }
    }

    mutating func ring(centerX: Double, centerY: Double, radius: Double) {
        for y in 0..<EmptyStateArt.rows {
            for x in 0..<EmptyStateArt.columns
            where abs(hypot(Double(x) - centerX, Double(y) - centerY) - radius) < 0.5 {
                set(x, y)
            }
        }
    }
}

private enum EmptyStateColor {
    static let mint = Color(red: 0x8F / 255, green: 0xE8 / 255, blue: 0xE0 / 255)
    static let glow = Color(red: 0x22 / 255, green: 0xB8 / 255, blue: 0xB0 / 255)
    static let glass = Color(red: 0x0B / 255, green: 0x55 / 255, blue: 0x60 / 255)
}

/// A busy mark in the empty states' colors: six small dots in a 2 by 3 column with one lit
/// dot chasing round them, with a fading tail.
struct BitSpinner: View {
    /// Distance between dot centers, in points.
    var pitch: CGFloat = 4

    /// The six dots, clockwise from the top left.
    private static let ring: [(Int, Int)] = [(0, 0), (1, 0), (1, 1), (1, 2), (0, 2), (0, 1)]

    var body: some View {
        let size = pitch * 0.7
        TimelineView(.periodic(from: .now, by: 0.09)) { timeline in
            let step = Int(timeline.date.timeIntervalSinceReferenceDate / 0.09) % Self.ring.count
            Canvas { context, _ in
                for (index, dot) in Self.ring.enumerated() {
                    // 0 for the head, counting up along the tail.
                    let behind = (step - index + Self.ring.count) % Self.ring.count
                    let opacity = behind < 3 ? 1 - Double(behind) * 0.3 : 0.15
                    let rect = CGRect(x: CGFloat(dot.0) * pitch, y: CGFloat(dot.1) * pitch, width: size, height: size)
                    context.fill(Path(ellipseIn: rect), with: .color(EmptyStateColor.mint.opacity(opacity)))
                }
            }
        }
        .frame(width: pitch + size, height: pitch * 2 + size)
        .shadow(color: EmptyStateColor.glow.opacity(0.5), radius: 2)
    }
}

/// One drawing, drawn as softly lit blocks: dimmed so it sits back behind the text.
struct EmptyStateArtView: View {
    var art: EmptyStateArt
    /// Distance between block centers, in points.
    var pitch: CGFloat = 4.5

    var body: some View {
        let blocks = art.blocks
        let size = pitch * 5 / 6
        Canvas { context, _ in
            var path = Path()
            for block in blocks {
                path.addRect(CGRect(x: CGFloat(block.x) * pitch, y: CGFloat(block.y) * pitch,
                                    width: size, height: size))
            }
            context.fill(path, with: .color(EmptyStateColor.mint.opacity(0.6)))
        }
        .frame(width: CGFloat(EmptyStateArt.columns) * pitch,
               height: CGFloat(EmptyStateArt.rows) * pitch)
        .shadow(color: EmptyStateColor.glow.opacity(0.35), radius: 4)
        .accessibilityHidden(true)
    }
}

/// The icon's glass behind a drawing: a teal glow and a faint grid that fade out to the
/// panel's own background, so the empty state has no edge.
struct EmptyStateBackdrop: View {
    var pitch: CGFloat = 4.5

    /// The backdrop grows and shrinks with the drawing.
    private var scale: CGFloat { pitch / 4.5 }

    var body: some View {
        ZStack {
            RadialGradient(colors: [EmptyStateColor.glass.opacity(0.22), .clear],
                           center: .center, startRadius: 0, endRadius: 150 * scale)
            Canvas { context, size in
                // Lines run through block centers, every fourth block.
                let step = pitch * 4
                let mid = CGPoint(x: size.width / 2, y: size.height / 2)
                var path = Path()
                var x = mid.x.truncatingRemainder(dividingBy: step)
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    x += step
                }
                var y = mid.y.truncatingRemainder(dividingBy: step)
                while y < size.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    y += step
                }
                context.stroke(path, with: .color(EmptyStateColor.mint.opacity(0.04)), lineWidth: 1)
            }
            .mask(RadialGradient(colors: [.white, .white.opacity(0.75), .clear],
                                 center: .center, startRadius: 0, endRadius: 140 * scale))
        }
        .frame(width: 340 * scale, height: 280 * scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A drawing over its backdrop, with a title, a short hint and an optional action.
struct EmptyStateView: View {
    var art: EmptyStateArt
    var title: String
    var message: String?
    var action: (title: String, run: () -> Void)?
    var detail: String?
    var pitch: CGFloat = 4.5

    var body: some View {
        VStack(spacing: 20) {
            EmptyStateArtView(art: art, pitch: pitch)
                .background(EmptyStateBackdrop(pitch: pitch))

            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                if let message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)

            if let action {
                Button(action.title, action: action.run)
                    .buttonStyle(PillButtonStyle())
            }
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(24)
        .frame(maxWidth: 360)
    }
}
