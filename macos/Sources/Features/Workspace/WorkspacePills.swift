import SwiftUI

/// One shape language for the window: tabs, fields, menus and text buttons are capsules,
/// icon buttons are circles, all at the tab height and filled with a tint of the text
/// color so they follow the terminal's theme.
enum PillMetrics {
    /// The tab height for a titlebar row, which every pill in that row shares.
    static func height(titlebar: CGFloat) -> CGFloat { min(max(20, titlebar - 12), 26) }

    /// Height of pills outside the titlebar row.
    static let height: CGFloat = 26

    /// Fill tints: a resting field, a hovered control, a selected or pressed one.
    static let rest = 0.08
    static let hover = 0.07
    static let selected = 0.12
    static let pressed = 0.16
}

/// A circular icon button: no chrome at rest, a soft circle on hover.
struct PillIconButtonStyle: ButtonStyle {
    var size: CGFloat = PillMetrics.height

    func makeBody(configuration: Configuration) -> some View {
        PillIconButton(configuration: configuration, size: size)
    }

    private struct PillIconButton: View {
        let configuration: Configuration
        let size: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .frame(width: size, height: size)
                .background(Circle().fill(Color.primary.opacity(fill)))
                .contentShape(Circle())
                .opacity(isEnabled ? 1 : 0.35)
                .onHover { hovering = $0 }
        }

        private var fill: Double {
            guard isEnabled else { return 0 }
            return configuration.isPressed ? PillMetrics.pressed : hovering ? PillMetrics.hover : 0
        }
    }
}

/// A capsule text button, for actions in empty states, cards and popovers.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PillButton(configuration: configuration)
    }

    private struct PillButton: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: PillMetrics.height)
                .background(Capsule().fill(Color.primary.opacity(fill)))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
        }

        private var fill: Double {
            configuration.isPressed ? PillMetrics.pressed + 0.04 : hovering ? PillMetrics.selected + 0.02 : PillMetrics.selected
        }
    }
}

extension View {
    /// A capsule well for a text field or a menu: tinted at rest, outlined while focused.
    func pillField(height: CGFloat = PillMetrics.height, focused: Bool = false) -> some View {
        self
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(Capsule().fill(Color.primary.opacity(PillMetrics.rest)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(focused ? 0.22 : 0), lineWidth: 1))
    }
}
