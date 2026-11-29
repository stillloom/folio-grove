import SwiftUI
import GroveCore
import GroveReader

@main struct GroveApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene { Window("Folio Grove", id: "workspace") { Workspace().frame(minWidth: 830, minHeight: 520) }.defaultSize(width: 1080, height: 700) }
}
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct Workspace: View {
    @State private var folder: URL?
    @State private var rows: [Proposal] = []
    @State private var batches: [Batch] = []
    @State private var included = Set<String>()
    @State private var page = "Inbox"
    @State private var query = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var model = LocalModel.builtin
    @State private var models = false
    @State private var confirm = false
    let accent = Color(red: 0.19, green: 0.39, blue: 0.29)
    var ready: [Proposal] { rows.filter { included.contains($0.id) && $0.shelf != .review } }
    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                Label("Folio Grove", systemImage: "leaf.fill").font(.system(size: 23, weight: .semibold, design: .serif)).foregroundStyle(accent).padding(.vertical, 22)
                ForEach(["Inbox","Needs review","History"], id: \.self) { item in
                    Button { page = item; query = "" } label: {
                        HStack { Image(systemName: item == "History" ? "clock.arrow.circlepath" : item == "Inbox" ? "tray" : "eyeglasses"); Text(item); Spacer()
                            if item == "Needs review" { Text(String(rows.filter { $0.shelf == .review }.count)).monospacedDigit() }
                        }.padding(9).background(page == item ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button { models = true } label: { Label(model.rawValue, systemImage: "cpu") }
                Button("Choose folder…", systemImage: "folder.badge.plus", action: choose).keyboardShortcut("o")
            }.padding(16).frame(minWidth: 170, idealWidth: 190).background(Color(nsColor: .controlBackgroundColor))
            VStack(alignment: .leading, spacing: 14) {
                if let folder {
                    Label(folder.lastPathComponent, systemImage: "folder").foregroundStyle(.secondary)
                    HStack { Text(page).font(.system(size: 38, design: .serif)); Spacer(); Button("Refresh", systemImage: "arrow.clockwise") { load(folder) } }
                    if page == "History" { historyView }
                    else {
                        TextField("Filter by name or collection", text: $query).textFieldStyle(.roundedBorder)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach($rows) { $row in
                                    if (page == "Inbox" || row.shelf == .review) && (query.isEmpty || [row.name,row.original,row.shelf.rawValue].joined(separator: " ").localizedCaseInsensitiveContains(query)) {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack {
                                                Toggle("Include " + row.original, isOn: Binding(get: { included.contains(row.id) }, set: { if $0 { included.insert(row.id) } else { included.remove(row.id) } })).labelsHidden().disabled(row.shelf == .review)
                                                TextField("Proposed filename", text: $row.name).font(.headline)
                                                Picker("Collection", selection: $row.shelf) { ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 140)
                                            }
                                            Text(row.original).font(.system(.caption, design: .monospaced))
                                            Text(row.reason).font(.caption).foregroundStyle(.secondary)
                                        }.padding(.vertical, 10)
                                        Divider()
                                    }
                                }
                            }
                            if rows.isEmpty || (page == "Needs review" && !rows.contains(where: { $0.shelf == .review })) { Text("No files to review.").padding() }
                        }
                        HStack { Text("\(ready.count) selected across this folder").foregroundStyle(.secondary); Spacer(); Button("File selected…") { confirm = true }.buttonStyle(.borderedProminent).disabled(ready.isEmpty) }
                    }
                } else {
                    Spacer()
                    VStack(alignment: .leading, spacing: 16) {
                        Image(systemName: "folder.badge.gearshape").font(.system(size: 58, weight: .light)).foregroundStyle(accent)
                        Text("Your filing desk").font(.system(size: 48, design: .serif))
                        Text("Review names and collections for the loose files in a folder.").foregroundStyle(.secondary)
                        HStack { Button("Choose folder…", action: choose).buttonStyle(.borderedProminent); Button("Try sample files") { do { load(try Sample.create()) } catch { problem = error.localizedDescription } } }
                    }
                    Spacer()
                }
            }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .tint(accent).disabled(busy)
        .overlay { if busy { ProgressView("Reading workspace…").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .alert("Workspace needs attention", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") { problem = nil } } message: { Text(problem ?? "") }
        .confirmationDialog("Move \(ready.count) selected files?", isPresented: $confirm) { Button("Move \(ready.count) files") { mutate { try Library.apply(ready, in: $0) } } }
        .sheet(isPresented: $models) { VStack(alignment: .leading, spacing: 16) {
            Text("Local reader").font(.title)
            Picker("Engine", selection: $model) { ForEach(LocalModel.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            Text("Kev scores collection choices. Start its local runtime from the project with scripts/serve-kev. The first run downloads the weights.").textSelection(.enabled)
            Text("Qwen suggests titles and collections. Start Ollama on this Mac before downloading.")
            Button("Download Qwen 1.5B via Ollama") { models = false; busy = true; Task { defer { busy = false }; do { try await LocalModel.downloadQwen() } catch { problem = error.localizedDescription } } }
            HStack { Spacer(); Button("Done") { models = false; if let folder { load(folder) } }.keyboardShortcut(.defaultAction) }
        }.frame(width: 420).padding(24) }
    }
    var historyView: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            if batches.isEmpty { Text("Filed batches will appear here.").foregroundStyle(.secondary) }
            ForEach(batches.reversed()) { batch in
                GroupBox { VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(batch.date.formatted()).font(.headline); Spacer(); Button("Undo batch") { mutate { try Library.undo($0, batch: batch.id) } } }
                    ForEach(batch.files) { file in Text(file.original + " → " + file.shelf.rawValue + "/" + file.name).font(.caption).textSelection(.enabled) }
                }.padding(4) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading) }
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }
    func mutate(_ action: (URL) throws -> Void) {
        guard let folder else { return }
        do { try action(folder) } catch { problem = error.localizedDescription }
        load(folder)
    }
    func load(_ url: URL) {
        let engine = model
        folder = url; busy = true; rows = []; batches = []; included = []
        Task {
            defer { busy = false }
            do {
                batches = try Library.history(url)
                rows = try await Reader.scan(url, model: engine)
                included = Set(rows.filter { $0.shelf != .review }.map(\.id))
            } catch { problem = error.localizedDescription }
        }
    }
}
