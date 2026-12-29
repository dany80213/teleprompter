import SwiftUI

struct PrompterView: View {
    let script: Script
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var controller = PrompterController()
    @State private var showingSettings = false

    var body: some View {
        let value = settings.value
        ZStack {
            Color(uiColor: UIColor(hex: value.backgroundHex)).ignoresSafeArea()

            ZStack {
                PrompterTextSurface(controller: controller, text: script.text, settings: value) {
                    controller.toggle()
                }
                if value.showsGuide {
                    ReadingGuide(position: value.guidePosition, color: Color(uiColor: UIColor(hex: value.textHex)))
                }
            }
            .scaleEffect(x: value.mirrorHorizontal ? -1 : 1, y: value.mirrorVertical ? -1 : 1)
            .ignoresSafeArea()

            if let count = controller.countdown {
                Text("\(count)")
                    .font(.system(size: 220, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 340, height: 340)
                    .background(.black.opacity(0.75), in: .circle)
                    .scaleEffect(x: value.mirrorHorizontal ? -1 : 1, y: value.mirrorVertical ? -1 : 1)
                    .allowsHitTesting(false)
            }

            if !controller.isActive {
                controls.transition(.opacity)
            }
            shortcuts
        }
        .animation(.easeOut(duration: 0.2), value: controller.isActive)
        .statusBarHidden()
        .persistentSystemOverlays(controller.isActive ? .hidden : .automatic)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            controller.pause()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 48, height: 48)
                }
                .accessibilityLabel("Chiudi")
                Spacer()
                Button { showingSettings = true } label: {
                    Image(systemName: "textformat.size").frame(width: 48, height: 48)
                }
                .accessibilityLabel("Aspetto del testo")
                .popover(isPresented: $showingSettings) {
                    SettingsPanel()
                        .frame(width: 400, height: 680)
                        .environment(settings)
                        // Il vetro di sistema è illeggibile sopra al testo grande.
                        .presentationBackground(Color(uiColor: .systemGroupedBackground))
                }
            }
            .buttonStyle(FloatingButtonStyle())
            Spacer()
            PlaybackBar(controller: controller, words: script.wordCount)
        }
        .font(.title3.weight(.semibold))
        .padding(20)
        .environment(\.colorScheme, .dark)
    }

    /// Tastiera, telecomandi e pedali Bluetooth, che inviano spazio, frecce o cambio pagina.
    private var shortcuts: some View {
        Group {
            Button("Avvia o ferma") { controller.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("Più veloce") { settings.value.changeSpeed(by: 5) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("Più lento") { settings.value.changeSpeed(by: -5) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("Indietro") { controller.skip(lines: -2) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Avanti") { controller.skip(lines: 2) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Pagina su") { controller.skip(lines: -4) }.keyboardShortcut(.pageUp, modifiers: [])
            Button("Pagina giù") { controller.skip(lines: 4) }.keyboardShortcut(.pageDown, modifiers: [])
            Button("Chiudi") { dismiss() }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FloatingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(Color(white: configuration.isPressed ? 0.35 : 0.17), in: .circle)
            .contentShape(.circle)
    }
}

private struct ReadingGuide: View {
    let position: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            HStack {
                Image(systemName: "arrowtriangle.right.fill")
                Spacer()
                Image(systemName: "arrowtriangle.left.fill")
            }
            .font(.system(size: 26))
            .foregroundStyle(color.opacity(0.7))
            .padding(.horizontal, 8)
            .position(x: geo.size.width / 2, y: geo.size.height * position)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PlaybackBar: View {
    let controller: PrompterController
    let words: Int
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Text("\(Int((controller.progress * 100).rounded()))%")
                    .frame(width: 56, alignment: .leading)
                Slider(value: Binding(get: { controller.progress }, set: { controller.seek(to: $0) }))
                    .accessibilityLabel("Posizione nel testo")
                Text("-" + durationText(words: words, wordsPerMinute: settings.value.wordsPerMinute,
                                        fraction: 1 - controller.progress))
                    .frame(width: 64, alignment: .trailing)
                    .accessibilityLabel("Tempo rimanente")
            }
            .font(.subheadline.weight(.medium)).monospacedDigit()

            HStack(spacing: 10) {
                icon("backward.end.fill", "Torna all'inizio") { controller.seek(to: 0) }
                icon("chevron.up", "Indietro di due righe") { controller.skip(lines: -2) }
                Button { controller.start() } label: {
                    Image(systemName: "play.fill")
                        .font(.title2)
                        .foregroundStyle(.black)
                        .frame(width: 60, height: 60)
                        .background(.white, in: .circle)
                }
                .accessibilityLabel("Avvia")
                icon("chevron.down", "Avanti di due righe") { controller.skip(lines: 2) }

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(settings.value.wordsPerMinute)) parole al minuto")
                        .font(.subheadline.weight(.medium)).monospacedDigit()
                    Slider(value: $settings.value.wordsPerMinute, in: PrompterSettings.speedRange, step: 5)
                        .accessibilityLabel("Velocità")
                }
                .padding(.leading, 10)
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .padding(.horizontal, 22).padding(.vertical, 16)
        .frame(maxWidth: 720)
        .background(Color(white: 0.17), in: .rect(cornerRadius: 28))
    }

    private func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(label)
    }
}
