import SwiftUI

// MARK: - Edge Runtime & Quantization Diagnostics

public struct RuntimeBenchmarkView: View {
    @Bindable public var state: AegisAppState
    @State private var isBenchmarking = false
    @State private var stage1ProbeMs = 13.8
    @State private var stage2ProbeMs = 20.9

    public var body: some View {
        Form {
            Section("Research demo runtime") {
                Picker("Demo backend profile", selection: $state.activeBackend) {
                    ForEach(InferenceBackend.allCases) { backend in
                        Text(backend.rawValue).tag(backend)
                    }
                }
                LabeledContent("Execution", value: "Simulated · no model is loaded")
                LabeledContent("Profile details", value: state.activeBackend.statusSummary)
            }

            Section("Stage 1 model validation metadata") {
                LabeledContent("Backbone", value: "EfficientNet-B0")
                LabeledContent("Parameters", value: "4,008,829 (4.01M)")
                LabeledContent("Quantization", value: "Signed QInt8 (MatMul + Gemm)")
                LabeledContent("FP32 / INT8 size", value: "16.1 MB / 15.7 MB")
                LabeledContent("Recorded max divergence", value: "0.0018 (pass ≤ 0.05)")
            }

            Section("Stage 2 model validation metadata") {
                LabeledContent("Backbone", value: "ResNet-50")
                LabeledContent("Parameters", value: "23,526,473 (23.53M)")
                LabeledContent("Quantization", value: "Signed QInt8 (Linear Head)")
                LabeledContent("FP32 / INT8 size", value: "94.2 MB / 22.7 MB")
                LabeledContent("Recorded max divergence", value: "0.0028 (pass ≤ 0.05)")
            }

            Section("Simulated latency illustration") {
                LabeledContent("Stage 1", value: String(format: "%.1f ms", stage1ProbeMs))
                LabeledContent("Stage 2", value: String(format: "%.1f ms", stage2ProbeMs))
                LabeledContent("Combined", value: String(format: "%.1f ms", stage1ProbeMs + stage2ProbeMs))
                Button {
                    runLatencyProbe()
                } label: {
                    Label(
                        isBenchmarking ? "Generating sample values…" : "Generate simulated sample values",
                        systemImage: "play.fill"
                    )
                }
                .disabled(isBenchmarking)
            }
        }
        .formStyle(.grouped)
    }

    private func runLatencyProbe() {
        guard !isBenchmarking else { return }
        isBenchmarking = true

        Task {
            try? await Task.sleep(for: .milliseconds(800))
            stage1ProbeMs = Double.random(in: 13.2...14.6)
            stage2ProbeMs = Double.random(in: 19.8...21.5)
            isBenchmarking = false
        }
    }
}
