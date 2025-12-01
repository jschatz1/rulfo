import SwiftUI

@main
struct RulfoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Settings window (accessible via menu)
        Settings {
            SettingsView()
        }
    }
}

/// Settings view for preferences
struct SettingsView: View {
    @StateObject private var status = ServerStatus.shared

    var body: some View {
        Form {
            Section("Server Status") {
                LabeledContent("Server", value: status.serverState.statusText)
                LabeledContent("Model", value: status.modelState.statusText)
                LabeledContent("Requests", value: "\(status.requestCount)")
            }

            Section("Server Configuration") {
                LabeledContent("Port", value: "7842")
                LabeledContent("URL", value: "http://127.0.0.1:7842")
            }

            Section("Model") {
                LabeledContent("Name", value: "Qwen2.5-7B-Instruct Q4_K_M")
                LabeledContent("Location", value: ModelLocator.applicationSupportDirectory().path)
            }
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 300)
        .padding()
    }
}
