import SwiftUI

// MARK: - Batch Directory Scanner Workspace

public struct BatchScanWorkspace: View {
    @Bindable public var state: AegisAppState
    @State private var searchText = ""
    @State private var isExporting = false
    @State private var exportMessage: String?

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Batch Demo Scanner")
                        .font(.title2.weight(.semibold))
                    Text("Generated sample rows and simulated inference; folder scanning is not available.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    state.startBatchScan()
                } label: {
                    Label(state.isBatchScanning ? "Generating sample…" : "Run Sample Batch", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.isBatchScanning)

                Button {
                    isExporting = true
                } label: {
                    Label("Export CSV", systemImage: "tablecells.badge.ellipsis")
                }
                .disabled(state.batchItems.isEmpty)
            }

            if state.isBatchScanning {
                ProgressView(
                    value: state.batchProgress,
                    label: { Text("Generating simulated batch results") },
                    currentValueLabel: { Text("\(Int(state.batchProgress * 100))%") }
                )
            }

            GroupBox {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 190), spacing: 24, alignment: .leading)],
                    alignment: .leading,
                    spacing: 14
                ) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PROCESSED / QUEUED").font(.caption).foregroundStyle(.secondary)
                        Text("\(state.batchSummary.processedTiles) / \(state.batchSummary.totalTiles)")
                            .font(.title2.weight(.semibold).monospacedDigit())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("BENIGN EARLY EXITS").font(.caption).foregroundStyle(.secondary)
                        Text("\(state.batchSummary.benignEarlyExits)")
                            .font(.title2.weight(.semibold).monospacedDigit())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("SIMULATED MALIGNANCIES").font(.caption).foregroundStyle(.secondary)
                        Text("\(state.batchSummary.cancerTiles)")
                            .font(.title2.weight(.semibold).monospacedDigit())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AVERAGE SIMULATED LATENCY").font(.caption).foregroundStyle(.secondary)
                        Text(String(format: "%.1f ms", state.batchSummary.averageLatencyMs))
                            .font(.title2.weight(.semibold).monospacedDigit())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("Sample batch summary", systemImage: "chart.bar")
            }

            HStack(spacing: 16) {
                Picker("Filter", selection: $state.batchFilterCategory) {
                    Text("All (\(state.batchItems.count))").tag("all")
                    Text("Malignant (\(state.batchSummary.cancerTiles))").tag("cancer")
                    Text("Early exits (\(state.batchSummary.benignEarlyExits))").tag("benign")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)

                TextField("Search sample filename or subtype", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 300)
            }

            if state.batchItems.isEmpty && !state.isBatchScanning {
                ContentUnavailableView {
                    Label("No Sample Batch", systemImage: "tablecells")
                } description: {
                    Text("Run a sample batch to generate simulated rows. No files are read or analyzed.")
                } actions: {
                    Button("Run Sample Batch", systemImage: "play.fill") {
                        state.startBatchScan()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredBatchItems.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                Table(filteredBatchItems) {
                    TableColumn("Sample file") { item in
                        Text(item.fileName).font(.body.monospaced())
                    }
                    TableColumn("P(Cancer)") { item in
                        if let probability = item.stage1CancerProbability {
                            Text(probability, format: .percent.precision(.fractionLength(1)))
                                .monospacedDigit()
                        } else {
                            Text("—")
                        }
                    }
                    TableColumn("Status") { item in
                        Text(item.status.rawValue)
                    }
                    TableColumn("OncoTree subtype") { item in
                        Text(item.topSubtype?.code ?? "Bypassed")
                    }
                    TableColumn("Simulated latency") { item in
                        if let latency = item.latencyMs {
                            Text(String(format: "%.1f ms", latency)).monospacedDigit()
                        } else {
                            Text("—")
                        }
                    }
                }
                .frame(minHeight: 280)
            }
        }
        .padding(24)
        .fileExporter(
            isPresented: $isExporting,
            document: BatchCSVDocument(items: state.batchItems),
            contentType: .commaSeparatedText,
            defaultFilename: "aegis-batch-sample"
        ) { result in
            switch result {
            case .success(let url):
                exportMessage = "CSV saved to \(url.lastPathComponent)."
            case .failure(let error):
                exportMessage = "CSV export failed: \(error.localizedDescription)"
            }
        }
        .alert(
            "CSV Export",
            isPresented: Binding(
                get: { exportMessage != nil },
                set: { if !$0 { exportMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { exportMessage = nil }
        } message: {
            Text(exportMessage ?? "")
        }
    }

    private var filteredBatchItems: [BatchScanItem] {
        state.batchItems.filter { item in
            let matchesCategory: Bool
            switch state.batchFilterCategory {
            case "cancer":
                matchesCategory = !item.isEarlyExit && item.status == .cancerSubtyped
            case "benign":
                matchesCategory = item.isEarlyExit
            default:
                matchesCategory = true
            }

            let matchesSearch = searchText.isEmpty ||
                item.fileName.localizedCaseInsensitiveContains(searchText) ||
                (item.topSubtype?.code.localizedCaseInsensitiveContains(searchText) ?? false)
            return matchesCategory && matchesSearch
        }
    }
}
