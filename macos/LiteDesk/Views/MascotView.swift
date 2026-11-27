import SwiftUI

/// The LiteDesk pointer from the landing page: a white cursor in marker ink
/// with a teal offset outline and googly eyes. Its face reports state.
enum MascotMood: Equatable {
    case idle, wait, ok, happy, wow
}

struct MascotView: View {
    var mood: MascotMood = .idle
    var size: CGFloat = 40

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            MascotCanvas(mood: mood)
                .id(mood)
                .transition(.opacity)
        }
        .frame(width: size, height: size * 1.14)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: mood)
        .accessibilityHidden(true)
    }
}

private struct MascotCanvas: View {
    let mood: MascotMood

    private static let viewBox = CGRect(x: -6, y: -10, width: 132, height: 150)
    private static let shadow = SVGPath.parse("M20 13 L104 92 L66 93 L47 131 Z")
    private static let body = SVGPath.parse("M15 7 C 40 30, 75 62, 100 87 C 88 88, 74 87, 62 88 C 56 101, 50 114, 43 127 C 34 88, 24 47, 15 7 Z")
    private static let ticks = SVGPath.parse("M13 3 l-3 -9 M19 4 l2 -10 M24 8 l6 -7")
    private static let happyEyes = SVGPath.parse("M30 56 q6 -7 12 0 M47 56 q6 -7 12 0")

    private var mouth: Path {
        switch mood {
        case .idle: return SVGPath.parse("M40 72 q6 5 12 0")
        case .wait: return SVGPath.parse("M41 74 h10")
        case .ok: return SVGPath.parse("M39 71 q7 7 14 0")
        case .happy: return SVGPath.parse("M37 70 q9 13 18 0 z")
        case .wow: return Path(ellipseIn: CGRect(x: 46 - 3.4, y: 70, width: 6.8, height: 8))
        }
    }

    private var pupilOffset: CGSize {
        switch mood {
        case .idle: return CGSize(width: 1.6, height: -1.6)
        case .wait: return CGSize(width: -1.8, height: -2)
        case .ok: return CGSize(width: 0.6, height: 0.4)
        case .happy: return CGSize(width: 0.4, height: 0.2)
        case .wow: return .zero
        }
    }

    var body: some View {
        Canvas { context, size in
            let box = Self.viewBox
            let scale = min(size.width / box.width, size.height / box.height)
            context.translateBy(x: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)

            let ink = GraphicsContext.Shading.color(Notebook.ink)
            context.stroke(Self.shadow, with: .color(Notebook.teal), style: StrokeStyle(lineWidth: 5, lineJoin: .round))
            context.fill(Self.body, with: .color(.white))
            context.stroke(Self.body, with: ink, style: StrokeStyle(lineWidth: 3.6, lineJoin: .round))
            context.stroke(Self.ticks, with: ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))

            for centerX in [36.0, 53.0] {
                let eye = Path(ellipseIn: CGRect(x: centerX - 7, y: 48, width: 14, height: 14))
                context.fill(eye, with: .color(.white))
                context.stroke(eye, with: ink, lineWidth: 2.6)
            }

            if mood == .happy {
                context.stroke(Self.happyEyes, with: ink, style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
            } else {
                for centerX in [36.0, 53.0] {
                    let pupil = CGRect(x: centerX + pupilOffset.width - 3.2, y: 55 + pupilOffset.height - 3.2, width: 6.4, height: 6.4)
                    context.fill(Path(ellipseIn: pupil), with: ink)
                }
            }

            switch mood {
            case .happy: context.fill(mouth, with: .color(Notebook.pink))
            case .wow: context.fill(mouth, with: ink)
            default: break
            }
            context.stroke(mouth, with: ink, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
        }
    }
}
