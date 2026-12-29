import SwiftUI

@main
struct TeleprompterApp: App {
    @State private var library: ScriptLibrary
    @State private var inbox: RelayInbox
    @State private var settings = SettingsStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let library = ScriptLibrary()
        _library = State(initialValue: library)
        _inbox = State(initialValue: RelayInbox(library: library))
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(library)
                .environment(settings)
                .environment(inbox)
                .task(id: scenePhase) {
                    // Chi ha un link ancora valido può inviare anche a schermata Ricevi chiusa.
                    while scenePhase == .active, !Task.isCancelled {
                        await inbox.poll()
                        try? await Task.sleep(for: .seconds(20))
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { library.saveNow() }
        }
    }
}
