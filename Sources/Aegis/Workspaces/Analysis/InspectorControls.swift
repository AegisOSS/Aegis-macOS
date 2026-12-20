import SwiftUI

/// A disclosure row whose entire header is clickable.
///
/// `DisclosureGroup` in a grouped `Form` often only reacts to the small
/// chevron, which makes rows feel unresponsive. This control gives the whole
/// row a button hit area while keeping the system chevron affordance.
struct InspectorDisclosure<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy(duration: 0.16)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Text(title)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint("Double-tap to \(isExpanded ? "collapse" : "expand")")

            if isExpanded {
                content()
            }
        }
        .padding(.vertical, 2)
    }
}

/// Convenience version that owns its expansion state (for disclosures that do
/// not need to persist elsewhere).
struct StatefulInspectorDisclosure<Content: View>: View {
    let title: String
    @State private var isExpanded = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        InspectorDisclosure(title: title, isExpanded: $isExpanded, content: content)
    }
}
