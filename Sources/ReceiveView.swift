import SwiftUI
import CoreImage.CIFilterBuiltins

struct ReceiveView: View {
    let onOpen: (UUID) -> Void
    @Environment(ScriptLibrary.self) private var library
    @Environment(RelayInbox.self) private var inbox
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// Riserva per quando manca internet: collegamento diretto sulla stessa rete.
    @State private var receiver = TextReceiver()
    @State private var mode = Mode.code
    @State private var modeChosen = false

    private enum Mode { case code, airDrop }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let id = inbox.lastReceived, let script = library.script(id) { received(script) }
                    Picker("Come ricevere", selection: Binding(
                        get: { mode }, set: { mode = $0; modeChosen = true }
                    )) {
                        Text("Codice").tag(Mode.code)
                        Text("AirDrop").tag(Mode.airDrop)
                    }
                    .pickerStyle(.segmented)
                    switch (mode, inbox.state) {
                    case (.airDrop, _):
                        airDrop
                    case (.code, .connecting):
                        ProgressView("Preparo il codice…").frame(height: 292)
                    case (.code, .ready):
                        if let room = inbox.current { online(room) }
                    case (.code, .offline):
                        offline
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Ricevi un testo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } }
            }
        }
        .animation(.easeOut(duration: 0.2), value: inbox.lastReceived)
        .sensoryFeedback(.success, trigger: inbox.lastReceived) { _, new in new != nil }
        .task {
            receiver.onReceive = { incoming in
                MainActor.assumeIsolated {
                    _ = inbox.deliver(doc: incoming.doc, title: incoming.title, text: incoming.text)
                }
            }
            await inbox.prepareLink()
            while !Task.isCancelled {
                if scenePhase == .active { await inbox.poll() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            receiver.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: inbox.state) {
            updateReceiver()
            // Senza internet AirDrop è la via più semplice, ma non scavalcare una scelta fatta a mano.
            if inbox.state == .offline, !modeChosen { mode = .airDrop }
        }
        .onChange(of: scenePhase) { updateReceiver() }
    }

    private func updateReceiver() {
        // In background iOS chiude la connessione diretta: riaprila al ritorno.
        if inbox.state != .offline || scenePhase == .background {
            receiver.stop()
        } else if scenePhase == .active {
            receiver.start()
        }
    }

    @ViewBuilder
    private func online(_ room: RelayInbox.Room) -> some View {
        code(room.link)
        Text("Fai inquadrare il codice con la fotocamera").font(.title3.bold())
        Text("Si apre una pagina dove incollare il testo o scegliere un file. Funziona con qualsiasi connessione. Se la persona è lontana, mandale il link.")
            .foregroundStyle(.secondary)
        ShareLink(item: room.link, message: Text("Apri il link e incolla il testo per il teleprompter.")) {
            Label("Condividi link", systemImage: "square.and.arrow.up").frame(minHeight: 30)
        }
        .buttonStyle(.bordered)
        let italian = Locale(identifier: "it")
        Text("Il link vale fino alle \(room.expires.formatted(.dateTime.hour().minute().locale(italian))) di \(room.expires.formatted(.dateTime.weekday(.wide).locale(italian))).")
            .font(.footnote).foregroundStyle(.secondary)
    }

    /// AirDrop usa Bluetooth e un collegamento diretto: niente internet e niente rete comune.
    /// Il file arriva all'app tramite onOpenURL, il testo copiato tramite Incolla.
    private var airDrop: some View {
        VStack(spacing: 18) {
            Text(inbox.state == .offline ? "Non c'è internet: usa AirDrop" : "Ricevi con AirDrop").font(.title3.bold())
            Text("Per iPhone, iPad e Mac vicini. Wi‑Fi e Bluetooth devono essere accesi, ma non serve essere collegati a una rete.")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 16) {
                step(1, "Sull'iPad", "Apri Centro di Controllo, tieni premuto il riquadro delle connessioni, tocca AirDrop e scegli «Tutti per 10 minuti».")
                step(2, "Sull'altro telefono", "Apri il documento, tocca Condividi, poi AirDrop, e scegli questo iPad. Se l'iPad mostra un codice, dettalo all'altra persona.")
                step(3, "Di nuovo sull'iPad", "Accetta e, se te lo chiede, apri con Teleprompter.")
            }
            .multilineTextAlignment(.leading)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 16))
            HStack(spacing: 16) {
                Text("Si è aperto in Note o in un'altra app? Copia il testo e incollalo qui.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                PasteButton(payloadType: String.self) { items in
                    Task { @MainActor in paste(items.joined(separator: "\n")) }
                }
                .buttonBorderShape(.capsule)
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.headline).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func paste(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onOpen(library.add(title: "", text: text))
        dismiss()
    }

    @ViewBuilder
    private var offline: some View {
        if let address = receiver.address {
            code(address)
            Text("Internet non disponibile").font(.title3.bold())
            Text("Puoi ricevere lo stesso se i due dispositivi sono sullo stesso Wi-Fi, oppure se colleghi l'iPad all'hotspot dell'altro telefono. Tieni aperta questa schermata.")
                .foregroundStyle(.secondary)
        } else {
            ContentUnavailableView(
                "Nessuna connessione", systemImage: "wifi.slash",
                description: Text("Collega l'iPad a internet o all'hotspot dell'altro telefono."))
        }
        Button("Riprova con internet") { Task { await inbox.prepareLink() } }.buttonStyle(.bordered)
    }

    @ViewBuilder
    private func code(_ url: URL) -> some View {
        if let image = Self.qrCode(url.absoluteString) {
            Image(uiImage: image)
                .interpolation(.none).resizable().scaledToFit()
                .frame(width: 260, height: 260)
                .padding(16)
                .background(.white, in: .rect(cornerRadius: 20))
                .accessibilityLabel("Codice QR per inviare un testo")
        }
    }

    private func received(_ script: Script) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
            VStack(alignment: .leading) {
                Text(script.displayTitle).font(.headline).lineLimit(1)
                Text("Ricevuto, \(script.wordCount) parole").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Apri") {
                onOpen(script.id)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 16))
    }

    private static func qrCode(_ string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
