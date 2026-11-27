import AppKit
import CoreText
import SwiftUI

/// "Notebook" visual language shared with the landing page (landing/DESIGN.md):
/// squared paper, black marker ink, yellow/pink/teal highlighters, wobbly
/// hand-drawn boxes whose only depth is a second offset pen stroke.

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

enum Notebook {
    static let paper = Color(hex: 0xFBFCFD)
    static let grid = Color(hex: 0xDBE6F1)
    static let margin = Color(hex: 0xF2A3B8)
    static let sheet = Color.white
    static let ink = Color(hex: 0x141414)
    static let inkSoft = Color(hex: 0x3A3A3A)
    static let inkMute = Color(hex: 0x565656)
    static let yellow = Color(hex: 0xFFE84D)
    static let pink = Color(hex: 0xFF6FAE)
    static let pinkInk = Color(hex: 0xC21D61)
    static let teal = Color(hex: 0x2DD4BF)
    static let tealInk = Color(hex: 0x0B6E62)

    static let cell: CGFloat = 24
    static let marginX: CGFloat = 32
}

// MARK: - Fonts

/// Shantell Sans (informal, bounce 35) for anything a person would scribble,
/// Golos Text for sentences, JetBrains Mono only for connection addresses.
/// Static instances live in Resources/Fonts and are registered per process.
enum NotebookFonts {
    static func register() {
        let fileManager = FileManager.default
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            Bundle.main.bundleURL.appendingPathComponent("LiteDesk_LiteDesk.bundle/Fonts"),
            Bundle.main.bundleURL.appendingPathComponent("LiteDesk_LiteDesk.bundle/Contents/Resources/Fonts"),
        ]
        guard let directory = candidates.compactMap({ $0 }).first(where: { fileManager.fileExists(atPath: $0.path) }),
              let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        let fonts = files.filter { $0.pathExtension.lowercased() == "ttf" }
        CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
    }
}

enum MarkerWeight: String {
    case semibold = "SemiBold"
    case bold = "Bold"
    case extraBold = "ExtraBold"
}

enum ProseWeight: String {
    case regular = "Regular"
    case medium = "Medium"
    case semibold = "SemiBold"
}

extension Font {
    static func marker(_ size: CGFloat, _ weight: MarkerWeight = .bold) -> Font {
        .custom("ShantellSansInformal-\(weight.rawValue)", fixedSize: size)
    }

    static func prose(_ size: CGFloat, _ weight: ProseWeight = .regular) -> Font {
        .custom("GolosText-\(weight.rawValue)", fixedSize: size)
    }

    static func address(_ size: CGFloat, semibold: Bool = true) -> Font {
        .custom(semibold ? "JetBrainsMono-SemiBold" : "JetBrainsMono-Regular", fixedSize: size)
    }
}

// MARK: - SVG path data (the landing's doodles are authored as SVG paths)

enum SVGPath {
    private enum Token {
        case command(Character)
        case number(CGFloat)
    }

    static func parse(_ data: String) -> Path {
        let tokens = tokenize(data)
        var path = Path()
        var index = 0
        var command: Character = "M"
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastCubicControl: CGPoint?

        func number() -> CGFloat {
            guard index < tokens.count, case let .number(value) = tokens[index] else { return 0 }
            index += 1
            return value
        }

        while index < tokens.count {
            if case let .command(next) = tokens[index] {
                command = next
                index += 1
            }
            let relative = command.isLowercase
            let base = current
            func point() -> CGPoint {
                let x = number(), y = number()
                return relative ? CGPoint(x: base.x + x, y: base.y + y) : CGPoint(x: x, y: y)
            }

            switch command.lowercased() {
            case "m":
                current = point()
                subpathStart = current
                path.move(to: current)
                command = relative ? "l" : "L"
                lastCubicControl = nil
            case "l":
                current = point()
                path.addLine(to: current)
                lastCubicControl = nil
            case "h":
                let x = number()
                current = CGPoint(x: relative ? base.x + x : x, y: base.y)
                path.addLine(to: current)
                lastCubicControl = nil
            case "v":
                let y = number()
                current = CGPoint(x: base.x, y: relative ? base.y + y : y)
                path.addLine(to: current)
                lastCubicControl = nil
            case "c":
                let control1 = point(), control2 = point(), end = point()
                path.addCurve(to: end, control1: control1, control2: control2)
                lastCubicControl = control2
                current = end
            case "s":
                let reflected = lastCubicControl.map { CGPoint(x: 2 * base.x - $0.x, y: 2 * base.y - $0.y) } ?? base
                let control2 = point(), end = point()
                path.addCurve(to: end, control1: reflected, control2: control2)
                lastCubicControl = control2
                current = end
            case "q":
                let control = point(), end = point()
                path.addQuadCurve(to: end, control: control)
                lastCubicControl = nil
                current = end
            case "z":
                path.closeSubpath()
                current = subpathStart
                lastCubicControl = nil
                if index < tokens.count, case .number = tokens[index] { index += 1 }
            default:
                index += 1
            }
        }
        return path
    }

    private static func tokenize(_ data: String) -> [Token] {
        var tokens: [Token] = []
        var buffer = ""
        func flush() {
            if let value = Double(buffer) { tokens.append(.number(CGFloat(value))) }
            buffer = ""
        }
        for character in data {
            if character.isLetter && character != "e" {
                flush()
                tokens.append(.command(character))
            } else if character == "-" {
                if buffer.last != "e" { flush() }
                buffer.append(character)
            } else if character == "." {
                if buffer.contains(".") { flush() }
                buffer.append(character)
            } else if character.isNumber || character == "e" {
                buffer.append(character)
            } else {
                flush()
            }
        }
        flush()
        return tokens
    }
}

/// An SVG path drawn inside its viewBox, scaled uniformly (or stretched when
/// `stretch` is set, like `preserveAspectRatio="none"`).
struct ViewBoxShape: Shape {
    let path: Path
    let viewBox: CGRect
    var stretch = false

    func path(in rect: CGRect) -> Path {
        let scaleX = rect.width / viewBox.width
        let scaleY = rect.height / viewBox.height
        let sx = stretch ? scaleX : min(scaleX, scaleY)
        let sy = stretch ? scaleY : sx
        let offsetX = rect.minX + (rect.width - viewBox.width * sx) / 2
        let offsetY = rect.minY + (rect.height - viewBox.height * sy) / 2
        let transform = CGAffineTransform(translationX: -viewBox.minX, y: -viewBox.minY)
            .concatenating(CGAffineTransform(scaleX: sx, y: sy))
            .concatenating(CGAffineTransform(translationX: offsetX, y: offsetY))
        return path.applying(transform)
    }
}

// MARK: - Doodle icons (24px grid, 2px round strokes, current color)

enum Doodle {
    case copy, check, share, refresh, arrow, cross

    fileprivate static let paths: [Doodle: Path] = [
        .copy: SVGPath.parse("M8.6 8.4 C 12.4 8.2, 16.3 8.3, 20 8.1 L 20.2 20 C 16.3 20.3, 12.5 20.1, 8.7 20.2 Z M15.5 5.6 L 15.4 3.9 C 11.6 3.7, 7.8 3.9, 4 3.8 L 3.9 15.6 L 5.8 15.7"),
        .check: SVGPath.parse("M4.4 12.9 C 6.5 14.7, 8.3 16.5, 9.9 18.5 C 12.8 13.7, 16.1 9.2, 19.8 5.2"),
        .share: SVGPath.parse("M3 11.4 C 9 8.8, 14.9 6.2, 21 3.4 C 19.6 9.3, 18.2 15.1, 16.9 20.9 C 14.6 18.9, 12.4 17, 10.1 15 Z M10.1 15 C 13.6 11.5, 17.2 7.4, 21 3.4 M10.1 15 L 10 20.6 L 12.9 17.5"),
        .refresh: SVGPath.parse("M19.3 12.5 C 19.1 16.8, 15.7 20.1, 11.6 20 C 7.4 19.9, 4.2 16.4, 4.4 12.2 C 4.6 8, 8 4.6, 12.2 4.7 C 14.6 4.8, 16.6 5.9, 18 7.6 M18.7 3.3 C 18.6 4.8, 18.4 6.3, 18.2 7.8 C 16.8 7.7, 15.3 7.5, 13.9 7.4"),
        .arrow: SVGPath.parse("M3.5 12.3 C 9 11.7, 14.5 12.1, 19.8 11.9 M14.6 6.8 C 16.4 8.6, 18.2 10.2, 20.2 11.9 C 18.3 13.7, 16.5 15.4, 14.8 17.2"),
        .cross: SVGPath.parse("M5.8 5.6 C 10.1 10, 14.1 14.2, 18.5 18.7 M18.3 5.4 C 14 9.8, 10 14.2, 5.6 18.5"),
    ]
}

/// The check doodle drawn on with the pen (already drawn under reduced motion).
struct DrawnCheck: View {
    var size: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        ViewBoxShape(path: Doodle.paths[.check] ?? Path(), viewBox: CGRect(x: 0, y: 0, width: 24, height: 24))
            .trim(from: 0, to: progress)
            .stroke(style: StrokeStyle(lineWidth: 2 * size / 24 * 1.1, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            .onAppear {
                if reduceMotion {
                    progress = 1
                } else {
                    withAnimation(.easeOut(duration: 0.45)) { progress = 1 }
                }
            }
    }
}

struct DoodleIcon: View {
    let doodle: Doodle
    var size: CGFloat = 18

    var body: some View {
        ViewBoxShape(path: Doodle.paths[doodle] ?? Path(), viewBox: CGRect(x: 0, y: 0, width: 24, height: 24))
            .stroke(style: StrokeStyle(lineWidth: 2 * size / 24 * 1.1, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Sketch boxes

/// CSS-style elliptical corner radii (`rx ry` per corner, clamped the way a
/// browser clamps `border-radius`), which is what makes the landing's boxes
/// bow and wander instead of reading as rectangles.
struct SketchShape: InsettableShape {
    var corners: [CGSize]
    var insetAmount: CGFloat = 0

    static let a = SketchShape(corners: [CGSize(width: 255, height: 14), CGSize(width: 14, height: 225), CGSize(width: 225, height: 14), CGSize(width: 14, height: 255)])
    static let aEcho = SketchShape(corners: [CGSize(width: 14, height: 255), CGSize(width: 225, height: 14), CGSize(width: 14, height: 225), CGSize(width: 255, height: 14)])
    static let b = SketchShape(corners: [CGSize(width: 14, height: 200), CGSize(width: 240, height: 18), CGSize(width: 18, height: 240), CGSize(width: 200, height: 14)])
    static let bEcho = SketchShape(corners: [CGSize(width: 230, height: 14), CGSize(width: 16, height: 210), CGSize(width: 210, height: 16), CGSize(width: 14, height: 230)])

    func inset(by amount: CGFloat) -> SketchShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 0, r.height > 0 else { return Path() }
        let tl = corners[0], tr = corners[1], br = corners[2], bl = corners[3]
        var factor: CGFloat = 1
        for (sum, length) in [(tl.width + tr.width, r.width), (bl.width + br.width, r.width),
                              (tl.height + bl.height, r.height), (tr.height + br.height, r.height)] where sum > length {
            factor = min(factor, length / sum)
        }
        func scaled(_ size: CGSize) -> CGSize { CGSize(width: size.width * factor, height: size.height * factor) }
        let a = scaled(tl), b = scaled(tr), c = scaled(br), d = scaled(bl)
        let k: CGFloat = 0.5523

        var path = Path()
        path.move(to: CGPoint(x: r.minX + a.width, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - b.width, y: r.minY))
        path.addCurve(to: CGPoint(x: r.maxX, y: r.minY + b.height),
                      control1: CGPoint(x: r.maxX - b.width + k * b.width, y: r.minY),
                      control2: CGPoint(x: r.maxX, y: r.minY + b.height - k * b.height))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c.height))
        path.addCurve(to: CGPoint(x: r.maxX - c.width, y: r.maxY),
                      control1: CGPoint(x: r.maxX, y: r.maxY - c.height + k * c.height),
                      control2: CGPoint(x: r.maxX - c.width + k * c.width, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX + d.width, y: r.maxY))
        path.addCurve(to: CGPoint(x: r.minX, y: r.maxY - d.height),
                      control1: CGPoint(x: r.minX + d.width - k * d.width, y: r.maxY),
                      control2: CGPoint(x: r.minX, y: r.maxY - d.height + k * d.height))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + a.height))
        path.addCurve(to: CGPoint(x: r.minX + a.width, y: r.minY),
                      control1: CGPoint(x: r.minX, y: r.minY + a.height - k * a.height),
                      control2: CGPoint(x: r.minX + a.width - k * a.width, y: r.minY))
        path.closeSubpath()
        return path
    }
}

enum SketchVariant {
    case a, b

    var shape: SketchShape { self == .a ? .a : .b }
    var echo: SketchShape { self == .a ? .aEcho : .bEcho }
}

/// Where the second pen line sits relative to the box (landing: resting,
/// lifted on hover, tucked in when pressed).
enum EchoOffset {
    case rest, lifted, pressed

    var insets: EdgeInsets {
        switch self {
        case .rest: return EdgeInsets(top: 3, leading: 3, bottom: -6, trailing: -5)
        case .lifted: return EdgeInsets(top: 5, leading: 5, bottom: -9, trailing: -8)
        case .pressed: return EdgeInsets(top: 1, leading: 1, bottom: -3, trailing: -2)
        }
    }
}

private struct SketchBox: ViewModifier {
    var fill: Color
    var variant: SketchVariant
    var echo: EchoOffset?
    var lineWidth: CGFloat

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                variant.shape.fill(fill)
                if let echo {
                    variant.echo
                        .stroke(Notebook.ink, lineWidth: 1.5)
                        .padding(echo.insets)
                }
                variant.shape.strokeBorder(Notebook.ink, lineWidth: lineWidth)
            }
        }
    }
}

extension View {
    /// A box drawn in marker: wobbly outline, white sheet fill, and (unless
    /// `echo` is nil, for small controls) the second offset pen stroke.
    func sketchBox(fill: Color = Notebook.sheet, variant: SketchVariant = .a, echo: EchoOffset? = .rest, lineWidth: CGFloat = 2.5) -> some View {
        modifier(SketchBox(fill: fill, variant: variant, echo: echo, lineWidth: lineWidth))
    }
}

// MARK: - Highlighter swipe and swoosh

struct HighlighterSwipe: Shape {
    private static let swipe = SVGPath.parse("M4 10 C 50 4, 100 8, 150 5 S 190 7, 197 9 L 195 31 C 140 35, 100 32, 60 35 S 18 32, 5 33 C 2 25, 6 17, 4 10 Z")

    func path(in rect: CGRect) -> Path {
        ViewBoxShape(path: Self.swipe, viewBox: CGRect(x: 0, y: 0, width: 200, height: 40), stretch: true).path(in: rect)
    }
}

private struct Swoosh: Shape {
    private static let line = SVGPath.parse("M3 8 C 50 3, 120 2, 197 5")

    func path(in rect: CGRect) -> Path {
        ViewBoxShape(path: Self.line, viewBox: CGRect(x: 0, y: 0, width: 200, height: 12), stretch: true).path(in: rect)
    }
}

extension View {
    /// A marker swipe behind the lower ~70% of the text (text stays ink).
    func highlighter(_ color: Color, isOn: Bool = true) -> some View {
        padding(.horizontal, 4)
            .background {
                GeometryReader { geo in
                    HighlighterSwipe()
                        .fill(isOn ? color : Color.clear)
                        .frame(width: geo.size.width, height: geo.size.height * 0.72)
                        .offset(y: geo.size.height * 0.22)
                }
            }
    }

    /// The teal underline stroke used under the wordmark and headings.
    func swoosh(_ color: Color = Notebook.teal) -> some View {
        padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Swoosh()
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(height: 7)
            }
    }
}

// MARK: - Rules

struct DashedRule: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: geo.size.width, y: 1))
            }
            .stroke(Notebook.ink.opacity(0.25), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 6]))
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

/// A pen line that wobbles slightly along its length.
struct WavyRule: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        let wavelength: CGFloat = 46
        path.move(to: CGPoint(x: rect.minX, y: midY))
        var x = rect.minX
        var up = true
        while x < rect.maxX {
            let next = min(x + wavelength / 2, rect.maxX)
            path.addQuadCurve(to: CGPoint(x: next, y: midY),
                              control: CGPoint(x: (x + next) / 2, y: midY + (up ? -1.6 : 1.6)))
            up.toggle()
            x = next
        }
        return path
    }
}

// MARK: - Paper

struct NotebookPaper: View {
    var showsMargin = true

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Notebook.paper))
            var grid = Path()
            var x = Notebook.cell - 0.5
            while x < size.width {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                x += Notebook.cell
            }
            var y = Notebook.cell - 0.5
            while y < size.height {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                y += Notebook.cell
            }
            context.stroke(grid, with: .color(Notebook.grid), lineWidth: 1)
            if showsMargin {
                let top = Notebook.cell * 2 - 0.5
                context.fill(Path(CGRect(x: Notebook.marginX, y: top, width: 2, height: max(0, size.height - top))),
                             with: .color(Notebook.margin))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Live dot

struct LiveDot: View {
    var body: some View {
        Circle()
            .fill(Notebook.teal)
            .overlay(Circle().strokeBorder(Notebook.ink, lineWidth: 2))
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }
}

// MARK: - Buttons

enum MarkerButtonKind {
    /// Yellow fill: the one recommended action in a panel.
    case primary
    /// White sheet with the same drawn outline.
    case secondary
    /// Single-stroke, smaller label (New address, End session, Relaunch).
    case small
}

struct MarkerButtonStyle: ButtonStyle {
    var kind: MarkerButtonKind
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        MarkerButtonBody(configuration: configuration, kind: kind, fullWidth: fullWidth)
    }
}

private struct MarkerButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: MarkerButtonKind
    let fullWidth: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        let pressed = configuration.isPressed
        let lifted = isHovering && !pressed && isEnabled
        let small = kind == .small

        configuration.label
            .font(small ? .marker(13.5, .semibold) : .marker(16, .bold))
            .foregroundColor(Notebook.ink)
            .lineLimit(1)
            .padding(.horizontal, small ? 12 : 20)
            .padding(.vertical, small ? 6 : 11)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .sketchBox(
                fill: kind == .primary ? Notebook.yellow : Notebook.sheet,
                variant: kind == .secondary ? .b : .a,
                echo: small ? nil : (pressed ? .pressed : lifted ? .lifted : .rest),
                lineWidth: small ? 2 : 2.5
            )
            .offset(x: pressed ? 2 : lifted ? -1 : 0, y: pressed ? 2 : lifted ? -2 : 0)
            .rotationEffect(.degrees(lifted && !small ? -0.6 : 0))
            .opacity(isEnabled ? 1 : 0.4)
            .dashedFocus(isFocused)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: pressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: lifted)
    }
}

extension ButtonStyle where Self == MarkerButtonStyle {
    static func marker(_ kind: MarkerButtonKind, fullWidth: Bool = false) -> MarkerButtonStyle {
        MarkerButtonStyle(kind: kind, fullWidth: fullWidth)
    }
}

// MARK: - Focus

extension View {
    /// The landing's keyboard focus mark: a dashed deep-teal outline 5pt out.
    func dashedFocus(_ isFocused: Bool) -> some View {
        overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Notebook.tealInk, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                    .padding(-7)
                    .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Connection address

/// Wraps its children like words, line by line (macOS 13 `Layout`).
private struct FlowLayout: Layout {
    var spacing: CGFloat = 0
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// A connection address in JetBrains Mono on a teal highlighter swipe. Long
/// addresses wrap at their hyphens, and every line gets its own swipe.
struct AddressText: View {
    let address: String
    var size: CGFloat = 19

    private var segments: [String] {
        var parts: [String] = []
        var current = ""
        for character in address {
            current.append(character)
            if character == "-" || character == "." {
                parts.append(current)
                current = ""
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    var body: some View {
        FlowLayout(spacing: -8, lineSpacing: 6) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                Text(segment)
                    .font(.address(size))
                    .foregroundColor(Notebook.ink)
                    .highlighter(Notebook.teal)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(address)
    }
}
