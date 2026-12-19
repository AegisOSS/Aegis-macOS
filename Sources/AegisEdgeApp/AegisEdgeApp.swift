import SwiftUI
import AppKit

enum AegisIcon {
    static func image(dark: Bool) -> NSImage? {
        guard let url = Bundle.module.url(forResource: dark ? "Dark" : "Default", withExtension: "png", subdirectory: "Icons") else { return nil }
        return NSImage(contentsOf: url)
    }
}

// MARK: - App Delegate (forces a real foreground app when run from a Swift Package)

final class AppDelegate: NSObject, NSApplicationDelegate {
    var jobController: AnalysisJobController?

    func applicationWillTerminate(_ notification: Notification) {
        jobController?.cancel()
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Make sure the first window comes to the front
        DispatchQueue.main.async {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

// MARK: - App Entry Point

@main
public struct AegisEdgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.colorScheme) private var appearance
    @State private var state = AegisAppState()
    @State private var job = AnalysisJobController()

    public init() {}

    public var body: some Scene {
        Window("Aegis Edge", id: "main") {
            AegisAppShell(state: state, job: job)
                .onAppear { appDelegate.jobController = job }
                .onChange(of: appearance, initial: true) { _, scheme in
                    // Bundled launches use the Icon Composer catalog in Finder and the Dock.
                    guard Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") == nil else { return }
                    if let icon = AegisIcon.image(dark: scheme == .dark) {
                        NSApp.applicationIconImage = icon
                    }
                }
                .frame(minWidth: 1060, minHeight: 700)
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .commands {
            SidebarCommands()

            CommandGroup(replacing: .newItem) {
                Button("Open Image…") {
                    state.selectedDestination = .tileAnalysis
                    job.requestedInputMode = "tile"
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(job.isRunning)

                Button("Open Image Folder…") {
                    state.selectedDestination = .fileAnalysis
                    job.requestedInputMode = "batch"
                }
                .keyboardShortcut("o", modifiers: [.command, .option])
                .disabled(job.isRunning)

                Button("Open Whole Slide…") {
                    state.selectedDestination = .fileAnalysis
                    job.requestedInputMode = "wsi"
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(job.isRunning)
            }

            CommandMenu("Cascade") {
                Button("Generate Cascade Sample") {
                    state.runSingleTileCascade()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(state.isScanning)

                Button("Generate Batch Sample") {
                    state.startBatchScan()
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(state.isBatchScanning)

                Button("Regenerate Sample WSI Map") {
                    state.runWSIScan()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(state.isWSIScanning)

                Divider()

                Button("Toggle High-Recall Mode (0.15)") {
                    state.highRecallMode.toggle()
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            }

            CommandMenu("Workspaces") {
                Button("Analyze Files") { state.selectedDestination = .fileAnalysis }
                .keyboardShortcut("1", modifiers: .command)

                Button("Single Tile Inspection") {
                    state.selectedDestination = .tileAnalysis
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Batch Directory Scanner") {
                    state.selectedDestination = .batchScan
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("Gigapixel WSI Scanner") {
                    state.selectedDestination = .wsiScan
                }
                .keyboardShortcut("4", modifiers: .command)

                Button("Edge Runtime & Benchmarks") {
                    state.selectedDestination = .runtimeDiagnostics
                }
                .keyboardShortcut("6", modifiers: .command)
            }
        }
    }
}
