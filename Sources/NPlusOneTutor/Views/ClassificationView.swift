import SwiftUI

struct ClassificationView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var currentWord: WordState?

    var body: some View {
        VStack(alignment: .center, spacing: 24) {
            Text("Quick classify your queue")
                .font(.title)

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
        .onAppear { advance() }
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
        let queue = viewModel.queuedWords
        if skip, let currentID = currentWord?.id,
           let next = queue.first(where: { $0.id != currentID }) {
            currentWord = next
        } else {
            currentWord = queue.first
        }
    }
}

#Preview {
    ClassificationView()
        .environmentObject(AppViewModel())
}
