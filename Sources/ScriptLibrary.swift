import Foundation
import Observation

struct Script: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var text = ""
    var updatedAt = Date()

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return firstLine.isEmpty ? "Senza titolo" : String(firstLine.prefix(60))
    }

    var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var wordCount: Int { text.split(whereSeparator: \.isWhitespace).count }
}

/// I testi dell'utente, salvati in un file JSON dentro l'app.
@Observable
final class ScriptLibrary {
    private(set) var scripts: [Script] = []
    /// Valorizzato se un salvataggio o una lettura non riesce, così l'interfaccia può avvisare.
    var errorMessage: String?

    @ObservationIgnored private var pendingSave: DispatchWorkItem?
    @ObservationIgnored private let fileURL: URL

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "testi.json")
        load()
    }

    func script(_ id: UUID) -> Script? { scripts.first { $0.id == id } }

    @discardableResult
    func add(title: String = "", text: String = "") -> UUID {
        let script = Script(title: title, text: text)
        scripts.insert(script, at: 0)
        scheduleSave()
        return script.id
    }

    func update(_ id: UUID, title: String? = nil, text: String? = nil) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        var script = scripts[index]
        if let title { script.title = title }
        if let text { script.text = text }
        guard script != scripts[index] else { return }
        script.updatedAt = Date()
        scripts[index] = script
        scheduleSave()
    }

    func duplicate(_ id: UUID) -> UUID? {
        guard let original = script(id) else { return nil }
        return add(title: original.displayTitle + " (copia)", text: original.text)
    }

    func delete(_ id: UUID) {
        scripts.removeAll { $0.id == id }
        scheduleSave()
    }

    /// false se il salvataggio non è riuscito.
    @discardableResult
    func saveNow() -> Bool {
        guard let work = pendingSave else { return true }
        work.cancel()
        return save()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    @discardableResult
    private func save() -> Bool {
        pendingSave = nil
        do {
            try JSONEncoder().encode(scripts).write(to: fileURL, options: .atomic)
            return true
        } catch {
            errorMessage = "Non riesco a salvare i testi: \(error.localizedDescription)"
            return false
        }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            scripts = [Script(title: "Testo di prova", text: Self.sample)]
            return
        }
        do {
            scripts = try JSONDecoder().decode([Script].self, from: Data(contentsOf: fileURL))
        } catch {
            // Metti da parte il file illeggibile invece di sovrascriverlo al prossimo salvataggio.
            let backup = fileURL.deletingLastPathComponent()
                .appending(path: "testi-danneggiati-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            errorMessage = "Non riesco a leggere i testi salvati. Ne ho conservato una copia."
        }
    }

    private static let sample = """
    Ciao e benvenuto nel tuo teleprompter.

    Questo testo scorre da solo, alla velocità che scegli tu. Leggi la riga indicata dalle due frecce e tieni lo sguardo vicino all'obiettivo.

    Tocca lo schermo per fermarti. Toccalo di nuovo per ripartire.

    Se perdi il segno, trascina il testo con un dito: lo scorrimento riprende da dove lo lasci.

    Dal pulsante con le due A puoi cambiare carattere, grandezza, colori, margini e altezza della riga di lettura.

    La velocità è in parole al minuto. Per una lettura tranquilla parti da centotrenta, poi aggiusta con lo slider mentre provi.

    Usi un vetro riflettente davanti alla telecamera? Attiva lo specchio orizzontale e il testo si leggerà dritto nel riflesso.

    Quando sei pronto, cancella queste righe e incolla il tuo testo. Buona registrazione!
    """
}
