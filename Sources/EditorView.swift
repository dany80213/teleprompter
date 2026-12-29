import SwiftUI

struct EditorView: View {
    let scriptID: UUID
    @Environment(ScriptLibrary.self) private var library
    @Environment(SettingsStore.self) private var settings
    @State private var prompting = false
    @FocusState private var editing: Bool

    private var script: Script { library.script(scriptID) ?? Script() }

    var body: some View {
        let title = Binding(get: { script.title }, set: { library.update(scriptID, title: $0) })
        let text = Binding(get: { script.text }, set: { library.update(scriptID, text: $0) })

        VStack(alignment: .leading, spacing: 0) {
            TextField("Titolo", text: title)
                .font(.largeTitle.bold())
                .padding(.horizontal, 5)
            Text("\(script.wordCount) parole · circa \(durationText(words: script.wordCount, wordsPerMinute: settings.value.wordsPerMinute)) a \(Int(settings.value.wordsPerMinute)) parole al minuto")
                .font(.subheadline).monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 8)
            TextEditor(text: text)
                .font(.title3)
                .lineSpacing(6)
                .focused($editing)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if script.text.isEmpty {
                        Text("Scrivi o incolla qui il tuo testo")
                            .font(.title3).foregroundStyle(.tertiary)
                            .padding(.top, 8).padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = false
                    prompting = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        Text("Avvia")
                    }
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(script.isBlank)
                .keyboardShortcut(.return)
            }
        }
        .task {
            // Un testo nuovo è pronto da scrivere, senza dover toccare il campo.
            if script.isBlank && script.title.isEmpty { editing = true }
        }
        .fullScreenCover(isPresented: $prompting) {
            PrompterView(script: script)
        }
    }
}
