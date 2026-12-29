import SwiftUI
import Observation

enum PrompterAlignment: String, Codable, CaseIterable, Identifiable {
    case left, center, right
    var id: Self { self }
    var ns: NSTextAlignment {
        switch self {
        case .left: .left
        case .center: .center
        case .right: .right
        }
    }
    var symbol: String {
        switch self {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        }
    }
    var label: String {
        switch self {
        case .left: "A sinistra"
        case .center: "Al centro"
        case .right: "A destra"
        }
    }
}

struct PrompterSettings: Codable, Equatable {
    static let speedRange = 40.0...320.0
    static let sizeRange = 24.0...180.0

    var fontID = FontCatalog.system
    var bold = true
    var fontSize = 64.0
    /// Parole al minuto: la velocità di lettura resta uguale anche cambiando grandezza.
    var wordsPerMinute = 130.0
    var lineHeight = 1.3
    var margin = 0.08
    var alignment = PrompterAlignment.left
    var textHex = "FFFFFF"
    var backgroundHex = "000000"
    var showsGuide = true
    var guidePosition = 0.35
    var countdown = 3
    var mirrorHorizontal = false
    var mirrorVertical = false

    mutating func changeSpeed(by delta: Double) {
        wordsPerMinute = min(max(wordsPerMinute + delta, Self.speedRange.lowerBound), Self.speedRange.upperBound)
    }

    mutating func changeSize(by delta: Double) {
        fontSize = min(max(fontSize + delta, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
    }
}

@Observable
final class SettingsStore {
    private static let key = "prompterSettings"

    var value: PrompterSettings {
        didSet {
            guard value != oldValue, let data = try? JSONEncoder().encode(value) else { return }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    init() {
        value = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(PrompterSettings.self, from: $0) } ?? PrompterSettings()
    }
}

enum FontCatalog {
    static let system = "system"
    static let rounded = "rounded"
    static let serif = "serif"
    static let mono = "mono"

    static let featured = [system, rounded, serif, mono]
        + ["Helvetica Neue", "Avenir Next", "Verdana", "Arial", "Georgia", "Futura"]
            .filter(UIFont.familyNames.contains)

    static let others: [String] = {
        // Famiglie di soli simboli: illeggibili come testo.
        let symbols: Set = ["Zapf Dingbats", "Apple Color Emoji", "Bodoni Ornaments", "Party LET"]
        return UIFont.familyNames
            .filter { !featured.contains($0) && !symbols.contains($0) && !$0.hasPrefix(".") }
            .sorted()
    }()

    static func name(_ id: String) -> String {
        switch id {
        case system: "San Francisco"
        case rounded: "San Francisco Rounded"
        case serif: "New York"
        case mono: "San Francisco Mono"
        default: id
        }
    }

    static func font(_ id: String, size: CGFloat, bold: Bool) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        let design: UIFontDescriptor.SystemDesign
        switch id {
        case system: return base
        case rounded: design = .rounded
        case serif: design = .serif
        case mono: design = .monospaced
        default:
            guard UIFont.familyNames.contains(id) else { return base }
            let regular = UIFontDescriptor(fontAttributes: [.family: id])
            let descriptor = bold ? regular.withSymbolicTraits(.traitBold) ?? regular : regular
            return UIFont(descriptor: descriptor, size: size)
        }
        return base.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? base
    }
}

extension UIColor {
    convenience init(hex: String) {
        let value = UInt32(hex, radix: 16) ?? 0
        self.init(red: CGFloat(value >> 16 & 0xFF) / 255,
                  green: CGFloat(value >> 8 & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ c: CGFloat) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
    }
}

func durationText(words: Int, wordsPerMinute: Double, fraction: Double = 1) -> String {
    let seconds = Int((Double(words) / wordsPerMinute * 60 * fraction).rounded())
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}
