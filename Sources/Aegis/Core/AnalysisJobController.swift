import Foundation
import Observation

/// App-owned process state. Workspace navigation never owns or cancels a job.
@MainActor @Observable
final class AnalysisJobController {
    @ObservationIgnored private let preferences: UserDefaults
    private let sessionsRoot: URL
    var project: String { didSet { preferences.set(project, forKey: "aegisProject") } }
    var python: String { didSet { preferences.set(python, forKey: "aegisPython") } }
    var requestedInputMode: String?
    var mode = "tile"
    static let generalThreshold = 0.3775406687981454 // sigmoid(-0.5)
    var backend = "general-v2"
    var defaultThreshold: Double { backend == "general-v2" ? Self.generalThreshold : 0.15 }
    var backendTitle: String { backend == "general-v2" ? "General v2 · MLX" : backend.uppercased() }
    var threshold = AnalysisJobController.generalThreshold
    var stainMethod: String { didSet { preferences.set(stainMethod, forKey: "aegisStainMethod") } }
    var stain: Bool { stainMethod != "none" }
    var stage1Bundle = ""
    var stage2Bundle = ""
    var profilePath = ""
    var profileName = ""
    var input: URL?
    var output: URL?
    private(set) var process: Process?
    private(set) var activeSettings: SavedSession?
    var isPaused = false
    var modelDetails = ""
    var failures: [FileFailure] = []
    var tiles: [SlideTile] = []
    var rows: [AnalysisRow] = []
    private(set) var reviewRows: [AnalysisRow] = []
    var progress: AnalysisProgress?
    var slideSummary: [String: String] = [:]
    var log = ""
    var showingLog = false
    var message = "Choose an image, folder, or whole slide to begin."
    private(set) var effectiveThreshold: Double?
    var preflightRunning = false
    var preflightReport = ""
    var preflightChecks: [PreflightCheck] = []
    var preflightModels: [String: PreflightModel] = [:]
    var preflightTimings: [String: Double] = [:]
    var preflightOK: Bool?
    private var polling: Task<Void, Never>?
    private let reader = AnalysisSnapshotReader()
    private var generation = UUID()

    init(preferences: UserDefaults = .standard, sessionRoot: URL = SavedSession.root) {
        self.preferences = preferences; self.sessionsRoot = sessionRoot
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer/aegis")
        project = preferences.string(forKey: "aegisProject") ?? home.path
        python = preferences.string(forKey: "aegisPython") ?? home.appendingPathComponent(".venv-swift/bin/python").path
        stainMethod = preferences.string(forKey: "aegisStainMethod") ?? "none"
    }

    var isRunning: Bool { process != nil }
    var jobThreshold: Double { effectiveThreshold ?? activeSettings?.threshold ?? threshold }

    func clearPresentation() {
        guard !isRunning else { return }
        generation = UUID(); polling?.cancel(); polling = nil
        output = nil; activeSettings = nil; effectiveThreshold = nil
        rows = []; reviewRows = []; tiles = []; failures = []; progress = nil
        modelDetails = ""; slideSummary = [:]; log = ""
    }

    func transferSession(from source: URL, to destination: URL, importing: Bool) {
        guard !isRunning, !preflightRunning else { return }
        preflightRunning = true
        let settings = SavedSession(version: 1, created: Date(), project: project, python: python, mode: importing ? "import-session" : "export-session", backend: backend, threshold: threshold, stain: false, input: source.path)
        Task {
            let result = await WorkerUtility.run(settings: settings, directory: destination)
            preflightRunning = false
            if result.hasPrefix("ERROR:") { message = result }
            else if importing { restore(destination); message = "Session imported. Source images remain external; relink if needed." }
            else { message = "Portable session exported to \(destination.path). Source images were not copied." }
        }
    }

    func restore(_ directory: URL) {
        guard !isRunning else { message = "Finish or cancel the active job before opening another session."; return }
        do {
            let session = try SessionArchive.read(directory)
            clearPresentation()
            project = session.project; python = session.python; mode = session.mode; backend = session.backend
            threshold = session.threshold; stainMethod = session.stainMethod ?? (session.stain ? "reinhard" : "none")
            stage1Bundle = session.stage1Bundle ?? ""; stage2Bundle = session.stage2Bundle ?? ""
            profilePath = session.profilePath ?? ""; profileName = session.profileName ?? ""
            input = URL(fileURLWithPath: session.input); output = directory; activeSettings = session
            preferences.set(directory.path, forKey: "aegisLastSession")
            refreshOnce(directory)
            message = FileManager.default.fileExists(atPath: session.input) ? "Saved session restored." : "Source is missing. Saved results remain available; use Relink Source to locate the same source."
        } catch { message = "Session could not be restored: \(error.localizedDescription)" }
    }

    func restoreLastSession() {
        guard output == nil, let path = preferences.string(forKey: "aegisLastSession") else { return }
        restore(URL(fileURLWithPath: path))
    }

    func run(resuming: Bool = false, retryFailed: Bool = false) {
        guard !isRunning, !preflightRunning else { return }
        if resuming, let output { restore(output) }
        guard let input, FileManager.default.fileExists(atPath: input.path) else { message = "The source file or folder is missing."; return }
        guard let script = Bundle.module.url(forResource: "workstation", withExtension: "py") else { message = "Bundled worker is missing."; return }
        let directory = resuming ? output ?? sessionsRoot.appendingPathComponent(UUID().uuidString) : sessionsRoot.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let settings: SavedSession
            if resuming { settings = try SessionArchive.read(directory) }
            else {
                settings = SavedSession(version: 1, created: Date(), project: project, python: python, mode: mode, backend: backend, threshold: threshold, stain: stain, stainMethod: stainMethod == "none" ? nil : stainMethod, input: input.path, stage1Bundle: stage1Bundle.isEmpty ? nil : stage1Bundle, stage2Bundle: stage2Bundle.isEmpty ? nil : stage2Bundle, profilePath: profilePath.isEmpty ? nil : profilePath, profileName: profileName.isEmpty ? nil : profileName)
                try JSONEncoder().encode(settings).write(to: directory.appendingPathComponent("session.json"), options: .atomic)
                clearPresentation()
            }
            activeSettings = settings; output = directory
            preferences.set(directory.path, forKey: "aegisLastSession")
            try? FileManager.default.removeItem(at: directory.appendingPathComponent("paused")); isPaused = false
            let logURL = directory.appendingPathComponent("runtime.log")
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: logURL)
            let task = Process(); task.executableURL = URL(fileURLWithPath: settings.python)
            task.currentDirectoryURL = URL(fileURLWithPath: settings.project)
            task.arguments = ["-u", script.path] + settings.workerArguments(output: directory) + (retryFailed ? ["--retry-failed"] : [])
            task.standardOutput = handle; task.standardError = handle
            let token = UUID(); generation = token
            task.terminationHandler = { [weak self] finished in
                try? handle.close()
                let succeeded = finished.terminationStatus == 0
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.process = nil; self.polling?.cancel(); self.polling = nil
                    self.message = succeeded ? "Analysis complete." : "Analysis stopped or failed. Successful results are preserved; review the runtime output."
                    self.showingLog = !succeeded; self.isPaused = false
                    self.refreshOnce(directory)
                }
            }
            try task.run(); process = task; progress = nil; log = ""
            message = "Running analysis. You can navigate to other workspaces while this job continues."
            startPolling(directory)
        } catch { message = error.localizedDescription }
    }

    func cancel() { process?.terminate() }
    func togglePause() {
        guard isRunning, let output else { return }
        do {
            let file = output.appendingPathComponent("paused")
            if isPaused { try FileManager.default.removeItem(at: file) }
            else { try Data().write(to: file, options: .atomic) }
            isPaused.toggle()
        } catch { message = "Pause state could not be changed: \(error.localizedDescription)" }
    }

    private func startPolling(_ directory: URL) {
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh(directory)
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
        }
    }
    func refreshOnce(_ directory: URL) { Task { [weak self] in await self?.refresh(directory, force: true) } }
    private func refresh(_ directory: URL, force: Bool = false) async {
        let token = generation
        let snapshot = await reader.read(directory, mode: activeSettings?.mode ?? mode, force: force, threshold: jobThreshold)
        guard generation == token, output == directory else { return }
        if let value = snapshot.models { modelDetails = value }
        if let value = snapshot.threshold { effectiveThreshold = value }
        if let value = snapshot.rows { rows = value }
        if let value = snapshot.reviewRows { reviewRows = value }
        if let value = snapshot.tiles { tiles = value }
        if let value = snapshot.failures { failures = value }
        if let value = snapshot.progress { progress = value }
        if let value = snapshot.summary { slideSummary = value }
        if let value = snapshot.log { log = value }
        if let error = snapshot.error { message = error }
    }

    func preflight() {
        guard !isRunning, !preflightRunning else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("aegis-preflight-\(UUID().uuidString)")
        preflightRunning = true; preflightReport = "Checking runtime and downloading any missing default weights…"
        preflightChecks = []; preflightModels = [:]; preflightTimings = [:]; preflightOK = nil
        let settings = SavedSession(version: 1, created: Date(), project: project, python: python, mode: "preflight", backend: backend, threshold: threshold, stain: stain, stainMethod: stainMethod == "none" ? nil : stainMethod, input: input?.path ?? project, stage1Bundle: stage1Bundle.isEmpty ? nil : stage1Bundle, stage2Bundle: stage2Bundle.isEmpty ? nil : stage2Bundle, profilePath: profilePath.isEmpty ? nil : profilePath, profileName: profileName.isEmpty ? nil : profileName)
        Task {
            let result = await WorkerUtility.run(settings: settings, directory: directory)
            preflightRunning = false; preflightReport = result
            if let data = try? Data(contentsOf: directory.appendingPathComponent("preflight.json")),
               let report = try? JSONDecoder().decode(PreflightReport.self, from: data) {
                preflightOK = report.ok
                preflightChecks = report.checks
                preflightModels = report.models ?? [:]
                preflightTimings = report.timings_ms ?? [:]
            }
            try? FileManager.default.removeItem(at: directory)
        }
    }

    func relink(to source: URL) {
        guard !isRunning, !preflightRunning, let output, let old = activeSettings else { return }
        var settings = old; settings.input = source.path; settings.mode = "relink"
        preflightRunning = true
        Task {
            let result = await WorkerUtility.run(settings: settings, directory: output, extra: ["--previous-input", old.input])
            preflightRunning = false
            if result.hasPrefix("ERROR:") { message = result; return }
            do {
                var updated = old; updated.input = source.path
                try JSONEncoder().encode(updated).write(to: output.appendingPathComponent("session.json"), options: .atomic)
                restore(output); message = "Source relinked after identity validation."
            } catch { message = error.localizedDescription }
        }
    }

    func rebindRuntime() {
        guard !isRunning, !preflightRunning, let output, let old = activeSettings else { return }
        let settings = SavedSession(version: 1, created: old.created, project: project, python: python,
            mode: "rebind-runtime", backend: old.backend, threshold: old.threshold, stain: old.stain, stainMethod: old.stainMethod,
            input: old.input, stage1Bundle: stage1Bundle.isEmpty ? nil : stage1Bundle,
            stage2Bundle: stage2Bundle.isEmpty ? nil : stage2Bundle,
            profilePath: profilePath.isEmpty ? nil : profilePath, profileName: old.profileName)
        preflightRunning = true
        Task {
            let result = await WorkerUtility.run(settings: settings, directory: output)
            preflightRunning = false
            if result.hasPrefix("ERROR:") { message = result }
            else { restore(output); message = "Saved runtime updated after verifying identical model and profile fingerprints." }
        }
    }
}

struct AnalysisProgress: Decodable, Sendable { let done: Int; let total: Int; let remaining: Double? }
struct AnalysisRow: Decodable, Identifiable, Sendable {
    var id: String { file_path }
    let file_path: String; let file_name: String; let cancer_probability: Double; let is_cancerous: Bool
    let stage2_needs_review: Bool?
    let stage2_method: String?
    let stage2_subtype: String?; let subtype_breakdown: [String: Double]
    let stage1_ms: Double; let stage2_ms: Double; let latency_ms: Double; let backend: String
    let qc_status: String?
    let needs_review: Bool?
    let review_reasons: [String]?
}
struct FileFailure: Decodable, Sendable { let file: String; let error: String }
struct PreflightReport: Decodable, Sendable {
    let ok: Bool
    let checks: [PreflightCheck]
    let models: [String: PreflightModel]?
    let timings_ms: [String: Double]?
}
struct PreflightCheck: Decodable, Identifiable, Sendable {
    let name: String; let ok: Bool; let detail: String
    var id: String { name }
}
struct PreflightModel: Decodable, Sendable {
    let backend: String?; let path: String?; let sha256: String?
    let metadata_sha256: String?; let encoder_sha256: String?
}
struct SlideTile: Decodable, Identifiable, Sendable {
    let id: Int; let row: Int; let column: Int; let x: Int; let y: Int
    let probability: Double?; let subtype: String; let status: String?
    var statusLabel: String { status ?? (probability == nil ? "Skipped" : "Inferred") }
}
struct SavedSession: Codable, Sendable {
    let version: Int; let created: Date; let project: String; let python: String
    var mode: String
    let backend: String; let threshold: Double; let stain: Bool
    var stainMethod: String? = nil
    var input: String
    var stage1Bundle: String? = nil
    var stage2Bundle: String? = nil
    var profilePath: String? = nil
    var profileName: String? = nil
    static var root: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Aegis/Sessions") }
    func workerArguments(output: URL) -> [String] {
        var args = ["--project", project, "--input", input, "--output", output.path,
                    "--mode", mode, "--threshold", String(threshold), "--backend", backend]
        if let stainMethod, stainMethod != "none" { args += ["--stain-method", stainMethod] }
        else if stain { args.append("--stain") }
        if let stage1Bundle { args += ["--stage1-bundle", stage1Bundle] }
        if let stage2Bundle { args += ["--stage2-bundle", stage2Bundle] }
        if let profilePath { args += ["--profile", profilePath] }
        if let profileName { args += ["--profile-name", profileName] }
        return args
    }
}

struct AnalysisSnapshot: Sendable {
    var models: String?; var rows: [AnalysisRow]?; var tiles: [SlideTile]?; var failures: [FileFailure]?
    var reviewRows: [AnalysisRow]?
    var threshold: Double?
    var progress: AnalysisProgress?; var summary: [String: String]?; var log: String?; var error: String?
}

/// Serial background reader; unchanged files are never decoded twice.
actor AnalysisSnapshotReader {
    private var signatures: [String: String] = [:]
    private var journalPath = ""
    private var journalOffset: UInt64 = 0
    private var journalRemainder = Data()
    private var journalRows: [String: AnalysisRow] = [:]

    private func readJournal(_ directory: URL) throws -> [AnalysisRow]? {
        let url = directory.appendingPathComponent("results.jsonl")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        if journalPath != url.path || size < journalOffset {
            journalPath = url.path; journalOffset = 0; journalRemainder = Data(); journalRows = [:]
        }
        guard size > journalOffset else { return nil }
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        try handle.seek(toOffset: journalOffset)
        let data = try handle.readToEnd() ?? Data(); journalOffset += UInt64(data.count)
        journalRemainder.append(data)
        let decoder = JSONDecoder()
        while let newline = journalRemainder.firstIndex(of: 10) {
            let line = journalRemainder[..<newline]
            if !line.isEmpty { let row = try decoder.decode(AnalysisRow.self, from: line); journalRows[row.id] = row }
            journalRemainder.removeSubrange(...newline)
        }
        return Array(journalRows.values).sorted { $0.file_path < $1.file_path }
    }
    func read(_ directory: URL, mode: String, force: Bool = false, threshold: Double = 0.15) -> AnalysisSnapshot {
        if force { signatures = [:]; journalPath = "" }
        var snapshot = AnalysisSnapshot()
        func changed(_ name: String) -> Data? {
            let url = directory.appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return nil }
            let signature = "\(values.contentModificationDate?.timeIntervalSince1970 ?? 0):\(values.fileSize ?? 0)"
            guard signatures[url.path] != signature, let data = try? Data(contentsOf: url) else { return nil }
            signatures[url.path] = signature
            return data
        }
        do {
            let decoder = JSONDecoder()
            if let data = changed("effective-threshold.json"), let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] { snapshot.threshold = value["threshold"] as? Double }
            if let data = changed("models.json"), let models = try JSONSerialization.jsonObject(with: data) as? [String: [String: String]] {
                snapshot.models = models.keys.sorted().map { key in
                    let model = models[key] ?? [:]
                    return "\(key.capitalized): \(model["backend"] ?? "") · \(URL(fileURLWithPath: model["path"] ?? "").lastPathComponent) · SHA \((model["sha256"] ?? "").prefix(10))"
                }.joined(separator: "\n")
            }
            if let data = changed("errors.json") { snapshot.failures = try decoder.decode([FileFailure].self, from: data) }
            if let data = changed("tiles.json") { snapshot.tiles = try decoder.decode([SlideTile].self, from: data) }
            if mode != "wsi", let journal = try readJournal(directory) { snapshot.rows = journal }
            if let data = changed("summary.json") {
                if mode == "wsi", let values = try JSONSerialization.jsonObject(with: data) as? [String: Any] { snapshot.summary = values.mapValues { String(describing: $0) } }
                else if !FileManager.default.fileExists(atPath: directory.appendingPathComponent("results.jsonl").path) {
                    snapshot.rows = try decoder.decode([AnalysisRow].self, from: data)
                }
            }
            if let data = changed("progress.json") { snapshot.progress = try decoder.decode(AnalysisProgress.self, from: data) }
            let logURL = directory.appendingPathComponent("runtime.log")
            if let values = try? logURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) {
                let signature = "\(values.contentModificationDate?.timeIntervalSince1970 ?? 0):\(values.fileSize ?? 0)"
                if signatures[logURL.path] != signature {
                    let handle = try FileHandle(forReadingFrom: logURL); defer { try? handle.close() }
                    try handle.seek(toOffset: UInt64(max(0, (values.fileSize ?? 0) - 128_000)))
                    snapshot.log = String(decoding: try handle.readToEnd() ?? Data(), as: UTF8.self)
                    signatures[logURL.path] = signature
                }
            }
        } catch { snapshot.error = "Saved results could not be decoded: \(error.localizedDescription)" }
        if let rows = snapshot.rows {
            let effective = snapshot.threshold ?? threshold
            snapshot.reviewRows = rows.sorted {
                if ($0.needs_review ?? false) != ($1.needs_review ?? false) { return $0.needs_review ?? false }
                let a = abs($0.cancer_probability - effective), b = abs($1.cancer_probability - effective)
                return a == b ? $0.file_path < $1.file_path : a < b
            }
        }
        return snapshot
    }
}

private actor WorkerUtility {
    static func run(settings: SavedSession, directory: URL, extra: [String] = []) async -> String {
        guard let script = Bundle.module.url(forResource: "workstation", withExtension: "py") else { return "ERROR: Bundled worker is missing." }
        do {
            let transfer = ["export-session", "import-session"].contains(settings.mode)
            let logDirectory = transfer ? FileManager.default.temporaryDirectory.appendingPathComponent("aegis-transfer-\(UUID().uuidString)") : directory
            try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
            defer { if transfer { try? FileManager.default.removeItem(at: logDirectory) } }
            let logURL = logDirectory.appendingPathComponent("utility.log")
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: logURL); defer { try? handle.close() }
            let process = Process(); process.executableURL = URL(fileURLWithPath: settings.python)
            process.currentDirectoryURL = URL(fileURLWithPath: settings.project)
            process.arguments = [script.path] + settings.workerArguments(output: directory) + extra
            process.standardOutput = handle; process.standardError = handle
            try process.run(); process.waitUntilExit()
            let output = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            guard process.terminationStatus == 0 else { return "ERROR: \(output)" }
            if let data = try? Data(contentsOf: directory.appendingPathComponent("preflight.json")), let checks = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["checks"] as? [[String: Any]] {
                return checks.map { "\(($0["ok"] as? Bool == true) ? "✓" : "✗") \($0["name"] ?? "Check"): \($0["detail"] ?? "")" }.joined(separator: "\n")
            }
            return output.isEmpty ? "Runtime check completed." : output
        } catch { return "ERROR: \(error.localizedDescription)" }
    }
}
