import Observation
import SwiftUI

public struct AegisAppShell: View {
    @Bindable public var state: AegisAppState
    @SceneStorage("aegis.demonstrationsExpanded") private var demonstrationsExpanded = false
    var job: AnalysisJobController

    public var body: some View {
        @Bindable var state = state
        NavigationSplitView {
            List(selection: $state.selectedDestination) {
                Section {
                    navigationRow(.tileAnalysis)
                    navigationRow(.fileAnalysis)
                    navigationRow(.savedAnalyses)
                }
                Section {
                    DisclosureGroup("Demonstrations", isExpanded: $demonstrationsExpanded) {
                        navigationRow(.tileDemo)
                        navigationRow(.batchScan)
                        navigationRow(.wsiScan)
                        navigationRow(.runtimeDiagnostics)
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
                case .savedAnalyses:
                    SavedSessionsView(embedded: true) { directory in
                        job.restore(directory)
                        state.selectedDestination = .fileAnalysis
                    }
                case .tileAnalysis: PythonWorkspace(job: job, singleTile: true)
                case .tileDemo: SingleTileWorkspace(state: state)
                case .batchScan: BatchScanWorkspace(state: state)
                case .wsiScan: WSIWorkspace(state: state)
                case .runtimeDiagnostics: RuntimeBenchmarkView(state: state)
                }
            }
            .navigationTitle(state.selectedDestination?.title ?? "Analyze Files")
            .navigationSubtitle([AegisDestination.tileAnalysis, .fileAnalysis, .savedAnalyses].contains(state.selectedDestination ?? .fileAnalysis) ? "" : "Demonstration · simulated output")
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        }
        .navigationSplitViewStyle(.balanced)
        .background(WorkspaceSurface().ignoresSafeArea())
    }

    private func navigationRow(_ destination: AegisDestination) -> some View {
        Label(destination.title, systemImage: destination.symbol).tag(destination)
    }
}
