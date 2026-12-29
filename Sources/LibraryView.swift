import SwiftUI

struct LibraryView: View {
    @Environment(ScriptLibrary.self) private var library
    @Environment(RelayInbox.self) private var inbox
    @State private var selection: UUID?
    @State private var search = ""
    @State private var importing = false
    @State private var receiving = false
    @State private var toDelete: Script?

    private var visible: [Script] {
        guard !search.isEmpty else { return library.scripts }
        return library.scripts.filter {
            $0.displayTitle.localizedStandardContains(search) || $0.text.localizedStandardContains(search)
        }
    }

    var body: some View {
        @Bindable var library = library
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(visible) { script in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if inbox.unread.contains(script.id) {
                                Circle().fill(.tint).frame(width: 9, height: 9).accessibilityLabel("Nuovo")
                            }
                            Text(script.displayTitle).font(.headline).lineLimit(1)
                        }
                        Text("\(script.wordCount) parole · \(script.updatedAt.formatted(.dateTime.day().month().locale(Locale(identifier: "it"))))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                    .tag(script.id)
                    .swipeActions {
                        Button("Elimina", systemImage: "trash") { toDelete = script }.tint(.red)
                    }
                    .contextMenu {
                        Button("Duplica", systemImage: "plus.square.on.square") {
                            selection = library.duplicate(script.id)
                        }
                        Button("Elimina", systemImage: "trash", role: .destructive) { toDelete = script }
                    }
                }
            }
            .overlay {
                if visible.isEmpty && !search.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .safeAreaInset(edge: .bottom) {
                Button { receiving = true } label: {
                    Label("Ricevi un testo", systemImage: "qrcode")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .padding(16)
            }
            .searchable(text: $search, prompt: "Cerca nei testi")
            .navigationTitle("Testi")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Importa file", systemImage: "square.and.arrow.down") { importing = true }
                    Button("Nuovo testo", systemImage: "square.and.pencil") { selection = library.add() }
                        .keyboardShortcut("n")
                }
            }
        } detail: {
            if let selection, library.script(selection) != nil {
                EditorView(scriptID: selection).id(selection)
            } else {
                ContentUnavailableView {
                    Label("Nessun testo aperto", systemImage: "text.alignleft")
                } description: {
                    Text("Scegline uno dall'elenco o creane uno nuovo.")
                } actions: {
                    Button("Nuovo testo") { selection = library.add() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: selection) { _, id in
            if let id { inbox.unread.remove(id) }
        }
        .onAppear { if selection == nil { selection = library.scripts.first?.id } }
        .fileImporter(isPresented: $importing, allowedContentTypes: TextExtractor.supportedTypes) { result in
            switch result {
            case .success(let url): importFile(url)
            case .failure(let error): library.errorMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $receiving) {
            ReceiveView { selection = $0 }
        }
        .onOpenURL(perform: openIncoming)
        .confirmationDialog("Eliminare questo testo?", isPresented: Binding(
            get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }
        ), titleVisibility: .visible, presenting: toDelete) { script in
            Button("Elimina", role: .destructive) {
                if selection == script.id { selection = nil }
                library.delete(script.id)
            }
            Button("Annulla", role: .cancel) {}
        } message: { script in
            Text("\u{201C}\(script.displayTitle)\u{201D} non si potrà recuperare.")
        }
        .alert("Attenzione", isPresented: Binding(
            get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    private func importFile(_ url: URL) {
        do {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let text = try TextExtractor.text(from: Data(contentsOf: url), fileName: url.lastPathComponent)
            receiving = false
            selection = library.add(title: url.deletingPathExtension().lastPathComponent, text: text)
        } catch {
            library.errorMessage = error.localizedDescription
        }
    }

    /// File toccato in Messaggi, Mail o File, oppure arrivato con AirDrop: iOS ne lascia una copia in Inbox.
    private func openIncoming(_ url: URL) {
        guard url.isFileURL else { return }
        importFile(url)
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
