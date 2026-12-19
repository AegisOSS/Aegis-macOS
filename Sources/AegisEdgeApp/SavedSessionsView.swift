import SwiftUI
import Darwin
import AppKit

struct SessionLibraryItem: Identifiable, Sendable {
    var id: URL { directory }
    let directory: URL
    let session: SavedSession
    let status: String
    let reviewed: Bool
    var name: String { URL(fileURLWithPath: session.input).lastPathComponent }
}

enum SessionArchive {
    static func read(_ directory: URL) throws -> SavedSession {
        let session = try JSONDecoder().decode(SavedSession.self, from: Data(contentsOf: directory.appendingPathComponent("session.json")))
        guard session.version == 1 else { throw CocoaError(.coderReadCorrupt, userInfo: [NSLocalizedDescriptionKey: "Unsupported session schema \(session.version). Original files were preserved."]) }
        return session
    }
    static func list(_ root: URL) -> [SessionLibraryItem] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).compactMap { directory in
            guard let session = try? read(directory) else { return nil }
            let review = ((try? Data(contentsOf: directory.appendingPathComponent("review.json"))).flatMap { try? JSONDecoder().decode(SessionReview.self, from: $0) })?.reviewed ?? false
            var status = FileManager.default.fileExists(atPath: directory.appendingPathComponent("complete.json").path) ? "Complete" : "Interrupted"
            if let data = try? Data(contentsOf: directory.appendingPathComponent("status.json")), let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let state = value["state"] as? String {
                status = state.capitalized
                if ["running", "paused"].contains(state) {
                    let pid = value["worker_pid"] as? Int32
                    if let pid {
                        if kill(pid, 0) != 0 { status = "Interrupted" }
                    } else { status = "Interrupted" }
                }
            }
            if !FileManager.default.fileExists(atPath: session.input) { status += " · source missing" }
            return SessionLibraryItem(directory: directory, session: session, status: status, reviewed: review)
        }.sorted { $0.session.created > $1.session.created }
    }
}

struct SavedSessionsView: View {
    var embedded = false
    let select: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sessions: [SessionLibraryItem] = []
    @State private var search = ""
    @State private var unreviewedOnly = false
    private var filtered: [SessionLibraryItem] {
        sessions.filter { (!unreviewedOnly || !$0.reviewed) && (search.isEmpty || "\($0.name) \($0.status) \($0.session.backend) \($0.session.mode)".localizedCaseInsensitiveContains(search)) }
    }
    var body: some View {
        Group {
            if embedded { library }
            else {
                NavigationStack {
                    library.toolbar { Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
                }.frame(width: 700, height: 500)
            }
        }.task {
            sessions = await Task.detached { SessionArchive.list(SavedSession.root) }.value
        }
    }

    private var library: some View {
        List(filtered) { item in
            Button { select(item.directory) } label: {
                HStack(spacing: 14) {
                    Image(systemName: item.session.mode == "wsi" ? "square.3.layers.3d" : "photo.on.rectangle")
                        .font(.title2).foregroundStyle(.secondary).frame(width: 30)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.name).font(.headline).lineLimit(1)
                        Text("\(item.status) · \(item.session.backend.uppercased())")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if item.reviewed { Image(systemName: "checkmark.circle").foregroundStyle(.secondary).accessibilityLabel("Reviewed") }
                    Text(item.session.created, style: .date).font(.callout).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }.padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .contextMenu {
                Button("Open Analysis") { select(item.directory) }
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.directory]) }
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden)
        .overlay {
            if sessions.isEmpty {
                ContentUnavailableView("No saved analyses", systemImage: "clock", description: Text("Your completed and interrupted analyses will appear here."))
            } else if filtered.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: "Search analyses")
        .navigationTitle("Saved Analyses")
        .toolbar {
            Menu {
                Toggle("Unreviewed only", isOn: $unreviewedOnly)
            } label: { Label("Filter", systemImage: "line.3.horizontal.decrease") }
        }
    }
}
