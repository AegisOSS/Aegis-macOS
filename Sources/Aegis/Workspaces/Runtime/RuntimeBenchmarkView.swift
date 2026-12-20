import AppKit
import SwiftUI

// MARK: - Real runtime and model diagnostics

/// Shows the configured Python runtime and the actual artifacts a check loaded.
/// Nothing here is simulated: values come from the worker's preflight probe.
struct RuntimeBenchmarkView: View {
    @Bindable var job: AnalysisJobController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                configuration
                if job.preflightRunning || job.preflightOK != nil || !job.preflightChecks.isEmpty {
                    checks
                    if !job.preflightModels.isEmpty { models }
                    if !job.preflightTimings.isEmpty { timings }
                } else {
                    unchecked
                }
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Runtime")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Runtime & models").font(.title2.bold())
                Text("Validate the Python environment and the model files this Mac will load.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if job.preflightRunning {
                ProgressView().controlSize(.small)
            }
            Button("Check Runtime and Models", systemImage: "checkmark.seal") { job.preflight() }
                .buttonStyle(.borderedProminent)
                .disabled(job.isRunning || job.preflightRunning)
        }
    }

    private var configuration: some View {
        card("Configuration", symbol: "slider.horizontal.3") {
            runtimeRow("Project", job.project, monospaced: true)
            Divider()
            runtimeRow("Python", job.python, monospaced: true)
            Divider()
            runtimeRow("Backend", job.backendTitle)
            Divider()
            runtimeRow(job.profilePath.isEmpty ? "Threshold" : "Operating profile",
                       job.profilePath.isEmpty ? job.threshold.formatted(.percent.precision(.fractionLength(1))) : job.profileName)
            Divider()
            runtimeRow("Stain normalization", job.stainMethod == "none" ? "None" : job.stainMethod.capitalized)
            if !job.stage1Bundle.isEmpty || !job.stage2Bundle.isEmpty {
                Divider()
                runtimeRow("Custom bundles", [job.stage1Bundle, job.stage2Bundle].filter { !$0.isEmpty }.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", "))
            }
        }
    }

    private var checks: some View {
        card("Checks", symbol: "checklist") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                statusIcon
                Text(statusTitle).font(.headline)
                Spacer()
                Button("Copy Report", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(job.preflightReport, forType: .string)
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Copy the runtime report")
            }
            ForEach(job.preflightChecks) { check in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: check.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(check.ok ? Color.green : Color.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(check.name).fontWeight(.medium)
                        Text(check.detail).font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var models: some View {
        card("Loaded model artifacts", symbol: "cpu") {
            ForEach(job.preflightModels.keys.sorted(), id: \.self) { key in
                if let model = job.preflightModels[key] {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(key.capitalized).font(.headline)
                            if let backend = model.backend {
                                Text(backend.uppercased()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(URL(fileURLWithPath: model.path ?? "").lastPathComponent)
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        fingerprint("SHA-256", model.sha256)
                        fingerprint("Metadata", model.metadata_sha256)
                        fingerprint("Encoder", model.encoder_sha256)
                        if let path = model.path {
                            Text(path).font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.tertiary).textSelection(.enabled)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    if key != job.preflightModels.keys.sorted().last { Divider() }
                }
            }
        }
    }

    private var timings: some View {
        card("Measured probe", symbol: "stopwatch") {
            HStack(spacing: 10) {
                ForEach(job.preflightTimings.keys.sorted(), id: \.self) { key in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(key.replacingOccurrences(of: "stage", with: "Stage "))
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(job.preflightTimings[key] ?? 0, format: .number.precision(.fractionLength(1)))
                                .font(.title3.weight(.semibold)).monospacedDigit()
                            Text("ms").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            Text("Cold single inference from the last check. Not a throughput benchmark.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var unchecked: some View {
        card("Not checked yet", symbol: "questionmark.circle") {
            Text("Run a check to load both stages, verify the configured models, and measure one probe inference.")
                .foregroundStyle(.secondary)
            if !job.preflightReport.isEmpty {
                Text(job.preflightReport).font(.caption).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var statusIcon: some View {
        if job.preflightRunning {
            ProgressView().controlSize(.small)
        } else if let ok = job.preflightOK {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(ok ? Color.green : Color.red)
        } else {
            Image(systemName: "circle.dashed").foregroundStyle(.secondary)
        }
    }

    private var statusTitle: String {
        if job.preflightRunning { return "Checking…" }
        switch job.preflightOK {
        case true: return "Runtime ready"
        case false: return "Runtime check failed"
        case nil: return "No report"
        }
    }

    private func fingerprint(_ title: String, _ value: String?) -> some View {
        Group {
            if let value {
                Text("\(title)  \(value)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }

    private func runtimeRow(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
                .lineLimit(2).truncationMode(.middle)
                .font(monospaced ? .system(.callout, design: .monospaced) : .callout)
        }
    }

    private func card<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }
}
