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

private actor WatchPoller {
    private var watch: FolderWatch
    init(watch: FolderWatch) { self.watch = watch }
    func poll() throws -> WatchChanges? { try watch.poll() }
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
    @State private var confirmedFiles: [Proposal] = []
    @State private var watchEnabled = false
    @State private var autoFileEnabled = false
    @State private var watchTask: Task<Void, Never>?
    @State private var scanTask: Task<Void, Never>?
    @State private var workspaceGeneration = 0
    @State private var watchGeneration = 0
    @State private var editedNames = Set<String>()
    @State private var editedShelves = Set<String>()
    @State private var deselected = Set<String>()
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
                    watchControls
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
                                                Toggle("Select", isOn: Binding(get: { included.contains(row.id) }, set: { selected in
                                                    if selected { included.insert(row.id) } else { included.remove(row.id); deselected.insert(row.id) }
                                                }))
                                                    .labelsHidden().fixedSize().accessibilityLabel("Select").disabled(row.shelf == .review)
                                                TextField("Proposed filename", text: Binding(get: { row.name }, set: { name in
                                                    if name != row.name { editedNames.insert(row.id) }
                                                    row.name = name
                                                })).font(.headline).frame(minWidth: 150, maxWidth: .infinity).layoutPriority(1)
                                                Picker("Collection", selection: Binding(get: { row.shelf }, set: { shelf in
                                                    if shelf != row.shelf { editedShelves.insert(row.id) }
                                                    row.shelf = shelf
                                                    if shelf == .review { included.remove(row.id) } else { included.insert(row.id) }
                                                })) { ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().accessibilityLabel("Collection").frame(width: 135)
                                                Menu {
                                                    Button("Open") { open(row) }
                                                    Button("Reveal in Finder") { reveal(row) }
                                                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Source").menuStyle(.borderlessButton)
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
                        HStack { Text("\(ready.count) selected across this folder").foregroundStyle(.secondary); Spacer(); Button("File selected…") { confirmedFiles = ready; confirm = true }.buttonStyle(.borderedProminent).disabled(ready.isEmpty) }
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
        .confirmationDialog("Move \(confirmedFiles.count) selected files?", isPresented: $confirm) { Button("Move \(confirmedFiles.count) files") { mutate { try Library.apply(confirmedFiles, in: $0) } } }
        .onDisappear { watchEnabled = false; scanTask?.cancel(); stopWatching(clearAuto: true) }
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
    var watchControls: some View {
        HStack(spacing: 14) {
            Toggle("Watch folder for arrivals", isOn: Binding(get: { watchEnabled }, set: { enabled in
                watchEnabled = enabled
                if enabled { armWatch() } else { stopWatching(clearAuto: true) }
            }))
            .accessibilityIdentifier("watch-folder")
            Toggle("Automatically file safe arrivals", isOn: Binding(get: { autoFileEnabled }, set: { enabled in
                autoFileEnabled = enabled
                // A fresh baseline means arrivals seen in review-only mode cannot be filed later.
                if watchEnabled { armWatch() }
            }))
            .disabled(!watchEnabled)
            .accessibilityIdentifier("auto-file-arrivals")
            Text(autoFileEnabled && watchEnabled ? "New arrivals are filed only after they settle." : "New arrivals stay in review.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    var historyView: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            if filteredBatches.isEmpty { ContentUnavailableView(historyQuery.isEmpty ? "No filed batches" : "No matching history", systemImage: "clock.arrow.circlepath", description: Text(historyQuery.isEmpty ? "Filed batches will appear here." : "Search by filename or collection.")) }
            ForEach(filteredBatches) { batch in
                GroupBox { VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(batch.date.formatted()).font(.headline)
                        if batch.wasAutomatic { Text("Auto-filed").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Undo batch") { mutate(rebaselineWatch: true) { try Library.undo($0, batch: batch.id) } }
                    }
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
    func mutate(rebaselineWatch: Bool = false, _ action: (URL) throws -> Void) {
        guard let folder else { return }
        // Restored files must be a baseline before watching resumes. Ordinary moves only
        // remove files from the folder and do not need to discard pending arrivals.
        if rebaselineWatch { stopWatching() }
        workspaceGeneration &+= 1
        scanTask?.cancel()
        do { try action(folder) } catch { show(error) }
        load(folder)
    }
    func load(_ url: URL, stableArrivals: [String: Stamp] = [:], arrivalWatchGeneration: Int? = nil) {
        let engine = model
        let sameFolder = folder == url
        workspaceGeneration &+= 1
        let generation = workspaceGeneration
        scanTask?.cancel()
        if !sameFolder {
            stopWatching()
            watchEnabled = false
            autoFileEnabled = false
            rows = []
            batches = []
            included = []
            editedNames = []
            editedShelves = []
            deselected = []
        }
        folder = url; busy = true
        operationDescription = engine == .builtin ? "Reading workspace…" : "Reading with " + engine.rawValue + "…"
        let previous = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        let previouslyIncluded = included
        let priorNameEdits = editedNames
        let priorShelfEdits = editedShelves
        scanTask = Task {
            defer {
                if folder == url, workspaceGeneration == generation {
                    busy = false
                    if watchEnabled, watchTask == nil { armWatch() }
                }
            }
            do {
                async let history = Library.history(url)
                let scanned = try await scanner.scan(url, model: engine)
                guard !Task.isCancelled, folder == url, workspaceGeneration == generation else { return }
                let unchangedIDs = Set(scanned.compactMap { fresh in
                    previous[fresh.id]?.stamp == fresh.stamp ? fresh.id : nil
                })
                let merged = scanned.map { fresh -> Proposal in
                    guard let old = previous[fresh.id], old.stamp == fresh.stamp else { return fresh }
                    // Preserve exactly the current user choices for unchanged files, including
                    // user selection state, while accepting a real file replacement as fresh.
                    var result = fresh
                    if priorNameEdits.contains(old.id) { result.name = old.name }
                    if priorShelfEdits.contains(old.id) { result.shelf = old.shelf }
                    return result
                }
                let latestHistory = try await history
                guard !Task.isCancelled, folder == url, workspaceGeneration == generation else { return }
                batches = latestHistory
                rows = merged
                editedNames.formIntersection(unchangedIDs)
                editedShelves.formIntersection(unchangedIDs)
                deselected.formIntersection(unchangedIDs)
                included = Set(merged.compactMap { row in
                    guard row.shelf != .review else { return nil }
                    return previouslyIncluded.contains(row.id) || previous[row.id] == nil ? row.id : nil
                })
                guard watchEnabled, autoFileEnabled, !models, !confirm, !stableArrivals.isEmpty,
                      arrivalWatchGeneration == watchGeneration, model == engine,
                      folder == url, workspaceGeneration == generation else { return }
                let automatic = merged.filter {
                    stableArrivals[$0.original] == $0.stamp && $0.isAutoFileCandidate
                        && !editedNames.contains($0.id) && !editedShelves.contains($0.id) && !deselected.contains($0.id)
                }
                guard !automatic.isEmpty else { return }
                try Library.apply(automatic, in: url, automatically: true)
                guard !Task.isCancelled, folder == url, workspaceGeneration == generation else { return }
                batches = try Library.history(url)
                let automaticIDs = Set(automatic.map(\.id))
                rows.removeAll { automaticIDs.contains($0.id) }
                included.subtract(Set(automatic.map(\.id)))
                editedNames.subtract(Set(automatic.map(\.id)))
                editedShelves.subtract(Set(automatic.map(\.id)))
                deselected.subtract(Set(automatic.map(\.id)))
            } catch {
                guard !Task.isCancelled, folder == url, workspaceGeneration == generation else { return }
                show(error, model: engine != .builtin)
            }
        }
    }

    func armWatch() {
        guard watchEnabled, let folder else { return }
        stopWatching()
        let generation = watchGeneration
        watchTask = Task {
            do {
                let baseline = try await Task.detached(priority: .utility) { try FolderWatch(folder: folder) }.value
                let poller = WatchPoller(watch: baseline)
                guard watchEnabled, self.folder == folder, watchGeneration == generation else { return }
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(2))
                    guard watchEnabled, self.folder == folder, watchGeneration == generation else { return }
                    // Do not poll while we cannot consume the result: that would mark a
                    // stable arrival as announced while a confirmation is still on screen.
                    guard !busy, !confirm, !models, problem == nil else { continue }
                    if let changes = try await poller.poll() {
                        guard !Task.isCancelled, watchEnabled, self.folder == folder, watchGeneration == generation else { return }
                        load(folder, stableArrivals: changes.stable, arrivalWatchGeneration: generation)
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard watchGeneration == generation, watchEnabled, self.folder == folder else { return }
                watchEnabled = false
                autoFileEnabled = false
                watchTask = nil
                show(error)
            }
        }
    }

    func stopWatching(clearAuto: Bool = false) {
        watchGeneration &+= 1
        watchTask?.cancel()
        watchTask = nil
        if clearAuto { autoFileEnabled = false }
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
