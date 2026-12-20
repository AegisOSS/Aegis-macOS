import Observation
import SwiftUI
import AppKit

public struct AegisAppShell: View {
    @Bindable public var state: AegisAppState
    @SceneStorage("aegis.demonstrationsExpanded") private var demonstrationsExpanded = false
    var job: AnalysisJobController
    var evaluation: EvaluationController

    public var body: some View {
        @Bindable var state = state
        NavigationSplitView {
            List(selection: $state.selectedDestination) {
                Section {
                    navigationRow(.fileAnalysis)
                    navigationRow(.batchScan)
                    navigationRow(.evaluation)
                    navigationRow(.savedAnalyses)
                    navigationRow(.runtimeDiagnostics)
                }
                Section {
                    Button {
                        withAnimation(.snappy(duration: 0.16)) { demonstrationsExpanded.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(demonstrationsExpanded ? 90 : 0))
                            Text("Demonstrations")
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Demonstrations")
                    .accessibilityValue(demonstrationsExpanded ? "Expanded" : "Collapsed")
                    if demonstrationsExpanded {
                        navigationRow(.wsiScan)
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            Group {
                switch state.selectedDestination ?? .fileAnalysis {
                case .fileAnalysis: PythonWorkspace(job: job)
                case .batchScan: BatchAnalysisView(job: job)
                case .evaluation: EvaluationWorkspace(controller: evaluation, job: job)
                case .savedAnalyses:
                    SavedSessionsView(embedded: true) { directory in
                        job.restore(directory)
                        state.selectedDestination = .fileAnalysis
                    }
                case .wsiScan: WSIWorkspace(state: state)                case .runtimeDiagnostics: RuntimeBenchmarkView(job: job)
                }
            }
            .navigationTitle(state.selectedDestination?.title ?? "Analyze Files")
            .navigationSubtitle(state.selectedDestination == .wsiScan ? "Demonstration · simulated output" : "")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Toggle Sidebar", systemImage: "sidebar.leading") {
                        NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
                    }
                    .help("Show or hide the sidebar")
                }
            }

        }
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing: .sidebarToggle)
        .background(WorkspaceSurface().ignoresSafeArea())
    }

    private func navigationRow(_ destination: AegisDestination) -> some View {
        Label(destination.title, systemImage: destination.symbol).tag(destination)
    }
}
