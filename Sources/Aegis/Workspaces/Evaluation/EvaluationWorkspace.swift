import AppKit
import Charts
import Observation
import SwiftUI

// MARK: - Decoded worker output

struct EvaluationReport: Decodable, Sendable {
    let ok: Bool
    let threshold: Double
    let backend: String
    let stain_method: String?
    let counts: Counts
    let metrics: MetricPoint
    let roc: ROC
    let pr: PR
    let sweep: [MetricPoint]
    let subtype: SubtypeReport?
    let rows: [EvaluationRow]

    var hasBothClasses: Bool { counts.cancer > 0 && counts.benign > 0 }

    struct Counts: Decodable, Sendable {
        let files: Int; let scored: Int; let errors: Int; let cancer: Int; let benign: Int
    }

    struct MetricPoint: Decodable, Identifiable, Sendable {
        let threshold: Double
        let sensitivity: Double
        let specificity: Double
        let precision: Double
        let f1: Double
        let accuracy: Double
        let missed_cancers: Int
        let false_positives: Int
        let tp: Int; let fp: Int; let tn: Int; let fn: Int
        let roc_auc: Double?
        var id: Double { threshold }
    }

    struct ROC: Decodable, Sendable {
        let fpr: [Double]; let tpr: [Double]; let thresholds: [Double]
    }

    struct PR: Decodable, Sendable {
        let recall: [Double]; let precision: [Double]
    }

    struct SubtypeReport: Decodable, Sendable {
        let total: Int
        let correct: Int
        let per_class: [String: ClassReport]

        struct ClassReport: Decodable, Sendable {
            let total: Int
            let correct: Int
            let predicted: [String: Int]
        }
    }

    struct EvaluationRow: Decodable, Identifiable, Sendable {
        let file: String
        let name: String
        let label: Int
        let gt_subtype: String?
        let probability: Double?
        let predicted: Int?
        let subtype: String?
        let subtype_confidence: Double?
        let stage1_ms: Double?
        let stage2_ms: Double?
        let error: String?
        var id: String { file }
    }
}

// MARK: - Controller

@MainActor
@Observable
final class EvaluationController {
    var input: URL?
    var output: URL?
    var isRunning = false
    var progress: AnalysisProgress?
    var report: EvaluationReport?
    var message = "Choose a labeled image folder to evaluate."
    var log = ""
    var selectedThreshold: Double = 0.5

    private var process: Process?
    private var polling: Task<Void, Never>?

    static var root: URL {
        SavedSession.root.deletingLastPathComponent().appendingPathComponent("Evaluations")
    }

    var tunedMetrics: EvaluationReport.MetricPoint? {
        guard let report else { return nil }
        return report.sweep.min { abs($0.threshold - selectedThreshold) < abs($1.threshold - selectedThreshold) }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose Folder"
        if panel.runModal() == .OK, let url = panel.url {
            input = url
            report = nil
            output = nil
            message = "Ready to evaluate \(url.lastPathComponent)."
        }
    }

    func run(using job: AnalysisJobController) {
        guard !isRunning, !job.isRunning, let input else { return }
        let directory = Self.root.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let settings = SavedSession(
                version: 1, created: Date(), project: job.project, python: job.python,
                mode: "evaluate", backend: job.backend, threshold: job.threshold,
                stain: job.stain, stainMethod: job.stainMethod == "none" ? nil : job.stainMethod,
                input: input.path,
                stage1Bundle: job.stage1Bundle.isEmpty ? nil : job.stage1Bundle,
                stage2Bundle: job.stage2Bundle.isEmpty ? nil : job.stage2Bundle,
                profilePath: job.profilePath.isEmpty ? nil : job.profilePath,
                profileName: job.profileName.isEmpty ? nil : job.profileName)
            try JSONEncoder().encode(settings).write(to: directory.appendingPathComponent("session.json"), options: .atomic)
            guard let script = Bundle.module.url(forResource: "workstation", withExtension: "py") else {
                message = "Bundled worker is missing."
                return
            }
            let logURL = directory.appendingPathComponent("runtime.log")
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: logURL)
            let task = Process()
            task.executableURL = URL(fileURLWithPath: settings.python)
            task.currentDirectoryURL = URL(fileURLWithPath: settings.project)
            task.arguments = ["-u", script.path] + settings.workerArguments(output: directory)
            task.standardOutput = handle
            task.standardError = handle
            task.terminationHandler = { [weak self] finished in
                try? handle.close()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.process = nil
                    self.polling?.cancel()
                    self.polling = nil
                    self.isRunning = false
                    self.progress = nil
                    self.log = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
                    if finished.terminationStatus == 0,
                       let data = try? Data(contentsOf: directory.appendingPathComponent("evaluation.json")),
                       let report = try? JSONDecoder().decode(EvaluationReport.self, from: data) {
                        self.report = report
                        self.selectedThreshold = report.threshold
                        self.message = "Evaluated \(report.counts.scored) images."
                    } else {
                        self.message = "Evaluation stopped or failed. Review the runtime output."
                    }
                }
            }
            try task.run()
            process = task
            output = directory
            progress = nil
            report = nil
            log = ""
            isRunning = true
            message = "Evaluating labeled images…"
            poll(directory)
        } catch {
            message = error.localizedDescription
        }
    }

    func cancel() { process?.terminate() }

    private func poll(_ directory: URL) {
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let data = try? Data(contentsOf: directory.appendingPathComponent("progress.json")),
                   let value = try? JSONDecoder().decode(AnalysisProgress.self, from: data) {
                    self.progress = value
                }
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            }
        }
    }
}

// MARK: - Workspace

struct EvaluationWorkspace: View {
    @Bindable var controller: EvaluationController
    @Bindable var job: AnalysisJobController
    @State private var search = ""
    @State private var sortMode = "probability"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if controller.isRunning { runningCard }
                if controller.report == nil, !controller.log.isEmpty { logCard(controller.log) }
                if let report = controller.report {
                    metricsPanel(report)
                    if !report.hasBothClasses { classNotice(report) }
                    charts(report)
                    thresholdTuning(report)
                    if let subtype = report.subtype, subtype.total > 0 { subtypeCard(subtype) }
                    rowsTable(report)
                } else if !controller.isRunning {
                    emptyState
                }
            }
            .padding(24)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Evaluate")
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Evaluate a labeled set").font(.title2.bold())
                HStack(spacing: 6) {
                    Text(controller.input?.path ?? "No folder selected")
                        .lineLimit(1).truncationMode(.middle)
                    if let backend = controller.report?.backend {
                        Text("·")
                        Text(backend.uppercased())
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button("Choose Folder…", systemImage: "folder") { controller.chooseFolder() }
                .disabled(controller.isRunning)
            if controller.isRunning {
                Button("Cancel", systemImage: "stop.fill") { controller.cancel() }
            } else {
                Button("Run Evaluation", systemImage: "play.fill") { controller.run(using: job) }
                    .buttonStyle(.borderedProminent)
                    .disabled(controller.input == nil || job.isRunning)
            }
        }
    }

    private var runningCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let progress = controller.progress, progress.total > 0 {
                HStack(spacing: 10) {
                    ProgressView(value: Double(progress.done), total: Double(progress.total))
                    Text("\(progress.done)/\(progress.total)")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            } else {
                ProgressView().controlSize(.small)
            }
            Text(controller.message).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }

    private func logCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Runtime output").font(.headline)
                Spacer()
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Copy runtime output")
            }
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 220)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How labeling works").font(.headline)
            Text("Put images in subfolders named by class, or add a labels.csv manifest.")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Label("benign/ or normal/ → label 0", systemImage: "folder")
                Label("cancer/ or malignant/ → label 1", systemImage: "folder")
                Label("LUAD/, BRCA/, CRC/ … → label 1 with a ground-truth subtype", systemImage: "folder.badge.questionmark")
                Label("labels.csv with columns file,label[,subtype]", systemImage: "tablecells")
            }.font(.callout)
            Text("The evaluator runs the same Stage 1 → Stage 2 cascade as a real analysis, then reports metrics and a threshold sweep. Stage 2 subtypes are only scored when Stage 1 flags an image.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(spacing: 16) {
                Label(job.backendTitle, systemImage: "cpu")
                Label("Threshold \(job.threshold.formatted(.percent.precision(.fractionLength(1))))", systemImage: "slider.horizontal.3")
                Label(job.stainMethod == "none" ? "No stain normalization" : "\(job.stainMethod.capitalized) normalization", systemImage: "paintbrush")
            }.font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }

    // MARK: Metrics

    private func metricsPanel(_ report: EvaluationReport) -> some View {
        let metrics = report.metrics
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Metrics at \(metrics.threshold.formatted(.percent.precision(.fractionLength(1))))")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(report.counts.scored) scored · \(report.counts.cancer) cancer · \(report.counts.benign) benign")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                stat("ROC AUC",
                     metrics.roc_auc.map { String(format: "%.3f", $0) } ?? "n/a",
                     report.hasBothClasses ? "Rank quality" : "Needs both classes")
                stat("Sensitivity",
                     metrics.sensitivity.formatted(.percent.precision(.fractionLength(1))),
                     "\(metrics.fn) missed", warning: metrics.fn > 0)
                stat("Specificity",
                     report.counts.benign == 0 ? "n/a" : metrics.specificity.formatted(.percent.precision(.fractionLength(1))),
                     report.counts.benign == 0 ? "No benign images" : "\(metrics.fp) false positives")
                stat("Precision",
                     metrics.precision.formatted(.percent.precision(.fractionLength(1))),
                     "\(metrics.tp) true positives")
                stat("F1",
                     metrics.f1.formatted(.percent.precision(.fractionLength(1))),
                     "Harmonic mean")
                stat("Accuracy",
                     metrics.accuracy.formatted(.percent.precision(.fractionLength(1))),
                     "\(metrics.tp + metrics.tn) of \(report.counts.scored)")
            }
            .padding(14)
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }

    private func stat(_ title: String, _ value: String, _ detail: String, warning: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(detail).font(.caption2).foregroundStyle(warning ? Color.red : Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func classNotice(_ report: EvaluationReport) -> some View {
        let only = report.counts.cancer == 0 ? "benign" : "cancer"
        return Label("Only \(only) images are in this set. Specificity, ROC AUC, and the ROC curve need both classes; the threshold sweep is still shown.",
                     systemImage: "info.circle")
            .font(.caption).foregroundStyle(.secondary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Charts

    private func charts(_ report: EvaluationReport) -> some View {
        HStack(alignment: .top, spacing: 14) {
            chartCard("Threshold sweep") {
                Chart {
                    ForEach(report.sweep) { point in
                        LineMark(x: .value("Threshold", point.threshold), y: .value("Score", point.sensitivity))
                            .foregroundStyle(by: .value("Metric", "Sensitivity"))
                        LineMark(x: .value("Threshold", point.threshold), y: .value("Score", point.specificity))
                            .foregroundStyle(by: .value("Metric", "Specificity"))
                        LineMark(x: .value("Threshold", point.threshold), y: .value("Score", point.precision))
                            .foregroundStyle(by: .value("Metric", "Precision"))
                    }
                    RuleMark(x: .value("Selected threshold", controller.selectedThreshold))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .center) {
                            Text(controller.selectedThreshold.formatted(.percent.precision(.fractionLength(0))))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                }
                .chartForegroundStyleScale(["Sensitivity": Color.red, "Specificity": Color.green, "Precision": Color.orange])
                .chartLegend(.hidden)
                .chartXScale(domain: 0...1)
                .chartYScale(domain: 0...1)
                .chartXAxis {
                    AxisMarks(values: [0, 0.25, 0.5, 0.75, 1.0]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let number = value.as(Double.self) {
                                Text(number, format: .percent.precision(.fractionLength(0)))
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 0.5, 1.0]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let number = value.as(Double.self) {
                                Text(number, format: .percent.precision(.fractionLength(0)))
                            }
                        }
                    }
                }
                .frame(height: 190)
                chartLegend([("Sensitivity", .red), ("Specificity", .green), ("Precision", .orange)])
            }
            chartCard("ROC curve") {
                if report.hasBothClasses {
                    Chart {
                        ForEach(rocPoints(report), id: \.id) { point in
                            AreaMark(x: .value("False positive rate", point.fpr), y: .value("True positive rate", point.tpr))
                                .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.25), Color.accentColor.opacity(0.02)],
                                                               startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.stepEnd)
                            LineMark(x: .value("False positive rate", point.fpr), y: .value("True positive rate", point.tpr))
                                .foregroundStyle(Color.accentColor)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .interpolationMethod(.stepEnd)
                        }
                        LineMark(x: .value("False positive rate", 0), y: .value("True positive rate", 0))
                            .foregroundStyle(Color.secondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        LineMark(x: .value("False positive rate", 1), y: .value("True positive rate", 1))
                            .foregroundStyle(Color.secondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    .chartXScale(domain: 0...1).chartYScale(domain: 0...1)
                    .chartXAxisLabel("False positive rate").chartYAxisLabel("True positive rate")
                    .frame(height: 190)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "chart.line.downtrend.xyaxis").font(.title3).foregroundStyle(.tertiary)
                        Text("Add benign and cancer images to see the ROC curve.").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).frame(height: 190)
                }
            }
        }
    }

    private func chartCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }

    private struct LegendEntry: Identifiable {
        let id: String
        let color: Color
    }

    private func chartLegend(_ entries: [(String, Color)]) -> some View {
        HStack(spacing: 12) {
            ForEach(entries.map { LegendEntry(id: $0.0, color: $0.1) }) { entry in
                HStack(spacing: 4) {
                    Circle().fill(entry.color).frame(width: 6, height: 6)
                    Text(entry.id).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func rocPoints(_ report: EvaluationReport) -> [(id: Int, fpr: Double, tpr: Double)] {
        zip(report.roc.fpr, report.roc.tpr)
            .map { (id: 0, fpr: $0.0, tpr: $0.1) }
            .sorted { $0.fpr < $1.fpr }
            .enumerated()
            .map { (id: $0.offset, fpr: $0.element.fpr, tpr: $0.element.tpr) }
    }

    // MARK: Threshold tuning

    private func thresholdTuning(_ report: EvaluationReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tune threshold").font(.subheadline.weight(.semibold))
                    Text("Pick the operating point, then send it to a new analysis.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text((controller.tunedMetrics?.threshold ?? controller.selectedThreshold)
                    .formatted(.percent.precision(.fractionLength(1))))
                    .font(.title3.weight(.semibold)).monospacedDigit()
                Button("Use in Analysis Settings") {
                    job.threshold = controller.tunedMetrics?.threshold ?? controller.selectedThreshold
                }
                .buttonStyle(.link)
            }
            Slider(value: $controller.selectedThreshold, in: 0.01...0.99) {
                Text("Threshold")
            } minimumValueLabel: {
                Text("1%").font(.caption2)
            } maximumValueLabel: {
                Text("99%").font(.caption2)
            }
            if let tuned = controller.tunedMetrics {
                HStack(spacing: 0) {
                    tuningStat("Sensitivity", tuned.sensitivity.formatted(.percent.precision(.fractionLength(1))))
                    tuningStat("Specificity", report.counts.benign == 0 ? "n/a" : tuned.specificity.formatted(.percent.precision(.fractionLength(1))))
                    tuningStat("Precision", tuned.precision.formatted(.percent.precision(.fractionLength(1))))
                    tuningStat("Missed cancers", "\(tuned.missed_cancers)")
                    tuningStat("False positives", "\(tuned.false_positives)")
                }
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }

    private func tuningStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).monospacedDigit().fontWeight(.medium)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Subtype

    private func subtypeCard(_ subtype: EvaluationReport.SubtypeReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Subtype accuracy").font(.subheadline.weight(.semibold))
            Text("\(subtype.correct) / \(subtype.total) flagged images matched their ground-truth subtype. Images missed by Stage 1 count as no subtype.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(subtype.per_class.keys.sorted(), id: \.self) { key in
                if let entry = subtype.per_class[key] {
                    HStack {
                        Text(key).monospaced()
                        Spacer()
                        Text("\(entry.correct) / \(entry.total)").monospacedDigit()
                    }.font(.callout)
                }
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
    }

    // MARK: Rows

    private func rowsTable(_ report: EvaluationReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Images").font(.subheadline.weight(.semibold))
                TextField("Search images", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                Spacer()
                Picker("Sort", selection: $sortMode) {
                    Text("Confidence").tag("probability")
                    Text("Closest to threshold").tag("margin")
                    Text("Name").tag("name")
                }
                .pickerStyle(.menu).labelsHidden().frame(width: 160)
                if let output = controller.output {
                    Button("Reveal", systemImage: "folder") { NSWorkspace.shared.open(output) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Reveal evaluation files in Finder")
                    Button("Export CSV…", systemImage: "square.and.arrow.up") { export(output, "evaluation.csv") }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Export evaluation CSV")
                }
            }
            Table(sortedRows(report)) {
                TableColumn("Image") { row in Text(row.name).lineLimit(1).truncationMode(.middle) }
                TableColumn("Truth") { row in
                    Text(row.gt_subtype ?? (row.label == 1 ? "Cancer" : "Benign")).monospaced()
                }
                TableColumn("Score") { row in
                    Text(row.probability?.formatted(.percent.precision(.fractionLength(1))) ?? "–").monospacedDigit()
                }
                TableColumn("Called") { row in
                    if let predicted = row.predicted {
                        Text(predicted == 1 ? "Cancer" : "Benign")
                            .foregroundStyle(predicted == row.label ? Color.primary : Color.red)
                    } else { Text("Error").foregroundStyle(Color.red) }
                }
                TableColumn("Subtype") { row in Text(row.subtype ?? "–").monospaced() }
                TableColumn("Latency") { row in
                    Text(row.stage1_ms.map { String(format: "%.1f ms", $0) } ?? "–").monospacedDigit()
                }
            }
            .frame(height: 300)
        }
    }

    private func sortedRows(_ report: EvaluationReport) -> [EvaluationReport.EvaluationRow] {
        let filtered = report.rows.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        switch sortMode {
        case "name": return filtered.sorted { $0.name < $1.name }
        case "margin":
            let threshold = controller.selectedThreshold
            return filtered.sorted { abs(($0.probability ?? -1) - threshold) < abs(($1.probability ?? -1) - threshold) }
        default: return filtered.sorted { ($0.probability ?? -1) > ($1.probability ?? -1) }
        }
    }

    private func export(_ directory: URL, _ name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            let data = try Data(contentsOf: directory.appendingPathComponent(name))
            try data.write(to: destination, options: .atomic)
            controller.message = "Saved \(destination.lastPathComponent)."
        } catch { controller.message = error.localizedDescription }
    }
}
