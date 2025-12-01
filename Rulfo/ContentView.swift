import SwiftUI

struct ContentView: View {
    @State private var input = "We will circle back on this item because it is important for the future of the project."
    @State private var output = ""
    @State private var busy = false
    @State private var selectedMode: RewriteMode = .clearer

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Input")
                .font(.headline)
            TextEditor(text: $input)
                .font(.body)
                .frame(minHeight: 160)
                .border(Color.secondary.opacity(0.3))

            HStack(spacing: 12) {
                ForEach(RewriteMode.allCases, id: \.self) { mode in
                    Button(mode.rawValue.capitalized) {
                        run(mode)
                    }
                    .disabled(busy)
                    .buttonStyle(.bordered)
                }
            }

            if busy {
                ProgressView("Rewriting...")
                    .progressViewStyle(.linear)
            }

            Text("Result")
                .font(.headline)
            TextEditor(text: $output)
                .font(.body)
                .frame(minHeight: 160)
                .border(Color.secondary.opacity(0.3))

            Spacer()
        }
        .padding()
        .frame(minWidth: 600, minHeight: 500)
    }

    private func run(_ mode: RewriteMode) {
        busy = true
        output = ""

        let inputText = input  // Capture for sendable closure
        Task.detached(priority: .userInitiated) {
            do {
                let modelURL = ModelLocator.modelURL()
                let config = LLMEngine.Config(modelPath: modelURL.path)
                let engine = try LLMEngine(config: config)
                let result = try engine.rewrite(text: inputText, mode: mode)
                await MainActor.run {
                    self.output = result
                    self.busy = false
                }
            } catch {
                await MainActor.run {
                    self.output = "Error: \(error.localizedDescription)"
                    self.busy = false
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
