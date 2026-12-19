import SwiftUI
import AppKit
import Charts

// MARK: - Single Tile Cascade Analysis Workspace

public struct SingleTileWorkspace: View {
    @Bindable public var state: AegisAppState
    @State private var canvasTab = "histology"
    @State private var showingReportModal = false
    @State private var reportCopyMessage: String?

    public var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 16) {
                workspaceControls

                if state.isScanning {
                    ProgressView("Generating simulated sample results…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let result = state.singleTileResult {
                    switch canvasTab {
                    case "stain":
                        stainDemo(result: result)
                    case "saliency":
                        saliencyDemo
                    default:
                        sampleDetails(result: result)
                    }
                } else {
                    ContentUnavailableView(
                        "No Sample Selected",
                        systemImage: "photo",
                        description: Text("Choose a sample preset to view generated demo output. Image import is not available.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(20)
            .frame(minWidth: 320, idealWidth: 450)

            diagnosticForm
                .frame(minWidth: 360, idealWidth: 430)
        }
        .sheet(isPresented: $showingReportModal) {
            SampleReportPreviewView(
                result: state.singleTileResult,
                isPresented: $showingReportModal,
                onCopyResult: { succeeded in
                    reportCopyMessage = succeeded
                        ? "Sample report copied to the clipboard."
                        : "The sample report could not be copied."
                }
            )
        }
        .alert(
            "Report copy",
            isPresented: Binding(
                get: { reportCopyMessage != nil },
                set: { if !$0 { reportCopyMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { reportCopyMessage = nil }
        } message: {
            Text(reportCopyMessage ?? "")
        }
    }

    private var workspaceControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                samplePresetPicker
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                runSampleButton
            }
            viewPicker
                .frame(maxWidth: .infinity)
        }
    }

    private var samplePresetPicker: some View {
        Picker("Sample preset", selection: selectedPresetID) {
            ForEach(SampleTilePreset.catalog) { preset in
                Text(preset.name).tag(preset.id)
            }
        }
        .pickerStyle(.menu)
    }

    private var viewPicker: some View {
        Picker(selection: $canvasTab) {
            Text("Sample").tag("histology")
            Text("Stain demo").tag("stain")
            Text("Saliency").tag("saliency")
        } label: {
            Text("Preview")
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Preview mode")
    }

    private var runSampleButton: some View {
        Button {
            state.runSingleTileCascade()
        } label: {
            Label(state.isScanning ? "Generating…" : "Run Sample", systemImage: "play.fill")
        }
        .buttonStyle(.borderedProminent)
        .disabled(state.isScanning)
    }

    private var selectedPresetID: Binding<String> {
        Binding(
            get: { state.selectedPreset?.id ?? SampleTilePreset.catalog[0].id },
            set: { id in
                guard let preset = SampleTilePreset.catalog.first(where: { $0.id == id }) else { return }
                state.selectedPreset = preset
                state.runSingleTileCascade(preset: preset)
            }
        )
    }

    private func sampleDetails(result: SingleTileResult) -> some View {
        Form {
            Section("Simulated sample input") {
                ContentUnavailableView(
                    "Sample image preview unavailable",
                    systemImage: "photo",
                    description: Text("This research demo generates synthetic model output for \(result.fileName); it does not display or analyze image pixels.")
                )
                LabeledContent("Sample file", value: result.fileName)
                LabeledContent("Sample label", value: result.sampleTag ?? "Demonstration sample")
            }
            Section("Research notice") {
                Text("Aegis is a research prototype and is not a certified medical diagnostic device.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func stainDemo(result: SingleTileResult) -> some View {
        Form {
            Section("Simulated stain normalization") {
                Picker("Mode", selection: $state.stainMode) {
                    ForEach(StainNormalizationMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                ContentUnavailableView(
                    "Image comparison unavailable",
                    systemImage: "slider.horizontal.2.square",
                    description: Text("Stain transformations are not applied to image pixels in this demo.")
                )
                LabeledContent("Selected mode", value: state.stainMode.rawValue)
                LabeledContent("Sample input", value: result.fileName)
            }
        }
        .formStyle(.grouped)
    }

    private var saliencyDemo: some View {
        ContentUnavailableView(
            "Saliency map unavailable",
            systemImage: "waveform.path.ecg",
            description: Text("This demo does not calculate Grad-CAM or other image-derived saliency output.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var diagnosticForm: some View {
        Form {
            Section("Research demo") {
                Label("Simulated sample output", systemImage: "sparkles")
                    .foregroundStyle(.orange)
                Picker("Backend metadata", selection: $state.activeBackend) {
                    ForEach(InferenceBackend.allCases) { backend in
                        Text(backend.rawValue).tag(backend)
                    }
                }
            }

            Section("Decision threshold") {
                LabeledContent(
                    "Operating threshold",
                    value: state.threshold.formatted(.percent.precision(.fractionLength(0)))
                )
                Slider(value: $state.threshold, in: 0.05...0.90, step: 0.05)
                    .accessibilityLabel("Decision threshold")
                    .disabled(state.highRecallMode)
                HStack {
                    Button("Recall · 15%") {
                        state.highRecallMode = true
                    }
                    Button("Balanced · 50%") {
                        state.highRecallMode = false
                        state.threshold = 0.50
                    }
                    Button("Specificity · 70%") {
                        state.highRecallMode = false
                        state.threshold = 0.70
                    }
                }
            }

            if let result = state.singleTileResult {
                Section("Stage 1 · simulated binary result") {
                    VStack(alignment: .leading, spacing: 16) {
                        Gauge(value: result.stage1CancerProbability, in: 0...1) {
                            Text("Cancer")
                        } currentValueLabel: {
                            Text(result.stage1CancerProbability, format: .percent.precision(.fractionLength(1)))
                                .font(.title3.weight(.semibold).monospacedDigit())
                        }
                        .gaugeStyle(.linearCapacity)
                        .tint(result.wasEarlyExited ? .green : .orange)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Stage 1 cancer probability")
                        .accessibilityValue(
                            "\(Int(result.stage1CancerProbability * 100)) percent; \(result.wasEarlyExited ? "Non-cancerous early exit" : "Malignancy detected")"
                        )

                        VStack(alignment: .leading, spacing: 10) {
                            Label(
                                result.wasEarlyExited ? "Below decision threshold" : "Above decision threshold",
                                systemImage: result.wasEarlyExited ? "checkmark.circle" : "exclamationmark.triangle"
                            )
                            .font(.headline)
                            .foregroundStyle(result.wasEarlyExited ? .green : .orange)
                            LabeledContent(
                                "Probability",
                                value: result.stage1CancerProbability.formatted(.percent.precision(.fractionLength(1)))
                            )
                            LabeledContent(
                                "Threshold",
                                value: result.thresholdUsed.formatted(.percent.precision(.fractionLength(0)))
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Section("Stage 2 · simulated subtype result") {
                    if let subtype = result.topSubtype,
                       let confidence = result.topSubtypeConfidence {
                        LabeledContent("OncoTree subtype", value: "\(subtype.code) · \(subtype.fullName)")
                        LabeledContent("Confidence", value: confidence.formatted(.percent.precision(.fractionLength(1))))
                        SubtypeProbabilityChart(probabilities: Dictionary(uniqueKeysWithValues:
                            OncoTreeSubtype.allCases.map { ($0.code, result.subtypeProbabilities[$0] ?? 0) }
                        ))
                    } else {
                        LabeledContent("OncoTree subtype", value: "Skipped after early exit")
                    }
                }

                Section("Simulated latency") {
                    LabeledContent("Stage 1", value: String(format: "%.1f ms", result.stage1LatencyMs))
                    LabeledContent(
                        "Stage 2",
                        value: result.wasEarlyExited ? "Skipped" : String(format: "%.1f ms", result.stage2LatencyMs)
                    )
                    LabeledContent("Total", value: String(format: "%.1f ms", result.totalLatencyMs))
                }
            } else {
                ContentUnavailableView(
                    "No Sample Analyzed",
                    systemImage: "waveform.path.ecg",
                    description: Text("Choose a sample to see simulated Stage 1 and Stage 2 output.")
                )
            }

            Section("Sample actions") {
                Button {
                    showingReportModal = true
                } label: {
                    Label("Preview Sample Report", systemImage: "doc.text")
                }
                .disabled(state.singleTileResult == nil)


            }
        }
        .formStyle(.grouped)
    }

}

// MARK: - Sample Report Preview Sheet

private struct SampleReportPreviewView: View {
    let result: SingleTileResult?
    @Binding var isPresented: Bool
    let onCopyResult: (Bool) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Research notice") {
                    Label("SIMULATED SAMPLE · NOT FOR CLINICAL USE", systemImage: "sparkles")
                        .foregroundStyle(.orange)
                }
                if let result {
                    Section("Sample summary") {
                        LabeledContent("File", value: result.fileName)
                        LabeledContent("Generated", value: result.scannedAt.formatted())
                        LabeledContent("Stage 1 result", value: result.verdictTitle)
                        LabeledContent(
                            "Cancer probability",
                            value: result.stage1CancerProbability.formatted(.percent.precision(.fractionLength(1)))
                        )
                        LabeledContent(
                            "Threshold",
                            value: result.thresholdUsed.formatted(.percent.precision(.fractionLength(0)))
                        )
                    }
                    Section("Subtype output") {
                        LabeledContent("Subtype", value: result.topSubtype?.fullName ?? "Skipped")
                        LabeledContent(
                            "Confidence",
                            value: result.topSubtypeConfidence?.formatted(.percent.precision(.fractionLength(1))) ?? "—"
                        )
                    }
                } else {
                    ContentUnavailableView("No Sample Result", systemImage: "doc.text")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Sample Diagnostic Summary")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { isPresented = false }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copyReportText()
                    } label: {
                        Label("Copy Sample Text", systemImage: "doc.on.doc")
                    }
                    .disabled(result == nil)
                }
            }
        }
        .frame(minWidth: 540, minHeight: 480)
    }

    private func copyReportText() {
        guard let result else {
            onCopyResult(false)
            return
        }
        let text = """
        AEGIS RESEARCH DEMO SAMPLE SUMMARY
        Sample: \(result.fileName)
        Result: \(result.verdictTitle)
        Cancer probability: \(String(format: "%.1f%%", result.stage1CancerProbability * 100))
        Subtype: \(result.topSubtype?.fullName ?? "N/A")
        Simulated latency: \(String(format: "%.1f ms", result.totalLatencyMs))
        Not for clinical use.
        """
        NSPasteboard.general.clearContents()
        onCopyResult(NSPasteboard.general.setString(text, forType: .string))
    }
}
