import AppKit
import SwiftUI
import GroveCore
import GroveReader

@main struct GroveApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene { Window("Folio Grove", id: "workspace") { Workspace(finderSelections: delegate.finderSelections).frame(minWidth: 830, minHeight: 520) }.defaultSize(width: 1080, height: 700).commands { WorkspaceCommands() } }
}
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let finderSelections = FinderSelectionInbox()
    private lazy var finderService = FinderService { [weak self] request in
        self?.finderSelections.receive(request)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = finderService
        NSRegisterServicesProvider(finderService, "FolioGrove")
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
    @ObservedObject var finderSelections: FinderSelectionInbox
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var editingFile: String?
    @State private var sampleFolder: URL?
    @State private var folder: URL?
    @State private var selectedFiles: Set<String>?
    @State private var handledFinderRequest: UUID?
    @State private var rows: [Proposal] = []
    @State private var batches: [Batch] = []
    @State private var included = Set<String>()
    @State private var page = "Inbox"
    @State private var query = ""
    @State private var contentMatches = Set<String>()
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedShelf: Shelf?
    @State private var historyQuery = ""
    @State private var busy = false
    @State private var operationDescription = "Reading workspace…"
    @State private var problem: String?
    @State private var problemCameFromModel = false
    @State private var model = LocalModel.builtin
    @State private var models = false
    @State private var scanner = ScanSession()
    @State private var confirm = false
    @State private var previewFile: Proposal?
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
    var ready: [Proposal] { rows.filter { included.contains($0.id) && $0.shelf != .review && (selectedShelf == nil || $0.shelf == selectedShelf) } }
    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) { brandMark(size: 30); Text("Folio Grove") }.font(.system(size: 23, weight: .semibold, design: .serif)).foregroundStyle(accent).padding(.vertical, 22)
                ForEach(["Overview", "Inbox", "Needs review", "History"], id: \.self) { item in
                    Button { navigate(item) } label: {
                        HStack { Image(systemName: item == "Overview" ? "rectangle.grid.2x2" : item == "History" ? "clock.arrow.circlepath" : item == "Inbox" ? "tray" : "eyeglasses"); Text(item); Spacer()
                            if item == "Needs review" { Text(String(rows.filter { $0.shelf == .review }.count)).monospacedDigit() }
                        }.padding(9).foregroundStyle(Color(nsColor: .labelColor)).background(page == item ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                    .fontWeight(page == item && folder != nil ? .semibold : .regular)
                    .accessibilityAddTraits(page == item && folder != nil ? .isSelected : [])
                    .disabled(folder == nil || (selectedFiles != nil && item == "History"))
                }
                Spacer()
                Button { models = true } label: { Label(model.rawValue, systemImage: "cpu") }
                if folder != nil { Button("Choose folder…", systemImage: "folder.badge.plus", action: choose).keyboardShortcut("o") }
            }.padding(16).frame(minWidth: 170, idealWidth: 200, maxWidth: 220).background(Color(nsColor: .controlBackgroundColor))
            VStack(alignment: .leading, spacing: 14) {
                if let folder {
                    Label(folder == sampleFolder ? "Practice folder" : folder.lastPathComponent, systemImage: "folder.fill").font(.headline).foregroundStyle(.secondary)
                    HStack { Text(page == "Overview" ? "Your sort preview" : selectedShelf?.rawValue ?? page).font(.system(size: 38, weight: .medium, design: .serif)); Spacer(); Button("Refresh", systemImage: "arrow.clockwise") { load(folder) }.keyboardShortcut("r") }
                    if selectedFiles == nil { watchControls }
                    if page == "Overview" {
                        CollectionOverview(rows: rows, folder: folder, inspect: { shelf in
                            navigate("Inbox")
                            query = ""
                            selectedShelf = shelf
                        }, review: { navigate("Inbox") }, sort: confirmFiling, selectedCount: ready.count)
                    } else if page == "History" { historyView }
                    else {
                        reviewPreview
                        TextField("Search names, collections, and file contents", text: $query)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: query) { _, value in updateContentMatches(for: value) }
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                reviewTableHeader
                                ForEach($rows) { $row in
                                    if shows(row) {
                                        reviewRow($row)
                                        Divider()
                                    }
                                }
                            }
                            if !rows.contains(where: shows) {
                                if query.isEmpty {
                                    ContentUnavailableView("No files to review", systemImage: "tray")
                                } else {
                                    ContentUnavailableView("No matching files", systemImage: "magnifyingglass", description: Text("Try another filename or collection."))
                                }
                            }
                        }
                        Divider()
                        HStack { Text(selectedShelf.map { "\(ready.count) selected in " + $0.rawValue } ?? "\(ready.count) selected across this folder").foregroundStyle(.secondary); Spacer(); Button("Move selected…", action: confirmFiling).buttonStyle(.borderedProminent).disabled(ready.isEmpty) }
                    }
                } else {
                    Spacer()
                    VStack(alignment: .leading, spacing: 18) {
                        brandMark(size: 88)
                        Text("Your filing desk").font(.system(size: 48, weight: .medium, design: .serif))
                        Text("Review names and collections for the loose files in a folder. Choose which files to move. You can undo a batch in History.").foregroundStyle(.secondary).frame(maxWidth: 480, alignment: .leading)
                        HStack { Button("Choose folder…", action: choose).buttonStyle(.borderedProminent).keyboardShortcut("o"); Button("Try sample files") { do { let sample = try Sample.create(); sampleFolder = sample; openWorkspace(sample) } catch { problem = error.localizedDescription } } }
                        Text("Start with six disposable, fictional files. Every try opens a fresh temporary folder.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .sheet(item: $previewFile) { file in
            if let folder {
                VStack(alignment: .leading) {
                    HStack {
                        Text(file.original).font(.headline)
                        Spacer()
                        Button("Done") { previewFile = nil }.keyboardShortcut(.cancelAction)
                    }.padding()
                    FilePreview(url: folder.appendingPathComponent(file.original))
                }.frame(minWidth: 560, minHeight: 400)
            }
        }
        .focusedSceneValue(\.workspaceActions, workspaceActions)
        .onAppear { if let request = finderSelections.request { openFinderSelection(request) } }
        .onReceive(finderSelections.$request.compactMap { $0 }) { openFinderSelection($0) }
        .tint(accent).disabled(busy)
        .overlay { if busy { ProgressView(operationDescription).controlSize(.large).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).accessibilityAddTraits(.updatesFrequently) } }
        .alert(problemCameFromModel ? "Local reader needs attention" : "Workspace needs attention", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            if problemCameFromModel { Button("Reader controls") { models = true } }
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
        .confirmationDialog("File selected items?", isPresented: $confirm) {
            Button(confirmedFiles.count == 1 ? "Move 1 file" : "Move " + String(confirmedFiles.count) + " files") {
                mutate { try Library.apply(confirmedFiles, in: $0) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let hidden = page == "Overview" ? 0 : confirmedFiles.filter { !shows($0) }.count
            if hidden > 0 {
                Text(hidden == 1 ? "One selected file is outside this view. It will also move." : String(hidden) + " selected files are outside this view. They will also move.")
            } else {
                Text("You can undo this batch in History.")
            }
        }
        .onDisappear { watchEnabled = false; scanTask?.cancel(); searchTask?.cancel(); stopWatching(clearAuto: true) }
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
    private func brandMark(size: CGFloat) -> some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable().scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private var reviewPreview: some View {
        let reviewCount = rows.filter { $0.shelf == .review }.count
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label(page == "Inbox" ? "Preview your filing plan" : "Resolve files before filing", systemImage: "eye")
                    .font(.headline)
                Text(page == "Inbox"
                    ? "Original files stay put until you confirm this move."
                    : "Choose a destination to include a file in your plan.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if page == "Inbox" {
                Text(ready.isEmpty ? "Nothing selected" : "\(ready.count) selected")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ready.isEmpty ? .secondary : accent)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background((ready.isEmpty ? Color.secondary : accent).opacity(0.12), in: Capsule())
                    .accessibilityLabel(ready.isEmpty ? "No files selected" : "\(ready.count) files selected")
            } else {
                Text("\(reviewCount) need\(reviewCount == 1 ? "s" : "") attention")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }
    private var reviewTableHeader: some View {
        HStack(spacing: 10) {
            Text("INCLUDE").frame(width: 58, alignment: .center)
            Text("ORIGINAL").frame(width: 150, alignment: .leading)
            Image(systemName: "arrow.right").frame(width: 16)
            Text("PROPOSED FILENAME").frame(minWidth: 90, maxWidth: .infinity, alignment: .leading)
            Text("DESTINATION").frame(width: 120, alignment: .leading)
            Color.clear.frame(width: 20)
        }
        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        .padding(.horizontal, 8).padding(.vertical, 8)
        .accessibilityHidden(true)
    }
    private func reviewRow(_ row: Binding<Proposal>) -> some View {
        let proposal = row.wrappedValue
        let isIncluded = included.contains(proposal.id)
        let needsReview = proposal.shelf == .review
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Toggle("Select", isOn: Binding(get: { included.contains(proposal.id) }, set: { selected in
                    setIncluded(selected, id: proposal.id)
                }))
                    .labelsHidden().fixedSize().accessibilityLabel("Select " + proposal.original).disabled(needsReview)
                    .frame(width: 58, alignment: .center)
                HStack(spacing: 8) {
                    Image(systemName: symbol(for: proposal.original)).frame(width: 18).foregroundStyle(accent)
                    Text(proposal.original).lineLimit(1).truncationMode(.middle)
                        .font(.system(.body, design: .monospaced))
                }
                .frame(width: 150, alignment: .leading)
                .help(proposal.original)
                Image(systemName: "arrow.right").foregroundStyle(.tertiary).frame(width: 16)
                TextField("Proposed filename", text: Binding(get: { proposal.name }, set: { name in
                    if name != proposal.name { editedNames.insert(proposal.id) }
                    row.wrappedValue.name = name
                }))
                    .focused($editingFile, equals: proposal.id)
                    .help("Edit the filename. Press ⌘L to choose its collection.")
                    .font(.headline).frame(minWidth: 90, maxWidth: .infinity).layoutPriority(1)
                Picker("Collection", selection: Binding(get: { proposal.shelf }, set: { shelf in
                    setCollection(shelf, for: proposal.id)
                })) { ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .labelsHidden().accessibilityLabel("Collection for " + proposal.original).frame(width: 120)
                Menu {
                    Button("Quick Look") { previewFile = proposal }
                    Button("Open") { open(proposal) }
                    Button("Reveal in Finder") { reveal(proposal) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Source actions for " + proposal.original).menuStyle(.borderlessButton).fixedSize()
            }
            HStack(spacing: 8) {
                Text(needsReview ? "Choose a destination to include this file." : isIncluded ? "Included in this move" : "Excluded from this move")
                    .font(.caption.weight(.medium)).foregroundStyle(needsReview ? .orange : isIncluded ? accent : .secondary)
                Text(proposal.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.leading, 68)
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
        .background(isIncluded ? accent.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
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
            ForEach(filteredBatches) { entry in
                GroupBox { VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(entry.dateText).font(.headline)
                        if entry.batch.wasAutomatic { Text("Auto-filed").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Undo batch") { mutate(rebaselineWatch: true) { try Library.undo($0, batch: entry.batch.id) } }
                    }
                    ForEach(entry.batch.files.filter { matches($0, query: historyQuery) }) { file in
                        HStack {
                            Text(file.original + " → " + file.shelf.rawValue + "/" + file.name).font(.caption).textSelection(.enabled)
                            Spacer()
                            Button("Undo file") { mutate(rebaselineWatch: true) { try Library.undo($0, batch: entry.batch.id, file: file.original) } }
                                .controlSize(.small)
                        }
                    }
                }.padding(4) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading) }
        .searchable(text: $historyQuery, prompt: "Search filed history")
    }
    private var workspaceActions: WorkspaceActions? {
        guard folder != nil, !busy, !models, !confirm, problem == nil else { return nil }
        let undo: (() -> Void)? = selectedFiles == nil && page == "History" && historyQuery.isEmpty ? batches.last.map { batch in
            { mutate(rebaselineWatch: true) { try Library.undo($0, batch: batch.id) } }
        } : nil
        let file: (() -> Void)? = page != "History" && !ready.isEmpty ? { confirmFiling() } : nil
        let collection: (() -> Void)? = editingFile.map { id in
            {
                guard let row = rows.first(where: { $0.id == id }),
                      let view = NSApp.keyWindow?.firstResponder as? NSView else { return }
                let menu = CollectionMenu { setCollection($0, for: id) }
                menu.present(current: row.shelf, in: view)
            }
        }
        let toggle: (() -> Void)? = editingFile.flatMap { id in
            guard rows.contains(where: { $0.id == id && $0.shelf != .review }) else { return nil }
            return { setIncluded(!included.contains(id), id: id) }
        }
        return WorkspaceActions(navigate: { navigate($0) }, editCollection: collection,
                                toggleInclusion: toggle, confirmFiling: file, undoLatest: undo)
    }
    private func setIncluded(_ selected: Bool, id: String) {
        if selected { included.insert(id) }
        else {
            included.remove(id)
            deselected.insert(id)
        }
    }
    private func setCollection(_ shelf: Shelf, for id: String) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        if rows[index].shelf != shelf { editedShelves.insert(id) }
        rows[index].shelf = shelf
        if shelf == .review { included.remove(id) } else { included.insert(id) }
    }
    private func navigate(_ destination: String) {
        guard !(selectedFiles != nil && destination == "History") else { return }
        page = destination
        query = ""
        selectedShelf = nil
    }
    private func confirmFiling() {
        let selection = ready
        guard let folder else { return }
        do { try Library.validate(selection, in: folder) }
        catch { show(error); return }
        confirmedFiles = selection
        confirm = true
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { openWorkspace(url) }
    }

    private func openFinderSelection(_ request: FinderSelectionRequest) {
        guard handledFinderRequest != request.id else { return }
        handledFinderRequest = request.id
        watchEnabled = false
        stopWatching(clearAuto: true)
        confirm = false
        confirmedFiles = []
        openWorkspace(request.folder, files: request.fileNames)
        navigate("Inbox")
    }
    private func openWorkspace(_ url: URL, files: Set<String>? = nil) {
        let scopeChanged = selectedFiles != files
        selectedFiles = files
        load(url, scopeChanged: scopeChanged)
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
    func matches(_ proposal: Proposal, query: String, includingContent: Bool = true) -> Bool {
        query.isEmpty
            || [proposal.name, proposal.original, proposal.shelf.rawValue].joined(separator: " ").localizedCaseInsensitiveContains(query)
            || (includingContent && contentMatches.contains(proposal.id))
    }
    func shows(_ proposal: Proposal) -> Bool {
        (page == "Inbox" || proposal.shelf == .review)
            && (selectedShelf == nil || proposal.shelf == selectedShelf)
            && matches(proposal, query: query)
    }
    private struct HistoryBatchView: Identifiable {
        let batch: Batch
        let dateText: String
        var id: UUID { batch.id }
    }
    private var filteredBatches: [HistoryBatchView] {
        batches.reversed().compactMap { batch in
            let dateText = batch.date.formatted()
            guard historyQuery.isEmpty || dateText.localizedCaseInsensitiveContains(historyQuery) || batch.files.contains(where: { matches($0, query: historyQuery, includingContent: false) }) else { return nil }
            return HistoryBatchView(batch: batch, dateText: dateText)
        }
    }

    private func updateContentMatches(for query: String) {
        searchTask?.cancel()
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            contentMatches = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let matches = await scanner.matchingFileIDs(for: query)
            guard !Task.isCancelled, self.query == query else { return }
            contentMatches = matches
        }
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
        do { try action(folder) } catch { show(error) }
        load(folder)
    }
    func load(_ url: URL, scopeChanged: Bool = false, stableArrivals: [String: Stamp] = [:], arrivalWatchGeneration: Int? = nil) {
        let engine = model
        workspaceGeneration &+= 1
        let generation = workspaceGeneration
        scanTask?.cancel()
        if folder != url || scopeChanged {
            confirm = false
            confirmedFiles = []
            previewFile = nil
            query = ""
            historyQuery = ""
            problem = nil
            stopWatching()
            watchEnabled = false
            autoFileEnabled = false
            searchTask?.cancel()
            contentMatches = []
            page = "Overview"
            selectedShelf = nil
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
                async let history: [Batch] = selectedFiles == nil ? Library.history(url) : []
                let scanned = try await scanner.scan(url, fileNames: selectedFiles, model: engine)
                let latestHistory = try await history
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
                batches = latestHistory
                rows = merged
                updateContentMatches(for: query)
                editedNames.formIntersection(unchangedIDs)
                editedShelves.formIntersection(unchangedIDs)
                deselected.formIntersection(unchangedIDs)
                included = Set(merged.compactMap { row in
                    guard row.shelf != .review else { return nil }
                    return previouslyIncluded.contains(row.id) || previous[row.id] == nil ? row.id : nil
                })
                guard watchEnabled, autoFileEnabled, !models, !confirm, !stableArrivals.isEmpty,
                      arrivalWatchGeneration == watchGeneration, model == engine else { return }
                let automatic = merged.filter {
                    stableArrivals[$0.original] == $0.stamp && $0.isAutoFileCandidate
                        && !editedNames.contains($0.id) && !editedShelves.contains($0.id) && !deselected.contains($0.id)
                }
                guard !automatic.isEmpty else { return }
                try Library.apply(automatic, in: url, automatically: true)
                batches = try Library.history(url)
                let automaticIDs = Set(automatic.map(\.id))
                rows.removeAll { automaticIDs.contains($0.id) }
                included.subtract(automaticIDs)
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
