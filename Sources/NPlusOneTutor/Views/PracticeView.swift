import SwiftUI

struct PracticeView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var sentenceResults: [UUID: PracticeResult] = [:]
    @State private var flaggedTokenIDs: Set<UUID> = []
    @State private var flaggedNormalizedTokens: Set<String> = []
    @State private var revealedTranslations: Set<UUID> = []
    @State private var pendingSelection: TokenSelection?
    @State private var sentencePhases: [UUID: SentencePhase] = [:]

    private var isCurrentBatchReady: Bool {
        guard let batch = viewModel.activeBatch else { return false }
        return canSubmit(batch: batch)
    }

    private var tokenAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingSelection != nil },
            set: { newValue in
                if !newValue { pendingSelection = nil }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            if viewModel.dueReviewCount > 0 {
                ReviewQueueBanner(count: viewModel.dueReviewCount)
            }

            if let notice = viewModel.practiceNotice {
                NoticeBanner(message: notice)
                    .transition(.opacity)
            }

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

            primaryCTA
        }
        .padding()
        .onAppear(perform: syncPracticeReadyState)
        .onChange(of: viewModel.activeBatch?.id) { _ in
            sentenceResults = [:]
            flaggedTokenIDs = []
            flaggedNormalizedTokens = []
            sentencePhases = [:]
            viewModel.practiceAllSentencesRated = false
            syncPracticeReadyState()
        }
        .alert("Add to study list?",
               isPresented: tokenAlertBinding,
               presenting: pendingSelection,
               actions: { selection in
                   let token = selection.token
                   Button("Add ‘\(token.raw)’") {
                       confirmTokenAddition(selection)
                   }
                   Button("Cancel", role: .cancel) {
                       pendingSelection = nil
                   }
               },
               message: { selection in
                   if let suggestion = selection.suggestion {
                       Text("We will attach ‘\(selection.token.raw)’ to ‘\(suggestion.term)’ and track it as a review form.")
                   } else {
                       Text("We will add ‘\(selection.token.raw)’ as a new struggle word. You can always rate the sentence without adding it.")
                   }
               })
    }

    private var header: some View {
        HStack {
            Text("Practice")
                .font(.largeTitle)
                .fontWeight(.bold)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let batch = viewModel.activeBatch {
            ScrollViewReader { proxy in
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
                                    onCancelRating: {
                                        sentenceResults[sentence.id] = nil
                                        sentencePhases[sentence.id] = .reading
                                        syncPracticeReadyState()
                                    },
                                    onReopenPhase: {
                                        sentenceResults[sentence.id] = nil
                                        sentencePhases[sentence.id] = .rating
                                        syncPracticeReadyState()
                                    },
                                    onTokenTapped: handleTokenTap(_:),
                                    onResultSelect: { result in
                                        sentenceResults[sentence.id] = result
                                        sentencePhases[sentence.id] = .completed
                                        syncPracticeReadyState()
                                        if let nextID = nextUnratedSentence(after: sentence.id, in: batch) {
                                            DispatchQueue.main.async {
                                                withAnimation {
                                                    proxy.scrollTo(nextID, anchor: .center)
                                                }
                                            }
                                        }
                                    }
                                )
                                .id(sentence.id)
                            }
                        }
                    }
                }
            }
        } else {
            Spacer()
            VStack(spacing: 12) {
                Text("Ready to practice?")
                    .font(.title2)
                    .fontWeight(.semibold)
            }
            Spacer()
        }
    }

    private var primaryCTA: some View {
        Button(action: performPrimaryAction) {
            Label(primaryCTATitle, systemImage: primaryCTAIcon)
                .font(.title3)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!viewModel.canTriggerPracticePrimaryAction)
        .keyboardShortcut("r", modifiers: [.command])
        .keyboardShortcut(.defaultAction)
        .onReceive(NotificationCenter.default.publisher(for: .practicePrimaryActionRequested)) { _ in
            if viewModel.canTriggerPracticePrimaryAction {
                performPrimaryAction()
            } else if viewModel.activeBatch != nil {
                viewModel.practiceNotice = "Rate every sentence before moving on."
            }
        }
    }

    private var primaryCTAIcon: String {
        if viewModel.activeBatch == nil {
            return viewModel.dueReviewCount > 0 ? "clock.arrow.circlepath" : "sparkles"
        }
        return isCurrentBatchReady ? "arrow.triangle.2.circlepath" : "hand.tap"
    }

    private var primaryCTATitle: String {
        if viewModel.activeBatch == nil {
            return viewModel.dueReviewCount > 0 ? "Review due word" : "Next batch"
        }
        return isCurrentBatchReady ? "Next batch" : "Finish rating"
    }

    private func batchHeader(_ batch: PracticeBatch) -> some View {
        let resolved = resolvedWord(for: batch.struggleWord.id) ?? batch.struggleWord
        let reviewText = reviewStatus(for: resolved)
        let reviewColor: Color = resolved.isDueForReview ? .red.opacity(0.14) : .green.opacity(0.14)
        let attempts = attemptsToday(for: resolved)
        let dueCount = dueNowCount
        let dueAccent: Color = dueCount > 0 ? Color.red.opacity(0.18) : Color.gray.opacity(0.12)
        let upcoming = upcomingTargets(excluding: resolved.id)
        let threshold = viewModel.userConfig.promotionThreshold
        let remainingToPromotion = max(0, threshold - resolved.correctInARow)

        return VStack(alignment: .leading, spacing: 12) {
            Text(resolved.term)
                .font(.system(size: 48, weight: .bold, design: .rounded))

            if let translation = resolved.translation ?? batch.struggleWord.translation {
                if isTranslationVisible(for: resolved) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(translation)
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .transition(.opacity)
                        Spacer()
                        Button {
                            withAnimation { toggleTranslation(for: resolved) }
                        } label: {
                            Label("Hide translation", systemImage: "eye.slash")
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    Button {
                        withAnimation { toggleTranslation(for: resolved) }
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
                InfoChip(title: "Attempts today", value: "\(attempts)")
                InfoChip(title: "Current streak", value: "\(resolved.correctInARow)")
                InfoChip(title: "Next review", value: reviewText, accent: reviewColor)
                InfoChip(title: "Due now", value: "\(dueCount)", accent: dueAccent)
            }

            if likelyDueTomorrowCount > 0 {
                Text("Likely due tomorrow: \(likelyDueTomorrowCount) words")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if resolved.status == .struggle {
                let message = remainingToPromotion <= 1
                    ? "One more successful round will move this word to known."
                    : "\(remainingToPromotion) more successful rounds before the word is promoted to known."
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if resolved.status == .known {
                Text("Choosing ‘Need review’ moves the word back to struggles and resets its streak.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Up next")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(upcoming) { word in
                                NextWordChip(word: word, showTranslation: false)
                            }
                        }
                    }
                }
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
        viewModel.practiceAllSentencesRated = false
        syncPracticeReadyState()
    }

    private func canSubmit(batch: PracticeBatch) -> Bool {
        batch.sentences.allSatisfy { sentenceResults[$0.id] != nil }
    }

    private func nextUnratedSentence(after sentenceID: UUID, in batch: PracticeBatch) -> UUID? {
        guard let index = batch.sentences.firstIndex(where: { $0.id == sentenceID }) else { return nil }
        let remaining = batch.sentences.suffix(from: batch.sentences.index(after: index))
        return remaining.first { sentenceResults[$0.id] == nil }?.id
    }

    private func syncPracticeReadyState() {
        let ready = isCurrentBatchReady
        if viewModel.practiceAllSentencesRated != ready {
            viewModel.practiceAllSentencesRated = ready
        }
    }

    private func performPrimaryAction() {
        if let batch = viewModel.activeBatch, canSubmit(batch: batch) {
            submit(batch: batch)
        } else {
            viewModel.requestNextBatch()
        }
    }

    private var dueNowCount: Int {
        viewModel.words.filter { $0.status != .queued && $0.isDueForReview }.count
    }

    private func attemptsToday(for word: WordState) -> Int {
        let calendar = Calendar.current
        return word.history.filter { calendar.isDateInToday($0.timestamp) }.count
    }

    private func upcomingTargets(excluding currentID: UUID) -> [WordState] {
        viewModel.words
            .filter { $0.id != currentID && $0.status != .queued }
            .sorted { lhs, rhs in
                if lhs.isDueForReview != rhs.isDueForReview {
                    return lhs.isDueForReview && !rhs.isDueForReview
                }
                return lhs.nextReviewDate < rhs.nextReviewDate
            }
            .prefix(3)
            .map { $0 }
    }

    private var likelyDueTomorrowCount: Int {
        let horizon = Date().addingTimeInterval(36 * 60 * 60)
        return viewModel.words.filter {
            $0.status != .queued && !$0.isDueForReview && $0.nextReviewDate <= horizon
        }.count
    }

    private func isTranslationVisible(for word: WordState) -> Bool {
        revealedTranslations.contains(word.id)
    }

    private func toggleTranslation(for word: WordState) {
        if revealedTranslations.contains(word.id) {
            revealedTranslations.remove(word.id)
        } else {
            revealedTranslations.insert(word.id)
        }
    }

    private func handleTokenTap(_ token: SentenceToken) {
        guard !flaggedTokenIDs.contains(token.id), !flaggedNormalizedTokens.contains(token.normalized), !viewModel.isTokenAlreadyStruggle(token) else {
            return
        }
        let suggestion = viewModel.suggestedParentWord(for: token)
        pendingSelection = TokenSelection(token: token, suggestion: suggestion)
    }

    private func confirmTokenAddition(_ selection: TokenSelection) {
        let token = selection.token
        flaggedTokenIDs.insert(token.id)
        flaggedNormalizedTokens.insert(token.normalized)
        viewModel.registerUnknownToken(token)
        pendingSelection = nil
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
    case completed
}

private struct TokenSelection: Identifiable {
    let token: SentenceToken
    let suggestion: WordState?

    var id: UUID { token.id }
}

private struct SentencePracticeCard: View {
    let sentence: PracticeSentence
    let result: PracticeResult?
    let flaggedTokenIDs: Set<UUID>
    let flaggedNormalizedTokens: Set<String>
    var isTokenAlreadyStruggle: (SentenceToken) -> Bool
    var phase: SentencePhase
    var onAdvancePhase: () -> Void
    var onCancelRating: () -> Void
    var onReopenPhase: () -> Void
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

            if sentence.otherStruggleCount > 1 {
                SoftWarningBadge(text: "⚠︎ Too many struggle words")
            }

            switch phase {
            case .reading:
                Button {
                    onAdvancePhase()
                } label: {
                    Label("Ready to rate", systemImage: "hand.thumbsup")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .keyboardShortcut(.defaultAction)
            case .rating:
                HStack(spacing: 12) {
                    selectableButton(title: "I understood", systemImage: "checkmark.circle", desired: .correct)
                    selectableButton(title: "Need review", systemImage: "xmark.circle", desired: .wrong)
                    Button {
                        onCancelRating()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.title3)
                    }
                    .buttonStyle(.bordered)
                    .help("Cancel rating and re-read")
                }
                .overlay(
                    Button(action: onCancelRating) {
                        EmptyView()
                    }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                )
            case .completed:
                HStack(spacing: 12) {
                    ResultPill(result: result ?? .wrong)
                    Spacer()
                    Button {
                        onReopenPhase()
                    } label: {
                        Label("Adjust", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.bordered)
                    .help("Change your rating")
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
        .keyboardShortcut(desired == .correct ? "1" : "2", modifiers: [])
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
        WrapLayout(spacing: 4, lineSpacing: 6) {
            ForEach(fragments) { fragment in
                if let token = fragment.token {
                    TokenChip(
                        token: token,
                        displayText: fragment.text,
                        isFlagged: flaggedTokenIDs.contains(token.id) || flaggedNormalizedTokens.contains(token.normalized),
                        isAlreadyTracked: isTokenAlreadyStruggle(token),
                        onTap: { onTokenTapped(token) }
                    )
                } else if fragment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                    Text(fragment.text)
                        .font(.title3)
                }
            }
        }
    }
}

private struct TokenChip: View {
    let token: SentenceToken
    let displayText: String
    let isFlagged: Bool
    let isAlreadyTracked: Bool
    var onTap: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(displayText)
                    .font(.title3)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .alignmentGuide(.firstTextBaseline) { dimensions in
                        dimensions[.firstTextBaseline]
                    }
                if isFlagged || isAlreadyTracked {
                    Image(systemName: "bookmark.fill")
                        .font(.footnote)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(backgroundColor, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isFlagged || isAlreadyTracked)
        .help(helpText)
        .alignmentGuide(.firstTextBaseline) { dimensions in
            dimensions[.firstTextBaseline]
        }
        .onHover { hovering in
            isHovering = hovering
        }
    }

    private var backgroundColor: Color {
        if isFlagged || isAlreadyTracked {
            return Color.orange.opacity(isHovering ? 0.45 : 0.35)
        }
        switch token.role {
        case .struggle:
            return Color.blue.opacity(isHovering ? 0.28 : 0.22)
        case .known:
            return Color.gray.opacity(isHovering ? 0.18 : 0.08)
        case .novel:
            return Color.yellow.opacity(isHovering ? 0.28 : 0.2)
        }
    }

    private var helpText: String {
        if isFlagged || isAlreadyTracked {
            return "Already in your study list"
        }
        switch token.role {
        case .struggle:
            return "Target word – required in every sentence"
        case .known:
            return "Known support word"
        case .novel:
            return "Click to add this surface form to struggles"
        }
    }
}

private struct InfoChip: View {
    let title: String
    let value: String
    var accent: Color = Color.gray.opacity(0.08)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct NoticeBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
            Text(message)
                .font(.subheadline)
        }
        .padding(12)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct ReviewQueueBanner: View {
    let count: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
            Text(count == 1 ? "1 word due for review" : "\(count) words due for review")
                .font(.subheadline)
            Spacer()
        }
        .padding(12)
        .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct SoftWarningBadge: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
            Text(text)
        }
        .font(.footnote)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.2), in: Capsule())
    }
}

private struct ResultPill: View {
    let result: PracticeResult

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: result == .correct ? "checkmark.circle.fill" : "arrow.counterclockwise")
            Text(result == .correct ? "Understood" : "Review again")
        }
        .font(.subheadline)
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(result == .correct ? Color.green.opacity(0.25) : Color.red.opacity(0.25), in: Capsule())
    }
}

private struct NextWordChip: View {
    let word: WordState
    var showTranslation: Bool = false

    private var displayTranslation: String? {
        guard showTranslation else { return nil }
        return word.translation
    }

    var body: some View {
        let relative = relativeText
        HStack(spacing: 6) {
            Text(word.term)
                .fontWeight(.semibold)
            if let translation = displayTranslation {
                Text("·")
                Text(translation)
                    .foregroundStyle(.secondary)
            }
            Text(relative)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(backgroundColor, in: Capsule())
        .help(helpText)
    }

    private var backgroundColor: Color {
        word.isDueForReview ? Color.red.opacity(0.18) : Color.blue.opacity(0.12)
    }

    private var relativeText: String {
        if word.isDueForReview {
            return "due now"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: word.nextReviewDate, relativeTo: Date())
    }

    private var helpText: String {
        if word.isDueForReview {
            return "Due now"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "Next review: \(formatter.string(from: word.nextReviewDate))"
    }
}

#Preview {
    PracticeView()
        .environmentObject(AppViewModel())
}
