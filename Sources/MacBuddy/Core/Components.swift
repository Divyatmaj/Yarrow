import SwiftUI

/// Title, one-line description and optional actions at the top of every page.
struct PageHeader<Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(subtitle).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.s) { actions }
        }
    }
}

extension PageHeader where Actions == EmptyView {
    init(title: String, subtitle: String) { self.init(title: title, subtitle: subtitle) { EmptyView() } }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card).fill(Color.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
    }
}

/// The left side of every table or list row: an icon, a name and a smaller second line.
struct RowLabel: View {
    var symbol: String? = nil
    var file: String? = nil
    let title: String
    var detail: String? = nil
    var detailLines: Int? = 1
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 10) {
            if let file {
                Image(nsImage: NSWorkspace.shared.icon(forFile: file)).resizable().frame(width: 22, height: 22)
            } else if let symbol {
                Image(systemName: symbol).font(.title3).foregroundStyle(tint).frame(width: 22)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).truncationMode(.middle)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(detailLines).truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: detailLines == nil)
                }
            }
        }
    }
}

/// A small neutral icon button for rows, such as Show in Finder.
struct IconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @ViewState private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(hover ? .primary : .secondary)
                .frame(width: 22, height: 20)
                .background(RoundedRectangle(cornerRadius: Radius.control).fill(Color.primary.opacity(hover ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// One line of feedback: something finished, or something to watch out for.
struct Notice: View {
    enum Kind { case done, info, warning }
    let kind: Kind
    let text: String

    var body: some View {
        Label {
            Text(text).foregroundStyle(kind == .warning ? Color.warning : .primary)
        } icon: {
            switch kind {
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentText)
            case .info: Image(systemName: "info.circle").foregroundStyle(.secondary)
            case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.warning)
            }
        }
    }
}

struct SafetyBadge: View {
    let safety: Safety
    var body: some View {
        let tint: Color = safety == .safe ? .secondary : .warning
        Text(safety.label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.16)))
            .foregroundStyle(tint)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var caption: String? = nil
    var tint: Color = .primary
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(tint)
                if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
        }
    }
}

/// Horizontal proportional bar used in lists (sizes, CPU shares…).
struct ShareBar: View {
    let fraction: Double
    var tint: Color = .accentFill
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.track)
                Capsule().fill(tint).frame(width: max(2, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// Checkbox used in every list (nil = some of the items inside are selected).
struct Checkbox: View {
    let state: Bool?
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if state == false {
                    Image(systemName: "square").foregroundStyle(.secondary)
                } else {
                    Image(systemName: state == true ? "checkmark.square.fill" : "minus.square.fill")
                        .symbolRenderingMode(.palette).foregroundStyle(Color.onAccent, Color.accentFill)
                }
            }
            .font(.title3).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(state == true ? "Selected" : (state == nil ? "Partly selected" : "Not selected"))
    }
}

struct EmptyStateView<Action: View>: View {
    let icon: String
    let title: String
    let message: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 36, weight: .light)).foregroundStyle(.tertiary)
            Text(title).font(.title3.weight(.semibold))
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            action.padding(.top, Space.xs)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

extension EmptyStateView where Action == EmptyView {
    init(icon: String, title: String, message: String) { self.init(icon: icon, title: title, message: message) { EmptyView() } }
}