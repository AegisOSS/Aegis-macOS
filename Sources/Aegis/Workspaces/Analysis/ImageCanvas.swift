import SwiftUI

struct ImageCanvas: View {
    let image: NSImage
    var status: String? = nil
    var progress: AnalysisProgress? = nil
    var isRunning = false
    @State private var zoom = 1.0
    @GestureState private var magnification = 1.0

    private func bounded(_ value: CGFloat) -> CGFloat { min(12, max(1, value)) }

    private var pixelSize: String? {
        guard let representation = image.representations.first else { return nil }
        return "\(representation.pixelsWide) × \(representation.pixelsHigh) px"
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            GeometryReader { proxy in
                let size = image.size
                let fit = min(max(1, proxy.size.width - 32) / max(1, size.width),
                              max(1, proxy.size.height - 32) / max(1, size.height))
                let scale = fit * bounded(zoom * magnification)
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: size.width * scale, height: size.height * scale)
                        .accessibilityLabel("Tissue image preview")
                        .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                        .padding(16)
                        .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                }
                .defaultScrollAnchor(.center)
                .background(Color(nsColor: .underPageBackgroundColor))
                .simultaneousGesture(MagnifyGesture()
                    .updating($magnification) { value, state, _ in state = value.magnification }
                    .onEnded { zoom = bounded(zoom * $0.magnification) })
                .overlay(alignment: .topLeading) { statusOverlay }
                .overlay(alignment: .topTrailing) { zoomOverlay }
            }
        }
    }

    @ViewBuilder private var statusOverlay: some View {
        if pixelSize != nil || status != nil || isRunning {
            HStack(spacing: 8) {
                if isRunning {
                    if let progress, progress.total > 0 {
                        ProgressView(value: Double(progress.done), total: Double(progress.total))
                            .frame(width: 56)
                        Text("\(progress.done)/\(progress.total)").monospacedDigit()
                    } else {
                        ProgressView().controlSize(.mini)
                    }
                }
                if let pixelSize { Text(pixelSize) }
                if pixelSize != nil, status != nil { Text("·").foregroundStyle(.tertiary) }
                if let status {
                    Text(status)
                        .lineLimit(1).truncationMode(.tail)
                        .accessibilityIdentifier("analysis-status")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
            .padding(12)
            .allowsHitTesting(false)
        }
    }

    private var zoomOverlay: some View {
        HStack(spacing: 2) {
            Button("Zoom out", systemImage: "minus.magnifyingglass") { zoom = bounded(zoom / 1.5) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(zoom <= 1).help("Zoom out")
            Button(zoom == 1 ? "Fit" : String(format: "%.1f×", zoom)) { zoom = 1 }
                .keyboardShortcut("0", modifiers: .command)
                .frame(minWidth: 34)
                .help("Fit image to window")
            Button("Zoom in", systemImage: "plus.magnifyingglass") { zoom = bounded(zoom * 1.5) }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(zoom >= 12).help("Zoom in")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .controlSize(.small)
        .monospacedDigit()
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
        .padding(12)
    }
}
