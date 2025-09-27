import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }
}

@main
struct NPlusOneTutorApp: App {
    @StateObject private var viewModel = AppViewModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
        }
        .commands {
            CommandMenu("Practice") {
                Button("Next Batch") {
                    if viewModel.activeBatch == nil {
                        viewModel.requestNextBatch()
                    } else {
                        NotificationCenter.default.post(name: .practicePrimaryActionRequested, object: nil)
                    }
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(!viewModel.canTriggerPracticePrimaryAction)
            }
        }
    }
}
