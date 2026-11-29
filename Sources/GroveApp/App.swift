import AppKit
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
    @Environment(\.colorScheme) private var colorScheme
    @State private var folder: URL?
    @State private var rows: [Proposal] = []
    @State private var batches: [Batch] = []
    @State private var included = Set<String>()
    @State private var page = "Inbox"
    @State private var query = ""
    @State private var historyQuery = ""
    @State private var busy = false
    @State private var operationDescription = "Reading workspace…"
    @State private var problem: String?
    @State private var problemCameFromModel = false
    @State private var model = LocalModel.builtin
    @State private var models = false
    @State private var scanner = ScanSession()
    @State private var confirm = false
    var accent: Color {
        colorScheme == .dark
            ? Color(red: 0.38, green: 0.72, blue: 0.52)
            : Color(red: 0.19, green: 0.39, blue: 0.29)
    }
    var ready: [Proposal] { rows.filter { included.contains($0.id) && $0.shelf != .review } }
    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                Label("Folio Grove", systemImage: "leaf.fill").font(.system(size: 23, weight: .semibold, design: .serif)).foregroundStyle(accent).padding(.vertical, 22)
                ForEach(["Inbox","Needs review","History"], id: \.self) { item in
                    Button { page = item; query = "" } label: {
                        HStack { Image(systemName: item == "History" ? "clock.arrow.circlepath" : item == "Inbox" ? "tray" : "eyeglasses"); Text(item); Spacer()
                            if item == "Needs review" { Text(String(rows.filter { $0.shelf == .review }.count)).monospacedDigit() }
                        }.padding(9).foregroundStyle(Color(nsColor: .labelColor)).background(page == item ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button { models = true } label: { Label(model.rawValue, systemImage: "cpu") }
                Button("Choose folder…", systemImage: "folder.badge.plus", action: choose).keyboardShortcut("o")
            }.padding(16).frame(minWidth: 170, idealWidth: 200, maxWidth: 220).background(Color(nsColor: .controlBackgroundColor))
            VStack(alignment: .leading, spacing: 14) {
                if let folder {
                    Label(folder.lastPathComponent, systemImage: "folder.fill").font(.headline).foregroundStyle(.secondary)
                    HStack { Text(page).font(.system(size: 38, weight: .medium, design: .serif)); Spacer(); Button("Refresh", systemImage: "arrow.clockwise") { load(folder) }.keyboardShortcut("r") }
                    if page == "History" { historyView }
                    else {
                        TextField("Filter by name or collection", text: $query).textFieldStyle(.roundedBorder)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach($rows) { $row in
                                    if (page == "Inbox" || row.shelf == .review) && (query.isEmpty || [row.name,row.original,row.shelf.rawValue].joined(separator: " ").localizedCaseInsensitiveContains(query)) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Image(systemName: symbol(for: row.original)).frame(width: 20).foregroundStyle(accent)
                                                Toggle("Select", isOn: Binding(get: { included.contains(row.id) }, set: { if $0 { included.insert(row.id) } else { included.remove(row.id) } }))
                                                    .labelsHidden().fixedSize().accessibilityLabel("Select").disabled(row.shelf == .review)
                                                TextField("Proposed filename", text: $row.name).font(.headline).frame(minWidth: 150, maxWidth: .infinity).layoutPriority(1)
                                                Picker("Collection", selection: $row.shelf) { ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().accessibilityLabel("Collection").frame(width: 135)
                                                Menu {
                                                    Button("Open") { open(row) }
                                                    Button("Reveal in Finder") { reveal(row) }
                                                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Source").menuStyle(.borderlessButton)
                                            }
                                            Text(row.original).font(.system(.caption, design: .monospaced))
                                            Text(row.reason).font(.caption).foregroundStyle(.secondary)
                                        }.padding(.vertical, 10)
                                        .onChange(of: row.shelf) { _, shelf in
                                            if shelf == .review { included.remove(row.id) }
                                            else { included.insert(row.id) }
                                        }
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
                    VStack(alignment: .leading, spacing: 18) {
                        if let art = Bundle.main.url(forResource: "FilingDesk", withExtension: "png").flatMap({ NSImage(contentsOf: $0) }) {
                            Image(nsImage: art).resizable().scaledToFit().frame(maxWidth: 420, maxHeight: 220).accessibilityHidden(true)
                        } else {
                            Image(systemName: "folder.badge.gearshape").font(.system(size: 58, weight: .light)).foregroundStyle(accent)
                        }
                        Text("Your filing desk").font(.system(size: 48, weight: .medium, design: .serif))
                        Text("Review names and collections for the loose files in a folder. Nothing moves until you choose File selected.").foregroundStyle(.secondary).frame(maxWidth: 480, alignment: .leading)
                        HStack { Button("Choose folder…", action: choose).buttonStyle(.borderedProminent); Button("Try sample files") { do { load(try Sample.create()) } catch { problem = error.localizedDescription } } }
                    }
                    Spacer()
                }
            }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .tint(accent).disabled(busy)
        .overlay { if busy { ProgressView(operationDescription).controlSize(.large).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).accessibilityAddTraits(.updatesFrequently) } }
        .alert(problemCameFromModel ? "Local reader needs attention" : "Workspace needs attention", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            if problemCameFromModel { Button("Reader controls") { models = true } }
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
        .confirmationDialog("Move \(ready.count) selected files?", isPresented: $confirm) { Button("Move \(ready.count) files") { mutate { try Library.apply(ready, in: $0) } } }
        .sheet(isPresented: $models) { VStack(alignment: .leading, spacing: 16) {
            Text("Local reader").font(.title)
            Picker("Engine", selection: $model) { ForEach(LocalModel.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            Text("Kev scores collection choices locally. Start it here; the first run downloads weights.").textSelection(.enabled)
            Button("Start Kev runtime", systemImage: "play.fill", action: launchKev)
            Text("Qwen suggests titles and collections. Start Ollama on this Mac before downloading.")
            Button("Download Qwen 1.5B via Ollama") { downloadQwen() }
            HStack { Spacer(); Button("Done") { models = false; if let folder { load(folder) } }.keyboardShortcut(.defaultAction) }
        }.frame(width: 420).padding(24) }
    }
    var historyView: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            if filteredBatches.isEmpty { ContentUnavailableView(historyQuery.isEmpty ? "No filed batches" : "No matching history", systemImage: "clock.arrow.circlepath", description: Text(historyQuery.isEmpty ? "Filed batches will appear here." : "Search by filename or collection.")) }
            ForEach(filteredBatches) { batch in
                GroupBox { VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(batch.date.formatted()).font(.headline); Spacer(); Button("Undo batch") { mutate { try Library.undo($0, batch: batch.id) } } }
                    ForEach(batch.files.filter { matches($0, query: historyQuery) }) { file in Text(file.original + " → " + file.shelf.rawValue + "/" + file.name).font(.caption).textSelection(.enabled) }
                }.padding(4) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading) }
        .searchable(text: $historyQuery, prompt: "Search filed history")
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }
    func symbol(for name: String) -> String {
        switch URL(fileURLWithPath: name).pathExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "jpg", "jpeg", "png", "heic", "tiff", "webp": "photo"
        case "wav", "mp3", "aiff", "m4a", "flac": "waveform"
        case "mov", "mp4", "mkv": "film"
        case "zip", "gz", "7z", "tar": "archivebox"
        default: "doc.text"
        }
    }
    func matches(_ proposal: Proposal, query: String) -> Bool {
        query.isEmpty || [proposal.name, proposal.original, proposal.shelf.rawValue].joined(separator: " ").localizedCaseInsensitiveContains(query)
    }
    var filteredBatches: [Batch] {
        batches.reversed().filter { historyQuery.isEmpty || $0.date.formatted().localizedCaseInsensitiveContains(historyQuery) || $0.files.contains { matches($0, query: historyQuery) } }
    }
    func sourceURL(for proposal: Proposal) -> URL? {
        guard let folder else { return nil }
        let url = folder.appendingPathComponent(proposal.original)
        guard FileManager.default.fileExists(atPath: url.path) else { show(GroveError("The source file is no longer in this folder: " + proposal.original)); return nil }
        return url
    }
    func open(_ proposal: Proposal) { if let url = sourceURL(for: proposal) { NSWorkspace.shared.open(url) } }
    func reveal(_ proposal: Proposal) { if let url = sourceURL(for: proposal) { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    func mutate(_ action: (URL) throws -> Void) {
        guard let folder else { return }
        do { try action(folder) } catch { show(error) }
        load(folder)
    }
    func load(_ url: URL) {
        let engine = model
        folder = url; busy = true; rows = []; batches = []; included = []
        operationDescription = engine == .builtin ? "Reading workspace…" : "Reading with " + engine.rawValue + "…"
        Task {
            defer { busy = false }
            do {
                batches = try Library.history(url)
                rows = try await scanner.scan(url, model: engine)
                included = Set(rows.filter { $0.shelf != .review }.map(\.id))
            } catch { show(error, model: engine != .builtin) }
        }
    }
    func downloadQwen() {
        models = false; operationDescription = "Downloading Qwen 1.5B…"; busy = true
        Task { defer { busy = false }; do { try await LocalModel.downloadQwen() } catch { show(error, model: true) } }
    }
    func launchKev() {
        let files = FileManager.default
        let bundled = Bundle.main.url(forResource: "serve-kev", withExtension: "command")
        let source = URL(fileURLWithPath: files.currentDirectoryPath).appendingPathComponent("scripts/serve-kev")
        if let bundled, files.fileExists(atPath: bundled.path) {
            let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
            NSWorkspace.shared.open([bundled], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        guard files.fileExists(atPath: source.path) else {
            show(GroveError("Could not find the bundled serve-kev.command or this checkout’s scripts/serve-kev."), model: true); return
        }
        do {
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/bin/zsh"); process.arguments = [source.path]
            try process.run()
        } catch { show(error, model: true) }
    }
    func show(_ error: Error, model: Bool = false) { problem = error.localizedDescription; problemCameFromModel = model }
}
