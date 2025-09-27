import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            UploadView()
                .tabItem { Label("Upload", systemImage: "square.and.arrow.down") }
                .tag(0)

            ClassificationView()
                .tabItem { Label("Classify", systemImage: "checkmark.circle") }
                .tag(1)

            PracticeView()
                .tabItem { Label("Practice", systemImage: "pencil.circle") }
                .tag(2)

            StatsView()
                .tabItem { Label("Stats", systemImage: "chart.bar") }
                .tag(3)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(4)
        }
        .frame(minWidth: 960, minHeight: 600)
        .alert(item: $viewModel.backupPrompt) { prompt in
            Alert(
                title: Text("Restore backup?"),
                message: Text("We detected an issue loading your data. Restore the most recent backup?"),
                primaryButton: .default(Text("Restore")) {
                    viewModel.restoreBackup()
                },
                secondaryButton: .cancel {
                    viewModel.dismissBackupPrompt()
                }
            )
        }
        .alert(item: $viewModel.lastError) { error in
            Alert(title: Text("Something went wrong"), message: Text(error.message), dismissButton: .default(Text("OK")))
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppViewModel())
}
