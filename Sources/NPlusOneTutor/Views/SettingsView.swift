import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var scaffoldInput: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("OpenAI")
                .font(.headline)

            MacSecureField(text: $viewModel.apiKey, placeholder: "API Key")
                .frame(width: 360)

            Text("The key is stored securely in your macOS Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Text("Practice configuration")
                .font(.headline)

            Stepper(value: binding(for: \UserConfig.nSentencesPerWord), in: 1...6) {
                Text("Sentences per batch: \(viewModel.userConfig.nSentencesPerWord)")
            }
            .frame(maxWidth: 360, alignment: .leading)

            Stepper(value: binding(for: \UserConfig.promotionThreshold), in: 1...6) {
                Text("Promotion threshold: \(viewModel.userConfig.promotionThreshold) batches correct")
            }
            .frame(maxWidth: 360, alignment: .leading)

            Stepper(value: binding(for: \UserConfig.maxAttemptsBeforeSimplify), in: 1...10) {
                Text("Simplify after \(viewModel.userConfig.maxAttemptsBeforeSimplify) failed batches")
            }
            .frame(maxWidth: 360, alignment: .leading)

            HStack {
                Text("Recycle ratio")
                Slider(value: binding(for: \UserConfig.recycleRatio), in: 0...0.5, step: 0.05)
                Text("\(Int(viewModel.userConfig.recycleRatio * 100))%")
                    .frame(width: 40, alignment: .trailing)
            }
            .frame(maxWidth: 360)

            Divider()

            Text("Language")
                .font(.headline)

            MacTextField(text: binding(for: \UserConfig.languageCode), placeholder: "Target language code")
                .frame(width: 360)

            MacTextField(text: $scaffoldInput, placeholder: "Scaffold words (comma separated)", onCommit: updateScaffolds)
                .frame(width: 360)

            Button("Update scaffold words", action: updateScaffolds)

            Divider()

            Text("Diagnostics")
                .font(.headline)

            if let debug = viewModel.lastGenerationDebugSummary {
                ScrollView {
                    Text(debug)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)

                HStack {
                    Button("Copy to clipboard") {
                        copyToClipboard(debug)
                    }
                    Button("Clear") {
                        viewModel.lastGenerationDebugSummary = nil
                    }
                }
            } else {
                Text("No generation logs yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if viewModel.telemetry.totalRequests > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Batch rejection rate: \(formatPercentage(viewModel.telemetry.rejectionRate))")
                    Text("Missing struggle rate: \(formatPercentage(viewModel.telemetry.missingStruggleRate))")
                    Text("Average flagged tokens per batch: \(String(format: "%.2f", viewModel.telemetry.averageFlaggedTokensPerBatch))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            scaffoldInput = viewModel.userConfig.scaffoldWords.joined(separator: ", ")
        }
    }

    private func binding<Value>(for keyPath: WritableKeyPath<UserConfig, Value>) -> Binding<Value> {
        Binding(
            get: { viewModel.userConfig[keyPath: keyPath] },
            set: { newValue in
                viewModel.updateConfig { config in
                    config[keyPath: keyPath] = newValue
                }
            }
        )
    }

    private func updateScaffolds() {
        let words = scaffoldInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        viewModel.updateConfig { config in
            config.scaffoldWords = words
        }
    }

    private func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func formatPercentage(_ value: Double) -> String {
        String(format: "%.1f%%", value * 100)
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppViewModel())
}
