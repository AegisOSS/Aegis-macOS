import SwiftUI

struct ImageCanvas: View {
    let image: NSImage
    @State private var zoom = 1.0
    @GestureState private var magnification = 1.0

    private func bounded(_ value: CGFloat) -> CGFloat { min(12, max(1, value)) }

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
            }
            Divider()
            HStack(spacing: 12) {
                if let pixels = image.representations.first {
                    Text("\(pixels.pixelsWide) × \(pixels.pixelsHigh) px")
                        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer()
                Button("Zoom out", systemImage: "minus.magnifyingglass") { zoom = bounded(zoom / 1.5) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(zoom <= 1).help("Zoom out")
                Button(zoom == 1 ? "Fit" : String(format: "%.1f×", zoom)) { zoom = 1 }
                    .keyboardShortcut("0", modifiers: .command)
                    .frame(width: 38).help("Fit image to window")
                Button("Zoom in", systemImage: "plus.magnifyingglass") { zoom = bounded(zoom * 1.5) }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(zoom >= 12).help("Zoom in")
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless).monospacedDigit()
            .padding(.horizontal, 16).padding(.vertical, 9)
        }
    }
}
