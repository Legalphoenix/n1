import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var selectedFilter: WordStatus? = nil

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
        }
        .padding()
    }

    private var filteredWords: [WordState] {
        if let status = selectedFilter {
            return viewModel.words.filter { $0.status == status }.sorted { $0.term < $1.term }
        }
        return viewModel.words.sorted { $0.term < $1.term }
    }

    private func statusLabel(_ status: WordStatus) -> String {
        switch status {
        case .queued: return "Queued"
        case .struggle: return "Struggle"
        case .known: return "Known"
        }
    }
}

#Preview {
    StatsView()
        .environmentObject(AppViewModel())
}
