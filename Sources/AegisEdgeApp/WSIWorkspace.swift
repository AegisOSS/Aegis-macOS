import SwiftUI
import Charts

// MARK: - Simulated WSI Workspace

public struct WSIWorkspace: View {
    @Bindable public var state: AegisAppState
    @State private var heatmapOpacity = 0.85
    @State private var selectedWSITileID: Int?

    public var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Slide demonstration")
                            .font(.headline)
                        Label("Research demo · generated slide data; no WSI is loaded or analyzed.", systemImage: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Layer", selection: $state.wsiViewMode) {
                        Text("Heatmap").tag("heatmap")
                        Text("Subtype").tag("subtype")
                        Text("Tissue").tag("tissue")
                        Text("Composite").tag("composite")
                    }
                    .pickerStyle(.menu)
                }

                if state.isWSIScanning {
                    ProgressView(
                        value: state.wsiProgress,
                        label: { Text("Generating simulated slide map") },
                        currentValueLabel: { Text("\(Int(state.wsiProgress * 100))%") }
                    )
                } else if let wsi = state.wsiResult {
                    VSplitView {
                        Chart(wsiTiles(wsi)) { tile in
                            RectangleMark(
                                xStart: .value("Column", tile.column),
                                xEnd: .value("Column", tile.column + 1),
                                yStart: .value("Row", tile.row),
                                yEnd: .value("Row", tile.row + 1)
                            )
                            .foregroundStyle(tileColor(tile))
                            .opacity(selectedWSITileID == tile.id ? 1 : 0.82)
                        }
                        .chartXScale(domain: 0...wsi.gridDimensions.cols)
                        .chartYScale(domain: 0...wsi.gridDimensions.rows)
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .chartLegend(.hidden)
                        .accessibilityLabel("Simulated whole-slide cancer probability map")
                        .accessibilityHint("Select a tile in the adjacent table to inspect its coordinates and probability.")
                        .opacity(heatmapOpacity)
                        .frame(minHeight: 220)
                        .aspectRatio(
                            CGFloat(wsi.gridDimensions.cols) / CGFloat(wsi.gridDimensions.rows),
                            contentMode: .fit
                        )
                        .layoutPriority(1)

                        Table(wsiTiles(wsi), selection: $selectedWSITileID) {
                            TableColumn("Tile") { tile in
                                Text("R\(tile.row + 1), C\(tile.column + 1)")
                                    .monospacedDigit()
                            }
                            TableColumn("P(Cancer)") { tile in
                                Text(tile.probability, format: .percent.precision(.fractionLength(1)))
                                    .monospacedDigit()
                            }
                        }
                        .frame(minHeight: 120, idealHeight: 160, maxHeight: 230)
                    }

                    HStack {
                        Text("Opacity").fixedSize()
                        Slider(value: $heatmapOpacity, in: 0.2...1).frame(maxWidth: 140).accessibilityLabel("Map opacity")
                        Spacer()
                        Button {
                            state.runWSIScan()
                        } label: {
                            Label(state.isWSIScanning ? "Generating…" : "Regenerate", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .disabled(state.isWSIScanning)
                    }
                } else {
                    ContentUnavailableView(
                        "No Simulated Slide",
                        systemImage: "square.3.layers.3d.down.right",
                        description: Text("The WSI workspace displays a generated example map only.")
                    )
                }
            }
            .padding(20)
            .frame(minWidth: 440, idealWidth: 640)

            diagnosticForm
                .frame(minWidth: 300, idealWidth: 340)
        }
    }

    private var diagnosticForm: some View {
        Form {
            if let wsi = state.wsiResult {
                Section("Simulated sample summary") {
                    LabeledContent("Dominant subtype", value: wsi.dominantSubtype.code)
                    LabeledContent("Dominant subtype share", value: wsi.dominantSubtypeRatio.formatted(.percent.precision(.fractionLength(1))))
                    LabeledContent("Sample tumor area", value: String(format: "%.1f%%", wsi.tumorAreaPercentage))
                    LabeledContent("Sample processing time", value: String(format: "%.2f s", wsi.scanDurationSeconds))
                }
                Section("Generated tile counts") {
                    LabeledContent("Tiles", value: "\(wsi.totalTiles)")
                    LabeledContent("Tissue", value: "\(wsi.tissueTiles)")
                    LabeledContent("Glass", value: "\(wsi.backgroundGlassTiles)")
                    LabeledContent("Early exits", value: "\(wsi.earlyExitedTiles)")
                    LabeledContent("Subtype tiles", value: "\(wsi.cancerTiles)")
                }
                Section("Sample slide metadata") {
                    LabeledContent("Dimensions", value: "\(wsi.dimensions.width) × \(wsi.dimensions.height) px")
                    LabeledContent("Tile grid", value: "\(wsi.gridDimensions.rows) × \(wsi.gridDimensions.cols)")
                }
                if let tile = selectedTile(in: wsi) {
                    Section("Selected tile") {
                        LabeledContent("Coordinates", value: "Row \(tile.row + 1), column \(tile.column + 1)")
                        LabeledContent("Cancer probability", value: tile.probability.formatted(.percent.precision(.fractionLength(1))))
                        LabeledContent("Tissue", value: tile.isTissue ? "Present" : "Background glass")
                        LabeledContent("Subtype", value: tile.subtype?.code ?? "None")
                    }
                }
            } else {
                ContentUnavailableView("No Sample Map", systemImage: "chart.xyaxis.line")
            }
            Section("Research notice") {
                Text("Aegis is a research prototype and is not a certified medical diagnostic device.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func selectedTile(in wsi: WSISlideResult) -> WSITilePoint? {
        guard let selectedWSITileID else { return nil }
        return wsiTiles(wsi).first(where: { $0.id == selectedWSITileID })
    }

    private func wsiTiles(_ wsi: WSISlideResult) -> [WSITilePoint] {
        wsi.cancerHeatmapGrid.indices.flatMap { row in
            wsi.cancerHeatmapGrid[row].indices.map { column in
                WSITilePoint(
                    id: row * wsi.gridDimensions.cols + column,
                    row: row,
                    column: column,
                    probability: wsi.cancerHeatmapGrid[row][column],
                    subtype: wsi.subtypeGrid[row][column],
                    isTissue: wsi.tissueMaskGrid[row][column]
                )
            }
        }
    }

    private func tileColor(_ tile: WSITilePoint) -> Color {
        guard tile.isTissue else { return .secondary.opacity(0.25) }
        switch state.wsiViewMode {
        case "tissue":
            return .blue
        case "subtype":
            return tile.subtype?.accentColor ?? .secondary
        case "composite":
            return tile.subtype?.accentColor ?? colorForProbability(tile.probability)
        default:
            return colorForProbability(tile.probability)
        }
    }

    private func colorForProbability(_ probability: Double) -> Color {
        switch probability {
        case ..<0.15: .blue
        case ..<0.35: .cyan
        case ..<0.60: .yellow
        case ..<0.85: .orange
        default: .red
        }
    }

    private struct WSITilePoint: Identifiable {
        let id: Int
        let row: Int
        let column: Int
        let probability: Double
        let subtype: OncoTreeSubtype?
        let isTissue: Bool
    }
}
