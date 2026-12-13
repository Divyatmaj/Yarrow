import SwiftUI

extension Color {
    /// Yarrow's main colour: red on light backgrounds, yellow on dark ones, so it stays readable on both.
    static let brand = Color(nsColor: NSColor(name: nil) { look in
        look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.796, blue: 0.18, alpha: 1)
            : NSColor(srgbRed: 0.757, green: 0.125, blue: 0.149, alpha: 1)
    })
    static let brandRed = Color(.sRGB, red: 0.788, green: 0.145, blue: 0.169)
    static let brandYellow = Color(.sRGB, red: 1, green: 0.796, blue: 0.18)
    static let brandAmber = Color(.sRGB, red: 0.91, green: 0.6, blue: 0.102)
}

/// The Yarrow spider. The same outline as Resources/logo.svg, on its 1600-point grid.
struct SpiderMark: View {
    private static let half: [(CGFloat, CGFloat)] = [
        (800, 468), (601, 641), (508, 529), (555, 352), (642, 165), (498, 329), (414, 549), (571, 714),
        (565, 742), (346, 627), (385, 314), (306, 488), (253, 675), (560, 815), (261, 940), (313, 1112),
        (391, 1286), (353, 990), (577, 883), (584, 905), (423, 1069), (504, 1275), (642, 1434), (562, 1254),
        (516, 1089), (621, 967), (674, 1009), (671, 1083), (701, 1141), (743, 1181), (727, 1100), (739,
        1062), (800, 1109)
    ]
    private static let eye: [(CGFloat, CGFloat)] = [
        (629, 810), (764, 931), (690, 931), (646, 894)
    ]

    private struct Outline: Shape {
        let points: [(CGFloat, CGFloat)]
        let mirrored: Bool
        func path(in rect: CGRect) -> Path {
            let s = min(rect.width, rect.height) / 1600
            return Path { p in
                p.addLines(points.map { CGPoint(x: rect.midX + (mirrored ? 800 - $0.0 : $0.0 - 800) * s,
                                                y: rect.midY + ($0.1 - 800) * s) })
                p.closeSubpath()
            }
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 360 / 1600 * 100).fill(Color.brandRed).frame(width: 100, height: 100)
            Outline(points: Self.half, mirrored: false).fill(Color.brandYellow)
            Outline(points: Self.half, mirrored: true).fill(Color.brandAmber)
            ForEach([false, true], id: \.self) { Outline(points: Self.eye, mirrored: $0).fill(Color(.sRGB, red: 0.17, green: 0.04, blue: 0.05)) }
        }
        .frame(width: 100, height: 100)
        .accessibilityHidden(true)
    }
}
