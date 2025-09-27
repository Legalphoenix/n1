import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var selectedFilter: WordStatus? = nil
    @State private var selectedBatchID: UUID? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Progress Overview")
                .font(.largeTitle)

            Picker("Filter", selection: $selectedFilter) {
                Text("All").tag(WordStatus?.none)
                ForEach(WordStatus.allCases) { status in
                    Text(statusLabel(status)).tag(WordStatus?.some(status))
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 400)

            if !viewModel.importBatches.isEmpty {
                HStack(spacing: 12) {
                    Text("Import batch:")
                    Picker("Import batch", selection: $selectedBatchID) {
                        Text("All batches").tag(UUID?.none)
                        ForEach(viewModel.importBatches) { batch in
                            Text(batch.filename).tag(UUID?.some(batch.id))
                        }
                    }
                    .pickerStyle(.menu)
                }
                if let batch = selectedBatch {
                    BatchSummaryRow(batch: batch)
                }
            }

            HStack(spacing: 16) {
                StatsSummaryCard(title: "Promoted last 7d", value: "\(promotionsLast7Days)")
                StatsSummaryCard(title: "New struggles last 7d", value: "\(newStrugglesLast7Days)")
                StatsSummaryCard(title: "Avg attempts per batch", value: String(format: "%.1f", averageAttemptsPerBatch))
            }

            Table(filteredWords) {
                TableColumn("Word", value: \WordState.term)
                TableColumn("Translation") { word in
                    Text(word.translation ?? "—")
                }
                TableColumn("Status") { word in
                    Text(statusLabel(word.status))
                }
                TableColumn("Attempts") { word in
                    Text("\(word.totalAttempts)")
                }
                TableColumn("Streak") { word in
                    Text("\(word.correctInARow)")
                }
                TableColumn("Last seen") { word in
                    if let lastSeen = word.lastSeen {
                        Text(lastSeen, style: .date)
                    } else {
                        Text("—")
                    }
                }
            }

            Divider()
            HStack(alignment: .top, spacing: 24) {
                if !viewModel.importBatches.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Imports")
                            .font(.headline)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(viewModel.importBatches) { batch in
                                    BatchSummaryRow(batch: batch)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 200)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Word health")
                        .font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(wordHealthPreview) { word in
                                WordHealthRow(word: word)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        .padding()
    }

    private var filteredWords: [WordState] {
        viewModel.words
            .filter { word in
                let statusMatch = selectedFilter.map { word.status == $0 } ?? true
                let batchMatch = selectedBatchID.map { word.importBatchID == $0 } ?? true
                return statusMatch && batchMatch
            }
            .sorted { $0.term < $1.term }
    }

    private var selectedBatch: ImportBatchRecord? {
        guard let id = selectedBatchID else { return nil }
        return viewModel.importBatches.first { $0.id == id }
    }

    private var promotionsLast7Days: Int {
        let threshold = viewModel.userConfig.promotionThreshold
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        var count = 0
        for word in viewModel.words {
            var streak = 0
            for entry in word.history.sorted(by: { $0.timestamp < $1.timestamp }) {
                if entry.results.allSatisfy({ $0 == .correct }) {
                    streak += 1
                    if streak == threshold && entry.timestamp >= cutoff {
                        count += 1
                    }
                } else {
                    streak = 0
                }
            }
        }
        return count
    }

    private var newStrugglesLast7Days: Int {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let struggling = viewModel.words.filter { word in
            guard word.status == .struggle else { return false }
            return word.history.contains { $0.timestamp >= cutoff && $0.results.contains(.wrong) }
        }
        return struggling.count
    }

    private var averageAttemptsPerBatch: Double {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        var totalAttempts = 0
        var batchCount = 0
        for word in viewModel.words {
            for entry in word.history where entry.timestamp >= cutoff {
                totalAttempts += entry.results.count
                batchCount += 1
            }
        }
        guard batchCount > 0 else { return 0 }
        return Double(totalAttempts) / Double(batchCount)
    }

    private var wordHealthPreview: [WordState] {
        viewModel.words
            .filter { $0.status != .queued }
            .sorted { lhs, rhs in
                if lhs.isDueForReview != rhs.isDueForReview {
                    return lhs.isDueForReview && !rhs.isDueForReview
                }
                return lhs.nextReviewDate < rhs.nextReviewDate
            }
            .prefix(20)
            .map { $0 }
    }

    private func statusLabel(_ status: WordStatus) -> String {
        switch status {
        case .queued: return "Queued"
        case .struggle: return "Struggle"
        case .known: return "Known"
        }
    }
}

private struct BatchSummaryRow: View {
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
            Spacer()
            Text("\(batch.wordCount) ord")
            Text(dateLabel)
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }
}

private struct WordHealthRow: View {
    let word: WordState

    private var statusColor: Color {
        word.isDueForReview ? Color.red.opacity(0.18) : Color.green.opacity(0.18)
    }

    private var relativeLabel: String {
        if word.isDueForReview { return "Due now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: word.nextReviewDate, relativeTo: Date())
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(word.term)
                    .fontWeight(.semibold)
                if let translation = word.translation, !translation.isEmpty {
                    Text(translation)
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
            }
            Spacer()
            Text(relativeLabel)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(statusColor, in: Capsule())
        }
        .font(.subheadline)
    }
}

private struct StatsSummaryCard: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2)
                .fontWeight(.semibold)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

#Preview {
    StatsView()
        .environmentObject(AppViewModel())
}
