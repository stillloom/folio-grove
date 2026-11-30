import GroveCore
import SwiftUI
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct CollectionOverview: View {
    let rows: [Proposal]
    let folder: URL
    let inspect: (Shelf) -> Void
    let review: () -> Void
    let sort: () -> Void
    let selectedCount: Int

    @State private var showDuplicates = false

    var body: some View {
        let groups = Dictionary(grouping: rows, by: \.shelf)
        let count = groups.keys.filter { $0 != .review }.count
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Proposed collections").font(.title2.bold())
                    Text("\(rows.count) files · \(count) destination folders")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Sort \(selectedCount) files…", action: sort)
                    .buttonStyle(.borderedProminent).disabled(selectedCount == 0)
            }
            if rows.isEmpty {
                ContentUnavailableView("No loose files to sort", systemImage: "tray")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                        ForEach(Shelf.allCases, id: \.self) { shelf in
                            if let files = groups[shelf] {
                                Button { inspect(shelf) } label: {
                                    VStack(alignment: .leading, spacing: 7) {
                                        HStack {
                                            Image(systemName: icon(shelf))
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(color(shelf))
                                                .frame(width: 32, height: 32)
                                                .background(color(shelf).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                            Text(shelf.rawValue).font(.headline)
                                            Spacer()
                                            Text("\(files.count)").monospacedDigit().foregroundStyle(.secondary)
                                        }
                                        Divider()
                                        ForEach(files.prefix(3)) { file in
                                            HStack(spacing: 7) {
                                                PreviewIcon(url: folder.appendingPathComponent(file.original), stamp: file.stamp)
                                                Text(file.name).lineLimit(1).truncationMode(.middle)
                                                    .font(.callout).foregroundStyle(.secondary)
                                            }
                                        }
                                    }.padding(14).frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
                                        .background(.background, in: RoundedRectangle(cornerRadius: 12))
                                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary) }
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityLabel("Review \(shelf.rawValue), \(files.count) files")
                            }
                        }
                    }.padding(2)
                }
            }
            Divider()
            HStack {
                Button("Review filenames", action: review)
                Button("Find duplicates…") { showDuplicates = true }.disabled(rows.count < 2)
            }
            Text("Sorting moves selected files into collections inside this folder. You can undo it in History.")
                .font(.callout).foregroundStyle(.secondary)
        }.sheet(isPresented: $showDuplicates) { DuplicateResults(rows: rows, folder: folder) }
    }

    private func color(_ shelf: Shelf) -> Color {
        switch shelf {
        case .finance: .green
        case .travel: .blue
        case .notes: .orange
        case .pictures: .purple
        case .audio: .pink
        case .movies: .indigo
        case .archives, .documents: .teal
        case .review: .secondary
        }
    }

    private func icon(_ shelf: Shelf) -> String {
        switch shelf {
        case .finance: "banknote"
        case .travel: "airplane"
        case .notes: "note.text"
        case .pictures: "photo.on.rectangle"
        case .audio: "waveform"
        case .movies: "film"
        case .archives: "archivebox"
        case .documents: "doc.text"
        case .review: "questionmark.folder"
        }
    }
}

private struct PreviewIcon: View {
    let url: URL
    let stamp: Stamp
    @State private var thumbnail: NSImage?

    private var type: UTType { UTType(filenameExtension: url.pathExtension) ?? .data }

    var body: some View {
        Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(for: type))
            .resizable().scaledToFit().frame(width: 22, height: 22)
            .accessibilityHidden(true)
            .task(id: url) {
                thumbnail = nil
                guard type.conforms(to: .image), fingerprint(url) == stamp else { return }
                let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 44, height: 44),
                                                           scale: 1, representationTypes: .thumbnail)
                let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
                if !Task.isCancelled, fingerprint(url) == stamp { thumbnail = representation?.nsImage }
            }
    }
}
