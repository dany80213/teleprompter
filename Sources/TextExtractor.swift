import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers

/// Ricava il testo semplice dai formati in cui di solito arriva un discorso.
enum TextExtractor {
    static let docx = UTType("org.openxmlformats.wordprocessingml.document")
    static let supportedTypes: [UTType] = [.plainText, .rtf, .pdf] + [docx].compactMap { $0 }

    enum Failure: LocalizedError {
        case unsupported(String), unreadable, noText
        var errorDescription: String? {
            switch self {
            case .unsupported(let ext):
                "Il formato \(ext.isEmpty ? "di questo file" : ".\(ext)") non è supportato. Vanno bene Word (.docx), PDF, RTF e testo."
            case .unreadable: "Il file è danneggiato o protetto."
            case .noText: "Nel file non c'è testo. Se è una scansione, il testo va copiato a mano."
            }
        }
    }

    static func text(from data: Data, fileName: String) throws -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let raw: String
        switch ext {
        case "txt", "text", "md": raw = plain(data)
        case "rtf":
            guard let rich = try? NSAttributedString(
                data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
            else { throw Failure.unreadable }
            raw = rich.string
        case "pdf":
            guard let pdf = PDFDocument(data: data), !pdf.isLocked else { throw Failure.unreadable }
            raw = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        case "docx": raw = try DocxReader.text(from: data)
        default: throw Failure.unsupported(ext)
        }
        let result = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw Failure.noText }
        return result
    }

    private static func plain(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }
}

/// Un .docx è uno ZIP: qui si legge solo word/document.xml.
private enum DocxReader {
    static func text(from data: Data) throws -> String {
        guard let xml = entry("word/document.xml", in: [UInt8](data)) else { throw TextExtractor.Failure.unreadable }
        let collector = Collector()
        let parser = XMLParser(data: xml)
        parser.delegate = collector
        guard parser.parse() else { throw TextExtractor.Failure.unreadable }
        return collector.text
    }

    private static func entry(_ name: String, in b: [UInt8]) -> Data? {
        func number(_ at: Int, _ count: Int) -> Int? {
            guard at >= 0, at + count <= b.count else { return nil }
            return (0..<count).reduce(0) { $0 | Int(b[at + $1]) << (8 * $1) }
        }
        // Il sommario dello ZIP si trova partendo dal fondo del file.
        guard b.count >= 22,
              let end = stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1)
                .first(where: { number($0, 4) == 0x0605_4B50 }),
              let count = number(end + 10, 2), var at = number(end + 16, 4) else { return nil }
        for _ in 0..<count {
            guard number(at, 4) == 0x0201_4B50,
                  let method = number(at + 10, 2), let size = number(at + 20, 4),
                  let nameLength = number(at + 28, 2), let extra = number(at + 30, 2),
                  let comment = number(at + 32, 2), let local = number(at + 42, 4),
                  at + 46 + nameLength <= b.count else { return nil }
            if String(decoding: b[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self) == name {
                guard let localName = number(local + 26, 2), let localExtra = number(local + 28, 2) else { return nil }
                let start = local + 30 + localName + localExtra
                guard start + size <= b.count else { return nil }
                let content = Data(b[start..<(start + size)])
                switch method {
                case 0: return content
                case 8: return try? (content as NSData).decompressed(using: .zlib) as Data
                default: return nil
                }
            }
            at += 46 + nameLength + extra + comment
        }
        return nil
    }

    private final class Collector: NSObject, XMLParserDelegate {
        var text = ""
        private var inText = false
        /// Le caselle di testo compaiono due volte: la copia "Fallback" va ignorata.
        private var fallbackDepth = 0

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            if name == "mc:Fallback" { fallbackDepth += 1 }
            guard fallbackDepth == 0 else { return }
            switch name {
            case "w:t": inText = true
            case "w:tab": text += " "
            case "w:br", "w:cr": text += "\n"
            default: break
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "mc:Fallback" { fallbackDepth -= 1 }
            guard fallbackDepth == 0 else { return }
            if name == "w:t" { inText = false }
            if name == "w:p" { text += "\n" }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inText { text += string }
        }
    }
}
