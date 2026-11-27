import SwiftUI

struct RootView: View {
    var body: some View {
        HomeView()
            .frame(minWidth: 760, minHeight: 560)
            .background(NotebookPaper().ignoresSafeArea())
            .foregroundColor(Notebook.ink)
            .tint(Notebook.tealInk)
            .modifier(SystemFocusRingOff())
    }
}

/// Buttons and the address field draw the landing's dashed focus mark
/// themselves, so the system focus ring is switched off where possible.
private struct SystemFocusRingOff: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.focusEffectDisabled()
        } else {
            content
        }
    }
}

/// Title + one-line explanation at the top of each work panel.
struct PanelTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.marker(21, .extraBold))
                .foregroundColor(Notebook.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.prose(13.5))
                .foregroundColor(Notebook.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Marker label above a value or input.
struct FieldLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.marker(14, .semibold))
            .foregroundColor(Notebook.inkMute)
    }
}
