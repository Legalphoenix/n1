import SwiftUI

struct PracticeView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var sentenceResults: [UUID: PracticeResult] = [:]
    @State private var flaggedTokenIDs: Set<UUID> = []
    @State private var flaggedNormalizedTokens: Set<String> = []
    @State private var showTranslation = false
    @State private var pendingToken: SentenceToken?
    @State private var sentencePhases: [UUID: SentencePhase] = [:]

    private var tokenAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingToken != nil },
            set: { newValue in
                if !newValue { pendingToken = nil }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            if viewModel.isGeneratingBatch {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Generating sentences…")
                        .foregroundStyle(.secondary)
                }
            }

            content
                .animation(.spring(duration: 0.25), value: viewModel.activeBatch?.id)

            Spacer(minLength: 0)
        }
        .padding()
        .onChange(of: viewModel.activeBatch?.id) { _ in
            sentenceResults = [:]
            flaggedTokenIDs = []
            flaggedNormalizedTokens = []
            showTranslation = false
            sentencePhases = [:]
        }
        .alert("Add to study list?",
               isPresented: tokenAlertBinding,
               presenting: pendingToken,
               actions: { token in
                   Button("Add ‘\(token.raw)’") {
                       confirmTokenAddition(token)
                   }
                   Button("Cancel", role: .cancel) {
                       pendingToken = nil
                   }
               },
               message: { token in
                   Text("Mark ‘\(token.raw)’ as a word you still struggle with? You can always rate the sentence without adding it.")
               })
    }

    private var header: some View {
        HStack {
            Text("Practice")
                .font(.largeTitle)
                .fontWeight(.bold)
            Spacer()
            Button(action: viewModel.requestNextBatch) {
                Label(
                    viewModel.activeBatch == nil ? "Generate batch" : "Next batch",
                    systemImage: viewModel.activeBatch == nil ? "sparkles" : "arrow.triangle.2.circlepath"
                )
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isGeneratingBatch)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let batch = viewModel.activeBatch {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    batchHeader(batch)

                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(batch.sentences) { sentence in
                            SentencePracticeCard(
                                sentence: sentence,
                                result: sentenceResults[sentence.id],
                                flaggedTokenIDs: flaggedTokenIDs,
                                flaggedNormalizedTokens: flaggedNormalizedTokens,
                                isTokenAlreadyStruggle: viewModel.isTokenAlreadyStruggle,
                                phase: sentencePhases[sentence.id, default: .reading],
                                onAdvancePhase: { sentencePhases[sentence.id] = .rating },
                                onTokenTapped: handleTokenTap(_:),
                                onResultSelect: { result in
                                    sentenceResults[sentence.id] = result
                                }
                            )
                        }
                    }

                    Button {
                        submit(batch: batch)
                    } label: {
                        Label("Submit results", systemImage: "paperplane")
                            .font(.title3)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSubmit(batch: batch))
                }
            }
        } else {
            Spacer()
            VStack(spacing: 12) {
                Text("Ready to practice?")
                    .font(.title2)
                    .fontWeight(.semibold)
                Button(action: viewModel.requestNextBatch) {
                    Label("Generate first batch", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
    }

    private func batchHeader(_ batch: PracticeBatch) -> some View {
        let resolved = resolvedWord(for: batch.struggleWord.id) ?? batch.struggleWord
        let reviewText = reviewStatus(for: resolved)
        let reviewColor: Color = resolved.isDueForReview ? .red.opacity(0.18) : .green.opacity(0.18)
        return VStack(alignment: .leading, spacing: 12) {
            Text(resolved.term)
                .font(.system(size: 48, weight: .bold, design: .rounded))

            if let translation = resolved.translation ?? batch.struggleWord.translation {
                if showTranslation {
                    Text(translation)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                } else {
                    Button {
                        withAnimation { showTranslation = true }
                    } label: {
                        Label("Reveal translation", systemImage: "eye")
                    }
                    .buttonStyle(.bordered)
                }
            }

            if batch.simplify {
                Label("Simplify mode active", systemImage: "tortoise")
                    .padding(8)
                    .background(Color.yellow.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 20) {
                InfoChip(title: "Attempts", value: "\(resolved.totalAttempts)")
                InfoChip(title: "Streak", value: "\(resolved.correctInARow)")
                InfoChip(title: "Next review", value: reviewText, accent: reviewColor)
            }
        }
    }

    private func resolvedWord(for id: UUID) -> WordState? {
        viewModel.words.first { $0.id == id }
    }

    private func submit(batch: PracticeBatch) {
        let orderedResults = batch.sentences.map { sentenceResults[$0.id] ?? .wrong }
        viewModel.submitBatch(results: orderedResults)
        sentenceResults = [:]
    }

    private func canSubmit(batch: PracticeBatch) -> Bool {
        batch.sentences.allSatisfy { sentenceResults[$0.id] != nil }
    }

    private func handleTokenTap(_ token: SentenceToken) {
        guard !flaggedTokenIDs.contains(token.id), !flaggedNormalizedTokens.contains(token.normalized), !viewModel.isTokenAlreadyStruggle(token) else {
            return
        }
        pendingToken = token
    }

    private func confirmTokenAddition(_ token: SentenceToken) {
        flaggedTokenIDs.insert(token.id)
        flaggedNormalizedTokens.insert(token.normalized)
        viewModel.registerUnknownToken(token)
        pendingToken = nil
    }

    private func reviewStatus(for word: WordState) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        let date = word.nextReviewDate
        if word.isDueForReview {
            return "due now"
        }
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private enum SentencePhase {
    case reading
    case rating
}

private struct SentencePracticeCard: View {
    let sentence: PracticeSentence
    let result: PracticeResult?
    let flaggedTokenIDs: Set<UUID>
    let flaggedNormalizedTokens: Set<String>
    var isTokenAlreadyStruggle: (SentenceToken) -> Bool
    var phase: SentencePhase
    var onAdvancePhase: () -> Void
    var onTokenTapped: (SentenceToken) -> Void
    var onResultSelect: (PracticeResult) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowSentenceView(
                fragments: sentence.fragments,
                flaggedTokenIDs: flaggedTokenIDs,
                flaggedNormalizedTokens: flaggedNormalizedTokens,
                isTokenAlreadyStruggle: isTokenAlreadyStruggle,
                onTokenTapped: onTokenTapped
            )

            switch phase {
            case .reading:
                Button {
                    onAdvancePhase()
                } label: {
                    Label("Ready to rate", systemImage: "hand.thumbsup")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            case .rating:
                HStack(spacing: 12) {
                    selectableButton(title: "I understood", systemImage: "checkmark.circle", desired: .correct)
                    selectableButton(title: "Need review", systemImage: "xmark.circle", desired: .wrong)
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func selectableButton(title: String, systemImage: String, desired: PracticeResult) -> some View {
        Button {
            onResultSelect(desired)
        } label: {
            Label(title, systemImage: systemImage)
                .font(.title3)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(color(for: desired))
    }

    private func color(for desired: PracticeResult) -> Color {
        guard result == desired else { return .gray.opacity(0.3) }
        switch desired {
        case .correct: return .green
        case .wrong: return .red
        }
    }
}

private struct FlowSentenceView: View {
    let fragments: [SentenceFragment]
    let flaggedTokenIDs: Set<UUID>
    let flaggedNormalizedTokens: Set<String>
    var isTokenAlreadyStruggle: (SentenceToken) -> Bool
    var onTokenTapped: (SentenceToken) -> Void

    var body: some View {
        FlowLayout(data: fragments, spacing: 4, runSpacing: 6) { fragment in
            if let token = fragment.token {
                TokenChip(
                    token: token,
                    isFlagged: flaggedTokenIDs.contains(token.id) || flaggedNormalizedTokens.contains(token.normalized),
                    isAlreadyTracked: isTokenAlreadyStruggle(token),
                    onTap: { onTokenTapped(token) }
                )
            } else {
                Text(fragment.text)
                    .font(.title3)
            }
        }
    }
}

private struct TokenChip: View {
    let token: SentenceToken
    let isFlagged: Bool
    let isAlreadyTracked: Bool
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(token.raw)
                    .font(.title3)
                if isFlagged || isAlreadyTracked {
                    Image(systemName: "bookmark.fill")
                        .font(.footnote)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(backgroundColor)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isFlagged || isAlreadyTracked)
    }

    private var backgroundColor: Color {
        if isFlagged || isAlreadyTracked {
            return Color.orange.opacity(0.35)
        }
        switch token.role {
        case .struggle:
            return Color.blue.opacity(0.3)
        case .known:
            return Color.gray.opacity(0.2)
        case .novel:
            return Color.yellow.opacity(0.3)
        }
    }
}

private struct FlowLayout<Data: RandomAccessCollection, Content: View>: View where Data.Element: Identifiable {
    let data: Data
    let spacing: CGFloat
    let runSpacing: CGFloat
    @ViewBuilder let content: (Data.Element) -> Content

    var body: some View {
        GeometryReader { geometry in
            self.generateContent(in: geometry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func generateContent(in geometry: GeometryProxy) -> some View {
        let elements = Array(data)
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0

        return ZStack(alignment: .topLeading) {
            ForEach(elements) { element in
                content(element)
                    .alignmentGuide(.leading) { dimension in
                        if currentX + dimension.width > geometry.size.width {
                            currentX = 0
                            currentY -= dimension.height + runSpacing
                        }
                        let result = currentX
                        currentX += dimension.width + spacing
                        return result
                    }
                    .alignmentGuide(.top) { _ in
                        let result = currentY
                        if element.id == elements.last?.id {
                            currentX = 0
                            currentY = 0
                        }
                        return result
                    }
            }
        }
    }
}

private struct InfoChip: View {
    let title: String
    let value: String
    var accent: Color = Color.gray.opacity(0.12)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3)
                .fontWeight(.semibold)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

#Preview {
    PracticeView()
        .environmentObject(AppViewModel())
}
