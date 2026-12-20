import XCTest
@testable import Aegis

final class AnalysisJobControllerTests: XCTestCase {
    @MainActor
    func testLaunchUsesRealSingleTileAndMLX() {
        XCTAssertEqual(AegisAppState().selectedDestination, .fileAnalysis)
        let job = AnalysisJobController()
        XCTAssertEqual(job.mode, "tile")
        XCTAssertEqual(job.backend, "general-v2")
        XCTAssertEqual(job.threshold, 0.3775406687981454)
        XCTAssertFalse(job.stain)
        XCTAssertNil(job.input)
    }

    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testSchemaOneWithoutModelSelectionsStillLoads() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let json = """
        {"version":1,"created":0,"project":"/tmp","python":"/usr/bin/python3","mode":"tile","backend":"auto","threshold":0.15,"stain":false,"input":"/tmp/slide.png"}
        """
        try Data(json.utf8).write(to: root.appendingPathComponent("session.json"))
        let session = try SessionArchive.read(root)
        XCTAssertNil(session.stage1Bundle)
        XCTAssertEqual(session.threshold, 0.15)
        XCTAssertFalse(session.workerArguments(output: root).contains("--stage1-bundle"))
    }

    func testStainMethodArgumentsAndLegacyDecode() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let macenko = SavedSession(version: 1, created: Date(), project: "/tmp", python: "/python", mode: "tile", backend: "auto", threshold: 0.5, stain: true, stainMethod: "macenko", input: "/tmp/x")
        let args = macenko.workerArguments(output: root)
        XCTAssertEqual(args.firstIndex(of: "--stain-method").map { args[$0 + 1] }, "macenko")
        XCTAssertFalse(args.contains("--stain"))

        let legacy = """
        {"version":1,"created":0,"project":"/tmp","python":"/usr/bin/python3","mode":"tile","backend":"auto","threshold":0.15,"stain":true,"input":"/tmp/slide.png"}
        """
        try Data(legacy.utf8).write(to: root.appendingPathComponent("session.json"))
        let decoded = try SessionArchive.read(root)
        XCTAssertNil(decoded.stainMethod)
        XCTAssertTrue(decoded.workerArguments(output: root).contains("--stain"))
    }

    func testUnknownSchemaIsRejectedWithoutChangingFiles() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let session = SavedSession(version: 99, created: Date(), project: "/tmp", python: "/python", mode: "tile", backend: "auto", threshold: 0.5, stain: false, input: "/tmp/x")
        let data = try JSONEncoder().encode(session)
        let path = root.appendingPathComponent("session.json"); try data.write(to: path)
        XCTAssertThrowsError(try SessionArchive.read(root))
        XCTAssertEqual(try Data(contentsOf: path), data)
    }

    @MainActor func testProcessSurvivesPresentationResetAndCapturesSettings() async throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appendingPathComponent("fake-python")
        try Data("#!/bin/sh\nexec /bin/sleep 2\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let suite = "AegisTests-\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let controller = AnalysisJobController(preferences: preferences, sessionRoot: root.appendingPathComponent("sessions"))
        let oldPython = controller.python, oldProject = controller.project
        defer { controller.python = oldPython; controller.project = oldProject }
        controller.python = executable.path; controller.project = root.path; controller.input = executable
        controller.threshold = 0.15; controller.stage1Bundle = "/chosen/model.npz"
        controller.run()
        XCTAssertTrue(controller.isRunning)
        let jobDirectory = try XCTUnwrap(controller.output)
        defer { try? FileManager.default.removeItem(at: jobDirectory) }
        let process = controller.process
        controller.clearPresentation()
        XCTAssertTrue(controller.process === process)
        XCTAssertEqual(controller.output, jobDirectory)
        controller.threshold = 0.7
        XCTAssertEqual(controller.jobThreshold, 0.15)
        XCTAssertEqual(controller.activeSettings?.stage1Bundle, "/chosen/model.npz")
        controller.cancel()
        for _ in 0..<100 where controller.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(controller.isRunning)
    }

    func testIncrementalJournalBuffersPartialLinesAndUpserts() async throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let reader = AnalysisSnapshotReader()
        let line = """
        {"file_path":"/a.png","file_name":"a.png","cancer_probability":0.2,"is_cancerous":false,"stage2_subtype":null,"subtype_breakdown":{},"stage1_ms":1,"stage2_ms":0,"latency_ms":1,"backend":"test"}
        """
        let url = root.appendingPathComponent("results.jsonl")
        try Data(line.utf8).write(to: url)
        let partial = await reader.read(root, mode: "batch")
        XCTAssertEqual(partial.rows?.count, 0)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd(); try handle.write(contentsOf: Data(("\n" + line.replacingOccurrences(of: "0.2", with: "0.3") + "\n").utf8)); try handle.close()
        let snapshot = await reader.read(root, mode: "batch")
        XCTAssertEqual(snapshot.rows?.count, 1)
        XCTAssertEqual(snapshot.rows?.first?.cancer_probability, 0.3)
        let unchanged = await reader.read(root, mode: "batch")
        XCTAssertNil(unchanged.rows)
        let restored = await reader.read(root, mode: "batch", force: true)
        XCTAssertEqual(restored.rows?.count, 1)
    }

    func testPreflightReportDecodesWorkerOutput() throws {
        let json = """
        {"ok":true,"checks":[{"name":"Python","ok":true,"detail":"3.13"}],"models":{"stage1":{"backend":"mlx","path":"/tmp/s1.npz","sha256":"abc","metadata_sha256":"def"}},"timings_ms":{"stage1":1.2,"stage2":3.4}}
        """
        let report = try JSONDecoder().decode(PreflightReport.self, from: Data(json.utf8))
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.checks.first?.name, "Python")
        XCTAssertEqual(report.models?["stage1"]?.sha256, "abc")
        XCTAssertEqual(report.timings_ms?["stage2"], 3.4)
    }

    func testSkippedTileDecodesWithoutProbability() throws {
        let data = Data("{\"id\":0,\"row\":0,\"column\":0,\"x\":0,\"y\":0,\"probability\":null,\"subtype\":\"None\",\"status\":\"background\"}".utf8)
        let tile = try JSONDecoder().decode(SlideTile.self, from: data)
        XCTAssertNil(tile.probability)
        XCTAssertEqual(tile.statusLabel, "background")
    }

    func testJournalWinsOverStaleSummaryAndSortsReviewOffMain() async throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let line = """
        {"file_path":"/a.png","file_name":"a.png","cancer_probability":0.2,"is_cancerous":false,"subtype_breakdown":{},"stage1_ms":1,"stage2_ms":0,"latency_ms":1,"backend":"test","report_path":"report.html"}
        """
        try Data((line + "\n").utf8).write(to: root.appendingPathComponent("results.jsonl"))
        try Data(("[" + line.replacingOccurrences(of: "0.2", with: "0.9") + "]").utf8).write(to: root.appendingPathComponent("summary.json"))
        let reader = AnalysisSnapshotReader()
        let snapshot = await reader.read(root, mode: "batch", threshold: 0.15)
        XCTAssertEqual(snapshot.rows?.first?.cancer_probability, 0.2)
        XCTAssertEqual(snapshot.reviewRows?.first?.cancer_probability, 0.2)
    }

    func testLibraryDoesNotReportDeadWorkerAsRunning() throws {
        let root = try directory(); defer { try? FileManager.default.removeItem(at: root) }
        let job = root.appendingPathComponent("job")
        try FileManager.default.createDirectory(at: job, withIntermediateDirectories: true)
        let session = SavedSession(version: 1, created: Date(), project: "/tmp", python: "/python", mode: "tile", backend: "auto", threshold: 0.5, stain: false, input: root.path)
        try JSONEncoder().encode(session).write(to: job.appendingPathComponent("session.json"))
        try Data("{\"state\":\"running\",\"worker_pid\":2147483647}".utf8).write(to: job.appendingPathComponent("status.json"))
        XCTAssertEqual(SessionArchive.list(root).first?.status, "Interrupted")
    }
}
