import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct UploadView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var isImporting = false
    @State private var importSummary: AppViewModel.ImportSummary?
    @State private var importError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Vocabulary Upload")
                .font(.largeTitle)

            Text("Upload a TSV file with `term\ttranslation` per line. Duplicates are ignored while translations are backfilled.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button(action: importFile) {
                    Label("Import TSV", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isImporting)

                if isImporting {
                    ProgressView()
                        .progressViewStyle(.circular)
                }
            }

            if let summary = importSummary {
                HStack {
                    Label("Added \(summary.inserted) new words", systemImage: "plus.circle")
                    Label("Skipped \(summary.duplicates) duplicates", systemImage: "arrow.uturn.left")
                }
                .foregroundStyle(.green)

                if let batch = summary.batch {
                    Label("Batch ID: \(String(batch.id.uuidString.prefix(8)))", systemImage: "tray.full")
                        .foregroundStyle(.secondary)
                }
            }

            if let error = importError {
                Text(error)
                    .foregroundStyle(.red)
            }

            Divider()

            if !viewModel.importBatches.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Previous Imports")
                        .font(.title3)

                    ForEach(viewModel.importBatches.sorted(by: { $0.createdAt > $1.createdAt })) { batch in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(batch.filename)
                                    .font(.headline)
                                Text("\(batch.wordCount) words • \(batch.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                withAnimation {
                                    viewModel.deleteImport(batchID: batch.id)
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(12)
                        .background(Color.gray.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            HStack(spacing: 32) {
                VStack(alignment: .leading) {
                    Text("Queued")
                        .font(.title3)
                    Text("\(viewModel.queuedWords.count)")
                        .font(.largeTitle)
                }
                VStack(alignment: .leading) {
                    Text("Struggle")
                        .font(.title3)
                    Text("\(viewModel.struggleWords.count)")
                        .font(.largeTitle)
                }
                VStack(alignment: .leading) {
                    Text("Known")
                        .font(.title3)
                    Text("\(viewModel.knownWords.count)")
                        .font(.largeTitle)
                }
            }
            .frame(maxWidth: .infinity)

            Spacer()
        }
        .padding()
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.tabSeparatedText, .commaSeparatedText, .plainText]

        if panel.runModal() == .OK, let url = panel.url {
            isImporting = true
            Task {
                let result = await viewModel.importTSV(from: url)
                await MainActor.run {
                    switch result {
                    case .success(let summary):
                        self.importSummary = summary
                        self.importError = nil
                    case .failure(let error):
                        self.importError = error.localizedDescription
                        self.importSummary = nil
                    }
                    self.isImporting = false
                }
            }
        }
    }
}

#Preview {
    UploadView()
        .environmentObject(AppViewModel())
}
