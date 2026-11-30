import GroveCore
import SwiftUI

struct DuplicateResults: View {
    let rows: [Proposal]
    let folder: URL
    @Environment(\.dismiss) private var dismiss
    @State private var groups: [DuplicateGroup]?
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Duplicate files").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let issue {
                Text(issue).foregroundStyle(.secondary)
            } else if let groups {
                if groups.isEmpty {
                    ContentUnavailableView("No identical files", systemImage: "doc.on.doc")
                } else {
                    Text("Each group contains identical copies.").foregroundStyle(.secondary)
                    List(groups) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(group.files) { file in
                                Text(file.original).textSelection(.enabled)
                            }
                        }.padding(.vertical, 5)
                    }
                }
            } else {
                ProgressView("Comparing file contents…")
            }
        }
        .padding(24).frame(width: 480, height: 340, alignment: .topLeading)
        .task {
            do { groups = try await DuplicateInspector().inspect(displayedProposals: rows, in: folder) }
            catch is CancellationError { }
            catch { issue = error.localizedDescription }
        }
    }
}
