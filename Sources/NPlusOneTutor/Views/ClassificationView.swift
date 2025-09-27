import SwiftUI

struct ClassificationView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var currentWord: WordState?
    @State private var selectedBatchID: UUID?

    var body: some View {
        VStack(alignment: .center, spacing: 24) {
            Text("Quick classify your queue")
                .font(.title)

            if !viewModel.importBatches.isEmpty {
                batchPicker
            }

            if let batch = selectedBatch {
                BatchSummaryView(batch: batch)
            }

            if let word = currentWord {
                VStack(spacing: 12) {
                    Text(word.term)
                        .font(.system(size: 48, weight: .semibold, design: .rounded))
                    if let translation = word.translation, !translation.isEmpty {
                        Text(translation)
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                    Text("Do you already know this word?")
                        .foregroundStyle(.secondary)
                }
                .padding()

                HStack(spacing: 20) {
                    Button(role: .destructive) {
                        viewModel.markWord(word, knows: false)
                        advance()
                    } label: {
                        Label("No", systemImage: "xmark")
                            .font(.title2)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .cancel) {
                        advance(skip: true)
                    } label: {
                        Label("Skip", systemImage: "gobackward")
                    }

                    Button {
                        viewModel.markWord(word, knows: true)
                        advance()
                    } label: {
                        Label("Yes", systemImage: "checkmark")
                            .font(.title2)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 48))
                    Text("No queued words left. You're ready to practice!")
                        .font(.title2)
                }
            }

            Divider()

            HStack(spacing: 40) {
                metricCard("Queued", count: viewModel.queuedWords.count, color: .orange)
                metricCard("Struggle", count: viewModel.struggleWords.count, color: .pink)
                metricCard("Known", count: viewModel.knownWords.count, color: .green)
            }

            Spacer()
        }
        .padding()
        .onAppear {
            advance()
        }
        .onChange(of: selectedBatchID) { _ in
            advance()
        }
    }

    private var batchPicker: some View {
        HStack(spacing: 12) {
            Text("Filter by import:")
            Picker("Import batch", selection: $selectedBatchID) {
                Text("All batches").tag(UUID?.none)
                ForEach(viewModel.importBatches) { batch in
                    Text("\(batch.filename) (\(batch.wordCount))").tag(UUID?.some(batch.id))
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var selectedBatch: ImportBatchRecord? {
        guard let id = selectedBatchID else { return nil }
        return viewModel.importBatches.first { $0.id == id }
    }

    private var filteredQueue: [WordState] {
        let queue = viewModel.queuedWords
        guard let batchID = selectedBatchID else { return queue }
        return queue.filter { $0.importBatchID == batchID }
    }

    private func metricCard(_ title: String, count: Int, color: Color) -> some View {
        VStack {
            Text(title)
                .font(.headline)
            Text("\(count)")
                .font(.largeTitle)
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }

    private func advance(skip: Bool = false) {
        let queue = filteredQueue
        guard !queue.isEmpty else {
            currentWord = nil
            return
        }

        if skip, let currentID = currentWord?.id,
           let index = queue.firstIndex(where: { $0.id == currentID }) {
            let nextIndex = queue.index(after: index)
            currentWord = nextIndex < queue.count ? queue[nextIndex] : queue.first
        } else {
            currentWord = queue.first
        }
    }
}

private struct BatchSummaryView: View {
    let batch: ImportBatchRecord

    private var dateLabel: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: batch.createdAt)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.full")
            Text(batch.filename)
                .fontWeight(.semibold)
            Text("·")
            Text("\(batch.wordCount) ord")
            Text("·")
            Text(dateLabel)
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
    }
}

#Preview {
    ClassificationView()
        .environmentObject(AppViewModel())
}
