import SwiftUI
import Observation

/// Muove il testo. La posizione è una frazione (0 inizio, 1 fine), così resta
/// valida quando cambiano carattere, grandezza o orientamento.
@Observable
final class PrompterController: NSObject, UITextViewDelegate {
    private(set) var isPlaying = false
    private(set) var progress = 0.0
    private(set) var countdown: Int?

    @ObservationIgnored private weak var textView: PrompterTextView?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var position = 0.0
    @ObservationIgnored private var range = 1.0
    @ObservationIgnored private var lineAdvance = 80.0
    @ObservationIgnored private var lastPublish = 0.0
    @ObservationIgnored private var text = ""
    @ObservationIgnored private var words = 1
    @ObservationIgnored private var settings = PrompterSettings()

    var isActive: Bool { isPlaying || countdown != nil }
    var isAtEnd: Bool { progress >= 0.9999 }

    // MARK: Comandi

    func toggle() { isActive ? pause() : start() }

    func start() {
        guard !isActive else { return }
        if isAtEnd { seek(to: 0) }
        guard settings.countdown > 0 else { return run() }
        countdownTask = Task { @MainActor [weak self, seconds = settings.countdown] in
            for remaining in stride(from: seconds, to: 0, by: -1) {
                self?.countdown = remaining
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            self?.countdown = nil
            self?.run()
        }
    }

    func pause() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
        link?.invalidate()
        link = nil
        isPlaying = false
        progress = position
    }

    func seek(to fraction: Double) {
        position = min(max(fraction, 0), 1)
        progress = position
        applyPosition()
    }

    func skip(lines: Double) {
        seek(to: position + lines * lineAdvance / range)
    }

    private func run() {
        isPlaying = true
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let textView, !textView.isTracking, !textView.isDecelerating else { return }
        // Limita il salto se l'app è rimasta ferma per un attimo.
        let elapsed = min(link.targetTimestamp - link.timestamp, 0.1)
        position = min(position + elapsed * settings.wordsPerMinute / 60 / Double(words), 1)
        applyPosition()
        if position >= 1 {
            pause()
        } else if link.timestamp - lastPublish > 0.2 {
            lastPublish = link.timestamp
            progress = position
        }
    }

    private func applyPosition() {
        textView?.contentOffset = CGPoint(x: 0, y: position * range)
    }

    // MARK: Testo

    func attach(_ view: PrompterTextView, text: String) {
        textView = view
        self.text = text
        words = max(text.split(whereSeparator: \.isWhitespace).count, 1)
        view.delegate = self
        view.onResize = { [weak self] in self?.layout() }
    }

    func apply(_ new: PrompterSettings) {
        let old = settings
        settings = new
        guard let textView else { return }
        textView.backgroundColor = UIColor(hex: new.backgroundHex)
        // Queste voci non toccano l'impaginazione: evita di rifarla.
        var comparable = old
        comparable.wordsPerMinute = new.wordsPerMinute
        comparable.countdown = new.countdown
        comparable.mirrorHorizontal = new.mirrorHorizontal
        comparable.mirrorVertical = new.mirrorVertical
        comparable.showsGuide = new.showsGuide
        comparable.backgroundHex = new.backgroundHex
        if comparable != new || textView.textStorage.length == 0 { layout() }
    }

    private func layout() {
        guard let textView, textView.bounds.width > 0, textView.bounds.height > 0 else { return }
        let size = textView.bounds.size
        let font = FontCatalog.font(settings.fontID, size: settings.fontSize, bold: settings.bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = settings.alignment.ns
        paragraph.lineSpacing = (settings.lineHeight - 1) * font.lineHeight

        textView.isLayingOut = true
        textView.attributedText = NSAttributedString(string: text, attributes: [
            .font: font, .paragraphStyle: paragraph, .foregroundColor: UIColor(hex: settings.textHex),
        ])
        // La prima e l'ultima riga devono poter arrivare entrambe sulla riga di lettura.
        let guide = size.height * settings.guidePosition
        let side = size.width * settings.margin
        textView.textContainerInset = UIEdgeInsets(
            top: guide - font.lineHeight / 2, left: side,
            bottom: size.height - guide - font.lineHeight / 2, right: side)
        textView.layoutIfNeeded()
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let height = textView.layoutManager.usedRect(for: textView.textContainer).height
        range = max(height - font.lineHeight, 1)
        lineAdvance = font.lineHeight * settings.lineHeight
        applyPosition()
        textView.isLayingOut = false
    }

    // MARK: Trascinamento con il dito

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.isTracking || scrollView.isDecelerating else { return }
        position = min(max(scrollView.contentOffset.y / range, 0), 1)
        progress = position
    }
}

final class PrompterTextView: UITextView {
    var onResize: (() -> Void)?
    var isLayingOut = false
    private var lastSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isLayingOut, bounds.size != lastSize else { return }
        lastSize = bounds.size
        onResize?()
    }
}

struct PrompterTextSurface: UIViewRepresentable {
    let controller: PrompterController
    let text: String
    let settings: PrompterSettings
    let onTap: () -> Void

    func makeUIView(context: Context) -> PrompterTextView {
        // TextKit 1: calcola l'altezza esatta anche dei testi lunghi, TextKit 2 la stima.
        let view = PrompterTextView(usingTextLayoutManager: false)
        view.layoutManager.allowsNonContiguousLayout = false
        view.isEditable = false
        view.isSelectable = false
        view.showsVerticalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.textContainer.lineFragmentPadding = 0
        view.scrollsToTop = false
        view.addGestureRecognizer(UITapGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.tapped)))
        controller.attach(view, text: text)
        return view
    }

    func updateUIView(_ view: PrompterTextView, context: Context) {
        context.coordinator.onTap = onTap
        controller.apply(settings)
    }

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    final class Coordinator: NSObject {
        var onTap: () -> Void
        init(onTap: @escaping () -> Void) { self.onTap = onTap }
        @objc func tapped() { onTap() }
    }
}
