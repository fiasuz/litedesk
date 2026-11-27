import SwiftUI
import AppKit

/// Active session: a sheet-white strip with live ping/FPS/duration and End
/// session, the remote surface, and the monitoring sidebar on notebook paper.
struct ViewerRemoteView: View {
    @ObservedObject var session: ViewerSession
    @EnvironmentObject var loc: LocalizationManager
    let onDisconnect: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                RemoteSurfaceRepresentable(session: session)
                    .background(Color.black)
            }
            monitoringSidebar
        }
    }

    private var header: some View {
        HStack(spacing: 20) {
            HStack(spacing: 10) {
                LiveDot()
                if session.connectedHost.isEmpty {
                    Text(loc.t(.connectedBadge))
                        .font(.marker(15, .bold))
                } else {
                    Text(session.connectedHost)
                        .font(.address(13.5))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 12)

            HStack(spacing: 18) {
                MetricText(label: loc.t(.pingLabel), value: session.pingMs.map { String(format: "%.0f ms", $0) } ?? "—")
                MetricText(label: loc.t(.fpsLabel), value: String(format: "%.0f", session.incomingFps))
                TimelineView(.periodic(from: session.connectedAt ?? Date(), by: 1)) { context in
                    MetricText(label: loc.t(.timeLabel), value: Self.elapsed(since: session.connectedAt, now: context.date))
                }
            }

            Button(action: onDisconnect) {
                HStack(spacing: 6) {
                    DoodleIcon(doodle: .cross, size: 14)
                    Text(loc.t(.sessionEndButton))
                }
                .foregroundColor(Notebook.pinkInk)
            }
            .buttonStyle(.marker(.small))
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
        .background(Notebook.sheet)
        .overlay(alignment: .bottom) {
            WavyRule()
                .stroke(Notebook.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(height: 4)
                .offset(y: 2)
        }
        .zIndex(1)
    }

    private static func elapsed(since start: Date?, now: Date) -> String {
        guard let start else { return "00:00:00" }
        let total = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }

    private var monitoringSidebar: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(loc.t(.monitoringTitle))
                .font(.marker(19, .extraBold))
                .swoosh()

            metricGraph(
                title: loc.t(.pingLabel),
                value: session.pingMs.map { String(format: "%.0f ms", $0) } ?? "—",
                history: session.pingHistory,
                color: Notebook.ink,
                variant: .a
            )
            metricGraph(
                title: loc.t(.fpsLabel),
                value: String(format: "%.0f", session.incomingFps),
                history: session.fpsHistory,
                color: Notebook.tealInk,
                variant: .b
            )

            DashedRule()

            VStack(spacing: 10) {
                statRow(loc.t(.fpsLabel), String(format: "%.0f", session.incomingFps))
                statRow(loc.t(.trafficLabel), String(format: "%.2f Mb/s", session.incomingKbps / 1000))
            }

            Spacer()
        }
        .padding(20)
        .frame(width: 260)
        .background(NotebookPaper(showsMargin: false))
        .overlay(alignment: .leading) {
            Rectangle().fill(Notebook.ink).frame(width: 2.5).ignoresSafeArea()
        }
    }

    private func metricGraph(title: String, value: String, history: [Double], color: Color, variant: SketchVariant) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.marker(14, .semibold))
                    .foregroundColor(Notebook.inkMute)
                Spacer()
                Text(value)
                    .font(.prose(16, .semibold))
                    .monospacedDigit()
            }
            SparklineView(values: history, color: color)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(height: 60)
                .sketchBox(variant: variant, echo: nil, lineWidth: 2)
        }
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.prose(13))
                .foregroundColor(Notebook.inkMute)
            Spacer()
            Text(value)
                .font(.prose(13, .semibold))
                .monospacedDigit()
        }
    }
}

/// Simple normalized line chart over the last ~60 one-second samples, drawn
/// as a round-capped marker stroke.
private struct SparklineView: View {
    let values: [Double]
    var color: Color = Notebook.ink

    var body: some View {
        GeometryReader { geo in
            Path { path in
                guard values.count > 1 else { return }
                let maxV = max(values.max() ?? 1, 1)
                let minV = min(values.min() ?? 0, maxV - 1)
                let range = max(maxV - minV, 1)
                let stepX = geo.size.width / CGFloat(values.count - 1)
                for (index, value) in values.enumerated() {
                    let x = CGFloat(index) * stepX
                    let normalized = (value - minV) / range
                    let y = geo.size.height * (1 - CGFloat(normalized))
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
    }
}


/// Bridges the AppKit RemoteSurfaceView (frame rendering + raw mouse capture)
/// into SwiftUI. Frames and mouse events flow through direct closures/delegate
/// calls, not @Published, to avoid SwiftUI re-render overhead at ~8fps.
struct RemoteSurfaceRepresentable: NSViewRepresentable {
    @ObservedObject var session: ViewerSession

    func makeNSView(context: Context) -> RemoteSurfaceView {
        let view = RemoteSurfaceView()
        view.delegate = context.coordinator
        session.onFrame = { [weak view] data in
            DispatchQueue.main.async {
                view?.present(frameData: data)
            }
        }
        return view
    }

    func updateNSView(_ nsView: RemoteSurfaceView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    final class Coordinator: RemoteSurfaceViewDelegate {
        private let session: ViewerSession

        init(session: ViewerSession) {
            self.session = session
        }

        func remoteSurfaceViewDidMoveMouse(x: Double, y: Double) {
            session.sendMouseMove(x: x, y: y)
        }

        func remoteSurfaceViewDidPressMouse(x: Double, y: Double, button: String) {
            session.sendMouseDown(x: x, y: y, button: button)
        }

        func remoteSurfaceViewDidReleaseMouse(button: String) {
            session.sendMouseUp(button: button)
        }

        func remoteSurfaceViewDidScroll(dx: Double, dy: Double) {
            session.sendMouseScroll(dx: dx, dy: dy)
        }

        func remoteSurfaceViewDidPressKey(code: String) {
            session.sendKeyDown(code: code)
        }

        func remoteSurfaceViewDidReleaseKey(code: String) {
            session.sendKeyUp(code: code)
        }
    }
}
