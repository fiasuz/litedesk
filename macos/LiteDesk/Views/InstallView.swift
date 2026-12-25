import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// First-run screen shown when LiteDesk was opened outside Applications:
/// the app icon is dragged onto the Applications folder, like a disk image
/// window. Return does the same; closing the window skips it.
struct InstallView: View {
    @EnvironmentObject private var loc: LocalizationManager
    @State private var phase: Phase = .ready
    @State private var isTargeted = false

    enum Phase: Equatable {
        case ready, moving, done, failed
    }

    private var canMove: Bool { phase == .ready || phase == .failed }

    var body: some View {
        ZStack(alignment: .topLeading) {
            NotebookPaper()

            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                diagram
                status
                    .padding(.top, 28)
                Spacer(minLength: 0)
            }
            .padding(.leading, Notebook.marginX + 28)
            .padding(.trailing, 32)
            .padding(.top, 48)
            .padding(.bottom, 30)

            Button("", action: move)
                .keyboardShortcut(.defaultAction)
                .disabled(!canMove)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .frame(minWidth: 560, minHeight: 380)
        .ignoresSafeArea()
        .preferredColorScheme(.light)
    }

    private var header: some View {
        HStack(spacing: 10) {
            MascotView(mood: mood, size: 40)
            Text("LiteDesk")
                .font(.marker(22, .extraBold))
                .swoosh()
            Spacer()
        }
    }

    private var mood: MascotMood {
        switch phase {
        case .ready: return .idle
        case .moving: return .wait
        case .done: return .happy
        case .failed: return .wow
        }
    }

    private var diagram: some View {
        HStack(spacing: 28) {
            appIcon
            InstallArrow(isMoving: phase == .moving)
                .frame(width: 104, height: 40)
            applicationsFolder
        }
    }

    private var appIcon: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 96, height: 96)
            Text("LiteDesk")
                .font(.prose(12.5))
                .foregroundStyle(Notebook.inkSoft)
        }
        .opacity(canMove ? 1 : 0.35)
        .contentShape(Rectangle())
        .onDrag {
            NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loc.t(.moveToApplicationsTitle))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { move() }
    }

    private var applicationsFolder: some View {
        VStack(spacing: 8) {
            FolderDoodle()
                .frame(width: 64, height: 58)
                .overlay(alignment: .topTrailing) {
                    if phase == .done {
                        DrawnCheck(size: 30)
                            .foregroundStyle(Notebook.tealInk)
                            .offset(x: 18, y: -12)
                    }
                }
            Text(loc.t(.applicationsFolder))
                .font(.prose(12.5))
                .foregroundStyle(Notebook.inkSoft)
        }
        .frame(width: 140, height: 128)
        .background { dropZone }
        .onDrop(of: [UTType.fileURL], isTargeted: $isTargeted) { _ in
            guard canMove else { return false }
            move()
            return true
        }
        .accessibilityElement(children: .combine)
    }

    private var dropZone: some View {
        let highlighted = isTargeted && canMove
        return ZStack {
            SketchShape.b.fill(highlighted ? Notebook.yellow : Notebook.sheet)
            SketchShape.bEcho
                .stroke(Notebook.ink, lineWidth: 1.5)
                .padding(EchoOffset.rest.insets)
            SketchShape.b.strokeBorder(
                highlighted ? Notebook.tealInk : Notebook.ink,
                style: StrokeStyle(lineWidth: 2.5, dash: highlighted ? [7, 6] : [])
            )
        }
        .animation(.easeOut(duration: 0.15), value: highlighted)
    }

    @ViewBuilder
    private var status: some View {
        HStack(spacing: 8) {
            switch phase {
            case .ready:
                EmptyView()
            case .moving:
                MarchingRing()
                Text(loc.t(.movingToApplications))
            case .done:
                MarchingRing()
                Text(loc.t(.movedRelaunching))
            case .failed:
                Text(loc.t(.moveToApplicationsFailed))
                    .foregroundStyle(Notebook.pinkInk)
            }
        }
        .font(.marker(15, .semibold))
        .foregroundStyle(Notebook.inkMute)
        .multilineTextAlignment(.center)
        .frame(minHeight: 22)
        .accessibilityElement(children: .combine)
    }

    private func move() {
        guard canMove else { return }
        phase = .moving
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try AppMover.moveToApplications() }
            }.value
            switch result {
            case .success(let destination):
                phase = .done
                try? await Task.sleep(nanoseconds: 900_000_000)
                AppRelauncher.relaunch(bundlePath: destination.path)
            case .failure:
                phase = .failed
            }
        }
    }
}

private struct FolderDoodle: View {
    private static let viewBox = CGRect(x: 0, y: 0, width: 60, height: 54)
    private static let folder = SVGPath.parse("M5 12 C 5 8, 7 7, 10 7 L 22 7 C 25 7, 26 12, 29 12 L 50 12 C 53 12, 55 14, 55 17 L 55 45 C 55 48, 53 49, 50 49 L 10 49 C 7 49, 5 47, 5 44 Z")
    private static let lip = SVGPath.parse("M5 20 L 55 19")
    private static let letter = SVGPath.parse("M23 42 L 30 26 L 37 42 M 25.5 37 L 34.5 37")

    var body: some View {
        ZStack {
            ViewBoxShape(path: Self.folder, viewBox: Self.viewBox).fill(Notebook.sheet)
            ViewBoxShape(path: Self.folder, viewBox: Self.viewBox)
                .stroke(Notebook.ink, style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))
            ViewBoxShape(path: Self.lip, viewBox: Self.viewBox)
                .stroke(Notebook.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            ViewBoxShape(path: Self.letter, viewBox: Self.viewBox)
                .stroke(Notebook.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The hand-drawn arrow between the icon and the folder; its line marches
/// while the copy runs (dashed but still under reduced motion).
private struct InstallArrow: View {
    var isMoving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let viewBox = CGRect(x: 0, y: 0, width: 104, height: 40)
    private static let line = SVGPath.parse("M6 26 C 30 6, 64 5, 92 20")
    private static let head = SVGPath.parse("M80 9 L94 21 L77 28")

    var body: some View {
        TimelineView(.animation(paused: !isMoving || reduceMotion)) { context in
            let phase = isMoving && !reduceMotion
                ? -CGFloat(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.7) / 0.7 * 14)
                : 0
            ZStack {
                ViewBoxShape(path: Self.line, viewBox: Self.viewBox)
                    .stroke(Notebook.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: isMoving ? [7, 7] : [], dashPhase: phase))
                ViewBoxShape(path: Self.head, viewBox: Self.viewBox)
                    .stroke(Notebook.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct MarchingRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let angle = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Notebook.inkMute, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(angle))
        }
        .frame(width: 15, height: 15)
        .accessibilityHidden(true)
    }
}
