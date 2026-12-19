import SwiftUI
import AppKit
import Charts
import UniformTypeIdentifiers

struct PythonWorkspace: View {
    @Bindable var job: AnalysisJobController
    var singleTile = false
    @State private var sessionsPresented = false
    @State private var setupPresented = false
    @State private var resultsPresented = true
    @State private var selectedTile: Int?
    @State private var selectedColumn: Double?
    @State private var selectedRow: Double?
    @State private var tilePreview: NSImage?
    @State private var selectedID: String?
    @State private var search = ""
    @State private var layer = "thumbnail"
    @State private var reviewFirst = true
    @State private var flaggedOnly = false
    @Environment(\.colorScheme) private var appearance
    @State private var dropTargeted = false
    @State private var loadingPreview = false
    @State private var previewImage: NSImage?

    private var selectedResult: AnalysisRow? {
        visibleRows.first(where: { $0.id == selectedID }) ?? visibleRows.first
    }

    private var previewURL: URL? {
        if job.mode == "wsi", let output = job.output, !job.isRunning || !job.slideSummary.isEmpty {
            return output.appendingPathComponent("\(layer).png")
        }
        if let row = selectedResult { return URL(fileURLWithPath: row.file_path) }
        if job.mode == "wsi", let input = job.input, supportsBothModes(input) { return input }
        return job.mode == "tile" ? job.input : nil
    }

    private func supportsBothModes(_ url: URL) -> Bool {
        ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased())
    }

    var body: some View {
        HSplitView {
            if job.mode == "batch" && !job.rows.isEmpty {
                imageBrowser
                    .frame(minWidth: 210, idealWidth: 250, maxWidth: 340)
            }
            canvas
                .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
        }
        .inspector(isPresented: Binding(
            get: { resultsPresented && (!singleTile || job.mode == "tile") && (job.input != nil || job.output != nil) },
            set: { resultsPresented = $0 }
        )) {
            if job.input != nil || job.output != nil {
                resultInspector
                    .inspectorColumnWidth(min: 280, ideal: 310, max: 380)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if singleTile {
                    Button("Choose Image…", systemImage: "photo.badge.plus") { chooseInput(mode: "tile") }
                        .disabled(job.isRunning).help("Choose an image (⌘O)")
                } else {
                    Menu {
                        Button("Image…") { chooseInput(mode: "tile") }
                        Button("Image Folder…") { chooseInput(mode: "batch") }
                        Button("Whole Slide…") { chooseInput(mode: "wsi") }
                    } label: { Label("Open", systemImage: "folder") }
                    .disabled(job.isRunning).help("Open an image, folder, or slide")
                }
                Button("Run Analysis", systemImage: "play.fill") { job.run() }
                    .disabled(job.input == nil || job.isRunning || (singleTile && job.mode != "tile"))
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityIdentifier("run-analysis")
                    .help("Run analysis (⌘Return)")
                if job.isRunning {
                    Button(job.isPaused ? "Resume" : "Pause", systemImage: job.isPaused ? "play" : "pause") { job.togglePause() }
                    Button("Cancel", systemImage: "stop") { job.cancel() }
                }
                Menu {
                    Button("Analysis Settings…", systemImage: "slider.horizontal.3") { setupPresented = true }
                    Divider()
                    if !singleTile {
                        Button("Saved Analyses…") { sessionsPresented = true }.disabled(job.isRunning)
                        Button("Import Analysis…") { importSession() }.disabled(job.isRunning || job.preflightRunning)
                    }
                    if let output = job.output {
                        Divider()
                        Button("Export Analysis…") { saveExports(output) }.disabled(job.isRunning)
                        Button("Export CSV…") { exportCSV(output) }.disabled(job.rows.isEmpty || job.isRunning)
                        Button("Show Analysis Files") { NSWorkspace.shared.open(output) }
                        Button("Relink Source…") { relinkSource() }.disabled(job.isRunning || job.preflightRunning)
                    }
                } label: { Label("Actions", systemImage: "ellipsis.circle") }
                .help("Analysis settings and exports")
                Button("Inspector", systemImage: "sidebar.trailing") { resultsPresented.toggle() }
                    .disabled(job.input == nil && job.output == nil)
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show or hide results inspector")
            }
        }
        .sheet(isPresented: $setupPresented) {
            VStack(spacing: 0) {
                HStack {
                    Text("Analysis Settings").font(.headline)
                    Spacer()
                    Button("Done") { setupPresented = false }.keyboardShortcut(.defaultAction)
                }.padding(20)
                Divider()
                setupPanel
            }.frame(width: 520, height: 620)
        }
        .sheet(isPresented: $sessionsPresented) {
            SavedSessionsView { directory in job.restore(directory); sessionsPresented = false }
        }
        .onAppear { openRequestedSource() }
        .onChange(of: job.requestedInputMode) { openRequestedSource() }
        .task(id: previewURL) {
            let url = previewURL
            previewImage = nil
            loadingPreview = url != nil
            guard let url else { return }
            // Read image bytes away from the main actor; ignore stale selections.
            let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
            guard !Task.isCancelled, previewURL == url else { return }
            loadingPreview = false
            previewImage = data.flatMap(NSImage.init(data:))
        }
    }

    private var imageBrowser: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Images").font(.headline)
                Text("\(visibleRows.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Menu {
                    Toggle("Closest to threshold first", isOn: $reviewFirst)
                    Toggle("Flagged and unreviewed only", isOn: $flaggedOnly)
                } label: { Image(systemName: "line.3.horizontal.decrease") }
                .menuStyle(.borderlessButton).fixedSize().help("Filter images")
                .accessibilityLabel("Filter images")
            }.padding(14)
            TextField("Search images", text: $search)
                .textFieldStyle(.roundedBorder).padding(.horizontal, 12).padding(.bottom, 10)
            List(visibleRows, selection: $selectedID) { row in
                VStack(alignment: .leading, spacing: 5) {
                    Text(row.file_name).lineLimit(1).truncationMode(.middle)
                    HStack {
                        Text(row.is_cancerous ? row.stage2_subtype ?? "Subtype uncertain" : "Early exit")
                        Spacer()
                        Text(row.cancer_probability, format: .percent.precision(.fractionLength(1))).monospacedDigit()
                    }.font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 5).tag(row.id)
                .contextMenu {
                    Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: row.file_path)]) }
                }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .overlay {
                if visibleRows.isEmpty { ContentUnavailableView.search(text: search) }
            }
        }
    }

    private func sourceButton(_ title: String, _ icon: String, _ detail: String, _ mode: String) -> some View {
        Button {
            chooseInput(mode: mode)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title2).foregroundStyle(Color.accentColor).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }.padding(16).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var canvas: some View {
        VStack(spacing: 0) {
            if singleTile && (job.input == nil || job.mode != "tile") {
                ContentUnavailableView {
                    VStack(spacing: 14) {
                        if let icon = AegisIcon.image(dark: appearance == .dark) {
                            Image(nsImage: icon).resizable().frame(width: 96, height: 96)
                                .accessibilityHidden(true)
                        }
                        Text(dropTargeted ? "Drop to open" : "Inspect a tissue image")
                            .font(.title.bold())
                    }
                } description: {
                    Text("Drag an image here or press ⌘O to choose one from your Mac.")
                } actions: {
                    VStack(spacing: 12) {
                        HStack(spacing: 10) {
                            Button { chooseInput(mode: "tile") } label: {
                                Label("Choose Image…", systemImage: "photo")
                                    .frame(width: 150, height: 20)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(job.isRunning)
                            .accessibilityIdentifier("choose-single-image")

                            Button { setupPresented = true } label: {
                                Text("Analysis Settings…")
                                    .frame(width: 150, height: 20)
                            }
                            .buttonStyle(.bordered)
                        }
                        .controlSize(.large)
                        Label("On device · " + job.backend.uppercased(), systemImage: "cpu")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if job.input == nil && job.output == nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Analyze tissue").font(.largeTitle.bold())
                        Text("Drop an image or folder here, or choose how to analyze your files.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        VStack(spacing: 0) {
                            sourceButton("Image", "photo", "Resize one image to 224 × 224 for a single prediction.", "tile")
                            Divider().padding(.leading, 58)
                            sourceButton("Whole Slide", "square.grid.3x3", "Scan tissue in 224 × 224 tiles and explore a heatmap.", "wsi")
                            Divider().padding(.leading, 58)
                            sourceButton("Image Folder", "folder", "Run one prediction per image and review the results together.", "batch")
                        }
                        .background(.background, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator, lineWidth: 0.5))
                        Button("Analysis Settings…", systemImage: "slider.horizontal.3") { setupPresented = true }
                            .buttonStyle(.link)
                    }.frame(maxWidth: 460).padding(28).frame(maxWidth: .infinity)
                }.defaultScrollAnchor(.center)
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(selectedResult?.file_name ?? job.input?.lastPathComponent ?? "Whole slide")
                            .font(.headline).lineLimit(1).truncationMode(.middle)
                        Text(job.mode == "batch" && job.rows.isEmpty ? "Image folder" : job.mode == "wsi" && job.output != nil ? "Slide overview" : "Original image")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let url = previewURL {
                        Button("Reveal in Finder", systemImage: "arrow.up.forward.square") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Reveal image in Finder")
                    }
                }.padding(20)
                if job.mode == "wsi", job.output != nil, !job.slideSummary.isEmpty {
                    Picker("Slide view", selection: $layer) {
                        Text("Original").tag("thumbnail")
                        Text("Heatmap").tag("heatmap")
                        Text("Subtypes").tag("subtype")
                        Text("Panel").tag("composite")
                    }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.bottom, 12)
                }
                if let previewImage {
                    ImageCanvas(image: previewImage).id(previewURL)
                } else if loadingPreview {
                    ProgressView("Opening image…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if job.isRunning || (job.output == nil && job.mode != "tile") {
                    ContentUnavailableView {
                        Label(job.isRunning ? "Analyzing tissue" : "Ready to analyze", systemImage: job.mode == "batch" ? "folder" : "square.grid.3x3")
                    } description: {
                        Text(job.mode == "batch" ? "Images appear here as results arrive." : "The slide overview and heatmap appear after scanning.")
                    }
                } else {
                    ContentUnavailableView {
                        Label(job.mode == "wsi" ? "Slide preview" : "Image unavailable", systemImage: "photo")
                    } description: {
                        Text(job.mode == "wsi" && job.output == nil ? "Run analysis to generate the slide preview." : "The source may have moved. Saved predictions are still available in the inspector.")
                    } actions: {
                        if !job.isRunning { Button("Relink Source…") { relinkSource() } }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            statusBar
        }
        .overlay {
            if dropTargeted && !job.isRunning {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [9, 5]))
                    .padding(12).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !job.isRunning, let url = urls.first, url.isFileURL else { return false }
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if singleTile && (isDirectory || !imageExtensions.contains(url.pathExtension.lowercased())) { return false }
            job.clearPresentation(); job.input = url
            job.mode = singleTile ? "tile" : isDirectory ? "batch" : (["svs", "tif", "tiff", "ndpi", "mrxs"].contains(url.pathExtension.lowercased()) ? "wsi" : "tile")
            resetSourceView()
            return true
        } isTargeted: { dropTargeted = $0 }
    }

    private var statusBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                if job.isRunning, let progress = job.progress, progress.total > 0 {
                    ProgressView(value: Double(progress.done), total: Double(progress.total)).frame(width: 78)
                } else if job.isRunning { ProgressView().controlSize(.mini) }
                Text(job.input == nil ? "On-device analysis" : job.message)
                    .lineLimit(2).textSelection(.enabled)
                    .accessibilityIdentifier("analysis-status")
                Spacer(minLength: 12)
                if let progress = job.progress, job.isRunning, progress.total > 0 {
                    Text("\(progress.done) / \(progress.total)").monospacedDigit()
                } else {
                    Text("Research prototype")
                }
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 10)
        }
    }

    private var resultInspector: some View {
        Form {
            if job.output == nil, let input = job.input {
                Section("Analysis method") {
                    if !singleTile, job.mode != "batch", supportsBothModes(input) {
                        Picker("Method", selection: $job.mode) {
                            Text("Single image").tag("tile")
                            Text("Tiled scan").tag("wsi")
                        }.labelsHidden().pickerStyle(.segmented).disabled(job.isRunning)
                    }
                    Text(job.mode == "wsi" ? "Scan tissue in 224 × 224 regions at source resolution. Background regions are skipped." : "Resize each entire image to 224 × 224. Fine details may be lost in large images.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    LabeledContent("Backend", value: job.backend.uppercased())
                    if job.profilePath.isEmpty {
                        LabeledContent("Threshold", value: job.threshold.formatted(.percent))
                    } else {
                        LabeledContent("Operating profile", value: job.profileName)
                    }
                    Button("Run Analysis", systemImage: "play.fill") { job.run() }
                        .buttonStyle(.borderedProminent).disabled(job.isRunning)
                    Button("Analysis Settings…") { setupPresented = true }
                }
            } else if let row = selectedResult {
                Section("Cancer detection") {
                    Text(row.cancer_probability, format: .percent.precision(.fractionLength(1)))
                        .font(.largeTitle.weight(.medium)).monospacedDigit()
                    Gauge(value: row.cancer_probability) {
                        Text("Stage 1 score")
                    }.gaugeStyle(.linearCapacity).tint(Color.accentColor)
                    Text(row.is_cancerous ? "Cancer threshold reached" : "Below cancer threshold")
                        .font(.headline)
                    LabeledContent("Threshold", value: job.jobThreshold.formatted(.percent))
                }
                if !row.subtype_breakdown.isEmpty {
                    Section("Subtype classification") {
                        SubtypeProbabilityChart(probabilities: row.subtype_breakdown, uncertain: row.stage2_needs_review == true)
                        if row.stage2_method == "multiscale" {
                            Label("Multi-crop average", systemImage: "square.grid.2x2")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Picker("Review", selection: Binding(get: { job.rowReviews[row.id]?.status ?? "unreviewed" }, set: { job.setRowReview(row.id, status: $0) })) {
                        Text("Unreviewed").tag("unreviewed")
                        Text("Reviewed").tag("reviewed")
                        Text("Follow-up").tag("follow-up")
                    }
                    if let reasons = row.review_reasons, !reasons.isEmpty {
                        Text(reasons.joined(separator: "; ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    DisclosureGroup("Inference details") {
                        LabeledContent("Backend", value: row.backend)
                        LabeledContent("Stage 1", value: String(format: "%.1f ms", row.stage1_ms))
                        LabeledContent("Stage 2", value: row.is_cancerous ? String(format: "%.1f ms", row.stage2_ms) : "Skipped")
                        if let qc = row.qc_status { LabeledContent("Quality", value: qc) }
                        Text(job.modelDetails).font(.caption).textSelection(.enabled)
                    }
                }
            }
            if job.mode == "wsi" { slideInspector }
            if !job.failures.isEmpty {
                Section("Files requiring attention") {
                    ForEach(job.failures, id: \.file) { failure in
                        Text("\(URL(fileURLWithPath: failure.file).lastPathComponent): \(failure.error)")
                            .font(.caption).textSelection(.enabled)
                    }
                    Button("Retry Failed Files Only") { job.run(resuming: true, retryFailed: true) }.disabled(job.isRunning)
                }
            }
            if job.output != nil {
                Section {
                    DisclosureGroup("Analysis notes") {
                        TextEditor(text: $job.notes).frame(height: 100)
                            .accessibilityIdentifier("case-notes").onChange(of: job.notes) { job.saveNotes() }
                        Toggle("Session reviewed", isOn: $job.reviewed).onChange(of: job.reviewed) { job.saveReview() }
                    }
                    DisclosureGroup("Runtime log", isExpanded: $job.showingLog) {
                        Text(job.log.isEmpty ? "No runtime output." : job.log)
                            .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    }
                }
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
    }

    @ViewBuilder private var slideInspector: some View {
        if !job.slideSummary.isEmpty {
            Section("Slide summary") {
                ForEach(job.slideSummary.keys.sorted(), id: \.self) { key in
                    LabeledContent(key.replacingOccurrences(of: "_", with: " ").capitalized, value: job.slideSummary[key] ?? "")
                }
            }
        }
        if !job.tiles.isEmpty {
            Section {
                DisclosureGroup("Spatial tile map") {
                    Chart(job.tiles.filter { $0.probability != nil }) { tile in
                        RectangleMark(xStart: .value("Column", tile.column), xEnd: .value("Column", tile.column + 1), yStart: .value("Row", tile.row), yEnd: .value("Row", tile.row + 1))
                            .foregroundStyle(by: .value("Cancer probability", tile.probability ?? 0))
                    }
                    .chartForegroundStyleScale(range: [.blue, .yellow, .red])
                    .chartXSelection(value: $selectedColumn)
                    .chartYSelection(value: $selectedRow)
                    .frame(height: 200)
                    .accessibilityLabel("Slide tile probability map")
                    .accessibilityHint("Use the tile picker below for keyboard selection.")
                    .onChange(of: selectedColumn) { selectMapTile() }
                    .onChange(of: selectedRow) { selectMapTile() }
                }
            }
        }
        if !job.tiles.isEmpty {
            Section("Inspect original tiles") {
                Picker("Tile", selection: $selectedTile) {
                    Text("Select a tile").tag(nil as Int?)
                    ForEach(job.tiles) { tile in
                        Text("Row \(tile.row + 1), column \(tile.column + 1) · \(tile.statusLabel)").tag(Optional(tile.id))
                    }
                }.onChange(of: selectedTile) { loadTilePreview() }
                if let tile = job.tiles.first(where: { $0.id == selectedTile }) {
                    if let tilePreview { Image(nsImage: tilePreview).resizable().scaledToFit() }
                    LabeledContent("Pixel coordinates", value: "\(tile.x), \(tile.y)")
                    LabeledContent("Cancer probability", value: tile.probability?.formatted(.percent) ?? "Not inferred")
                    LabeledContent("Subtype", value: tile.subtype)
                }
            }
        }
    }

    private var setupPanel: some View {
            Form {
                Section("Analysis") {
                    if !singleTile {
                        Picker("Input type", selection: Binding(get: { job.mode }, set: { job.mode = $0; job.input = nil; job.clearPresentation() })) {
                            Text("Single tile").tag("tile")
                            Text("Image folder").tag("batch")
                            Text("Whole slide").tag("wsi")
                        }
                        .disabled(job.process != nil).accessibilityIdentifier("analysis-mode")
                        Button("Choose Input…", systemImage: "folder") { chooseInput() }.disabled(job.process != nil).accessibilityIdentifier("choose-input")
                        if let input = job.input { Label(input.lastPathComponent, systemImage: "doc").font(.caption).lineLimit(2).help(input.path) }
                    }
                    Picker("Backend", selection: $job.backend) {
                        Text("Automatic").tag("auto")
                        Text("MLX").tag("mlx")
                        Text("ONNX Runtime").tag("onnx")
                        Text("PyTorch").tag("pytorch")
                    }.disabled(job.process != nil).accessibilityIdentifier("analysis-backend")
                    if job.mode == "wsi" { Text("Whole-slide processing uses the selected cascade backend.").font(.caption).foregroundStyle(.secondary) }
                    Slider(value: $job.threshold, in: 0...1) { Text("Threshold") }.disabled(job.process != nil)
                    HStack {
                        Text(job.threshold, format: .percent).monospacedDigit()
                        Spacer()
                        Button("Default · 15%") { job.threshold = 0.15 }.disabled(job.process != nil)
                    }
                    Toggle("Stain normalization", isOn: $job.stain).disabled(job.process != nil)
                }
                Section {
                    Text("Missing default weights download from Hugging Face on first analysis or runtime check. Images stay on your Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                    DisclosureGroup("Runtime configuration") {
                    HStack { TextField("Project folder", text: $job.project); Button("Choose…") { chooseRuntimePath(\.project, directory: true) } }
                    HStack { TextField("Python executable", text: $job.python); Button("Choose…") { chooseRuntimePath(\.python) } }
                    HStack { TextField("Stage 1 MLX bundle (optional)", text: $job.stage1Bundle); Button("Choose…") { chooseRuntimePath(\.stage1Bundle) } }
                    HStack { TextField("Stage 2 MLX bundle (optional)", text: $job.stage2Bundle); Button("Choose…") { chooseRuntimePath(\.stage2Bundle) } }
                    HStack { TextField("Operating profile JSON (optional)", text: $job.profilePath); Button("Choose…") { chooseRuntimePath(\.profilePath) } }
                    TextField("Profile name (optional)", text: $job.profileName)
                    Text("Profiles must match the loaded model fingerprint. A selected profile determines the decision threshold.").font(.caption).foregroundStyle(.secondary)
                    Button("Check Runtime and Models") { job.preflight() }.disabled(job.isRunning || job.preflightRunning)
                    if job.output != nil {
                        Button("Use Runtime for Saved Session") { job.rebindRuntime() }.disabled(job.isRunning || job.preflightRunning)
                        Text("Verifies identical model files before relocating a saved session to this Python environment.").font(.caption).foregroundStyle(.secondary)
                    }
                    if job.preflightRunning { ProgressView() }
                    if !job.preflightReport.isEmpty { Text(job.preflightReport).font(.caption).textSelection(.enabled) }
                    Text("Select the Python environment containing your installed Aegis dependencies and model weights.").font(.caption).foregroundStyle(.secondary)
                }
                }
                Section("Session") {
                    Text(job.message).font(.callout).textSelection(.enabled).accessibilityIdentifier("analysis-status")
                    if let settings = job.activeSettings {
                        LabeledContent("Active backend", value: settings.backend.uppercased())
                    }
                    if let effective = job.effectiveThreshold {
                        LabeledContent("Effective threshold", value: effective.formatted(.percent))
                    }
                    if job.process == nil, let output = job.output, !FileManager.default.fileExists(atPath: output.appendingPathComponent("complete.json").path) {
                        Button("Resume Saved Job", systemImage: "play") { job.run(resuming: true) }.accessibilityIdentifier("resume-job")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
    }

    private func exportCSV(_ directory: URL) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "aegis-results.csv"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            let data = try Data(contentsOf: directory.appendingPathComponent("results.csv"))
            try data.write(to: destination, options: .atomic)
            job.message = "CSV saved to \(destination.lastPathComponent)"
        } catch { job.message = error.localizedDescription }
    }

    private func openRequestedSource() {
        guard let mode = job.requestedInputMode else { return }
        job.requestedInputMode = nil
        guard !job.isRunning else { return }
        chooseInput(mode: mode)
    }

    private var visibleRows: [AnalysisRow] {
        (reviewFirst ? job.reviewRows : job.rows).filter { row in
            (!flaggedOnly || ((row.needs_review ?? false) && job.rowReviews[row.id]?.status != "reviewed")) &&
            (search.isEmpty || row.file_name.localizedCaseInsensitiveContains(search))
        }
    }

    private func resetSourceView() {
        selectedID = nil
        search = ""
        flaggedOnly = false
        layer = "thumbnail"
        selectedTile = nil
        tilePreview = nil
        resultsPresented = true
        job.message = "Ready to analyze"
    }

    private let imageExtensions = ["png", "jpg", "jpeg", "tif", "tiff", "bmp", "webp"]

    private func chooseInput(mode: String? = nil) {
        let requestedMode = mode ?? job.mode
        let panel = NSOpenPanel()
        if requestedMode == "tile" {
            panel.allowedContentTypes = imageExtensions.compactMap { UTType(filenameExtension: $0) }
            panel.prompt = "Choose Image"
        }
        panel.canChooseDirectories = requestedMode == "batch"
        panel.canChooseFiles = requestedMode != "batch"
        if panel.runModal() == .OK {
            job.clearPresentation(); job.mode = requestedMode; job.input = panel.url
            resetSourceView()
        }
    }

    private func selectMapTile() {
        guard let x = selectedColumn, let y = selectedRow else { return }
        selectedTile = job.tiles.first { $0.column == Int(x) && $0.row == Int(y) }?.id
    }

    private func loadTilePreview() {
        guard let tile = job.tiles.first(where: { $0.id == selectedTile }), let input = job.input, let output = job.output,
              let script = Bundle.module.url(forResource: "workstation", withExtension: "py") else { return }
        tilePreview = nil
        let previewDirectory = output.appendingPathComponent("inspection-\(tile.id)")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: job.activeSettings?.python ?? job.python)
        task.arguments = [script.path, "--project", job.activeSettings?.project ?? job.project, "--input", input.path, "--output", previewDirectory.path, "--mode", "inspect", "--tile-x", String(tile.x), "--tile-y", String(tile.y)]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { task in
            let succeeded = task.terminationStatus == 0
            Task { @MainActor in
                guard selectedTile == tile.id else { return }
                tilePreview = succeeded ? NSImage(contentsOf: previewDirectory.appendingPathComponent("selected-tile.png")) : nil
                if !succeeded { job.message = "The original tile could not be loaded. Check that the slide still exists." }
            }
        }
        do { try task.run() } catch { job.message = error.localizedDescription }
    }

    private func chooseRuntimePath(_ keyPath: ReferenceWritableKeyPath<AnalysisJobController, String>, directory: Bool = false) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = directory; panel.canChooseFiles = !directory
        if panel.runModal() == .OK, let url = panel.url { job[keyPath: keyPath] = url.path }
    }

    private func relinkSource() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = job.mode == "batch"; panel.canChooseFiles = job.mode != "batch"
        if panel.runModal() == .OK, let source = panel.url { job.relink(to: source) }
    }
    private func saveExports(_ directory: URL) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        job.transferSession(from: directory, to: destination.appendingPathComponent("Aegis-\(UUID().uuidString)"), importing: false)
    }
    private func importSession() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        guard panel.runModal() == .OK, let source = panel.url else { return }
        job.transferSession(from: source, to: SavedSession.root.appendingPathComponent(UUID().uuidString), importing: true)
    }
}
