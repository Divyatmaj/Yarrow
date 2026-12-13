import SwiftUI

/// Every colour the app uses. Green is for selection, primary buttons and bars, amber for
/// warnings, red for destructive actions. Everything else is neutral.
extension Color {
    static let accentFill = Color(nsColor: rgb(0x1FC762))
    /// Text and icons on top of `accentFill`.
    static let onAccent = Color(nsColor: rgb(0x06210F))
    /// Green that stays readable as text: #1FC762 is too pale on white.
    static let accentText = adaptive(light: 0x0B7A38, dark: 0x3DDC7F)
    static let warning = adaptive(light: 0x8F5A00, dark: 0xF2B544)
    static let danger = adaptive(light: 0xC4262E, dark: 0xFF6961)

    static let surface = Color(nsColor: .controlBackgroundColor)
    static let hairline = Color.primary.opacity(0.08)
    static let track = Color.primary.opacity(0.08)

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) })
    }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let page: CGFloat = 24
}

enum Radius {
    static let control: CGFloat = 6
    static let card: CGFloat = 10
}

/// The one button look. `.secondary` is the default everywhere; the others are opted into.
struct AppButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive, quiet }
    var kind: Kind = .secondary

    func makeBody(configuration: Configuration) -> some View { Look(kind: kind, configuration: configuration) }

    private struct Look: View {
        let kind: Kind
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.controlSize) private var size
        @ViewState private var hover = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Radius.control)
            configuration.label
                .font(size == .small ? .callout : .body)
                .fontWeight(kind == .primary ? .semibold : .regular)
                .lineLimit(1)
                .foregroundStyle(text)
                .padding(.horizontal, kind == .quiet ? 0 : (size == .small ? 8 : 12))
                .padding(.vertical, kind == .quiet ? 0 : (size == .small ? 2 : 4))
                .background(shape.fill(fill))
                .overlay(shape.fill(Color.primary.opacity(kind == .quiet ? 0 : (configuration.isPressed ? 0.12 : (hover && isEnabled ? 0.05 : 0)))))
                .opacity(isEnabled ? (kind == .quiet && configuration.isPressed ? 0.6 : 1) : 0.45)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }

        private var text: Color {
            switch kind {
            case .primary: isEnabled ? .onAccent : .primary
            case .secondary: .primary
            case .destructive: isEnabled ? .danger : .primary
            case .quiet: .accentText
            }
        }

        private var fill: Color {
            switch kind {
            case .primary: isEnabled ? .accentFill : .primary.opacity(0.09)
            case .secondary: .primary.opacity(0.09)
            case .destructive: isEnabled ? .danger.opacity(0.14) : .primary.opacity(0.09)
            case .quiet: .clear
            }
        }
    }
}

extension ButtonStyle where Self == AppButtonStyle {
    static var app: AppButtonStyle { AppButtonStyle() }
    static var primary: AppButtonStyle { AppButtonStyle(kind: .primary) }
    static var destructive: AppButtonStyle { AppButtonStyle(kind: .destructive) }
    static var quiet: AppButtonStyle { AppButtonStyle(kind: .quiet) }
}
