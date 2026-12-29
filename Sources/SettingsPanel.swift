import SwiftUI

struct SettingsPanel: View {
    @Environment(SettingsStore.self) private var settings
    @State private var confirmingReset = false

    private static let themes: [(name: String, text: String, background: String)] = [
        ("Bianco su nero", "FFFFFF", "000000"),
        ("Giallo su nero", "FFE14D", "000000"),
        ("Verde su nero", "6BFF8A", "000000"),
        ("Nero su bianco", "000000", "FFFFFF"),
    ]

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Carattere") {
                    NavigationLink {
                        FontList()
                    } label: {
                        LabeledContent("Font") {
                            Text(FontCatalog.name(settings.value.fontID))
                        }
                    }
                    SliderRow("Grandezza", value: $settings.value.fontSize, in: PrompterSettings.sizeRange, step: 2) {
                        "\(Int($0)) pt"
                    }
                    Toggle("Grassetto", isOn: $settings.value.bold)
                }

                Section("Impaginazione") {
                    Picker("Allineamento", selection: $settings.value.alignment) {
                        ForEach(PrompterAlignment.allCases) {
                            Image(systemName: $0.symbol).accessibilityLabel($0.label).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                    SliderRow("Interlinea", value: $settings.value.lineHeight, in: 1...2.2, step: 0.1) {
                        $0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "it")))
                    }
                    SliderRow("Margini", value: $settings.value.margin, in: 0.05...0.3, step: 0.01) {
                        "\(Int(($0 * 100).rounded()))%"
                    }
                }

                Section("Colori") {
                    HStack {
                        ForEach(Self.themes, id: \.name) { theme in
                            let selected = settings.value.textHex == theme.text
                                && settings.value.backgroundHex == theme.background
                            Button {
                                settings.value.textHex = theme.text
                                settings.value.backgroundHex = theme.background
                            } label: {
                                Text("Aa")
                                    .font(.title3.bold())
                                    .foregroundStyle(Color(uiColor: UIColor(hex: theme.text)))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Color(uiColor: UIColor(hex: theme.background)), in: .rect(cornerRadius: 10))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 10)
                                            .strokeBorder(selected ? Color.accentColor : .gray.opacity(0.4),
                                                          lineWidth: selected ? 3 : 1)
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(theme.name)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    ColorPicker("Testo", selection: color(\.textHex), supportsOpacity: false)
                    ColorPicker("Sfondo", selection: color(\.backgroundHex), supportsOpacity: false)
                }

                Section("Lettura") {
                    Toggle("Frecce sulla riga di lettura", isOn: $settings.value.showsGuide)
                    SliderRow("Altezza della riga", value: $settings.value.guidePosition, in: 0.15...0.7, step: 0.05) {
                        "\(Int(($0 * 100).rounded()))%"
                    }
                    Picker("Conto alla rovescia", selection: $settings.value.countdown) {
                        Text("No").tag(0)
                        ForEach([3, 5, 10], id: \.self) { Text("\($0) secondi").tag($0) }
                    }
                }

                Section {
                    Toggle("Specchio orizzontale", isOn: $settings.value.mirrorHorizontal)
                    Toggle("Specchio verticale", isOn: $settings.value.mirrorVertical)
                } header: {
                    Text("Specchio")
                } footer: {
                    Text("Per i supporti con vetro riflettente davanti alla telecamera.")
                }

                Section {
                    Button("Ripristina impostazioni", role: .destructive) { confirmingReset = true }
                        .confirmationDialog("Ripristinare tutte le impostazioni?", isPresented: $confirmingReset,
                                            titleVisibility: .visible) {
                            Button("Ripristina", role: .destructive) { settings.value = PrompterSettings() }
                        }
                }
            }
            .navigationTitle("Aspetto")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func color(_ path: WritableKeyPath<PrompterSettings, String>) -> Binding<Color> {
        Binding(
            get: { Color(uiColor: UIColor(hex: settings.value[keyPath: path])) },
            set: { settings.value[keyPath: path] = UIColor($0).hex })
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
         format: @escaping (Double) -> String) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.format = format
    }

    var body: some View {
        VStack(spacing: 4) {
            LabeledContent(title) { Text(format(value)).monospacedDigit() }
            Slider(value: $value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(format(value))
        }
    }
}

private struct FontList: View {
    @Environment(SettingsStore.self) private var settings
    @State private var search = ""

    var body: some View {
        List {
            section("Consigliati", FontCatalog.featured)
            section("Tutti gli altri", FontCatalog.others)
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca un font")
        .navigationTitle("Font")
    }

    @ViewBuilder
    private func section(_ title: String, _ ids: [String]) -> some View {
        let matches = ids.filter { search.isEmpty || FontCatalog.name($0).localizedStandardContains(search) }
        if !matches.isEmpty {
            Section(title) {
                ForEach(matches, id: \.self) { id in
                    Button { settings.value.fontID = id } label: {
                        HStack {
                            Text(FontCatalog.name(id))
                                .font(Font(FontCatalog.font(id, size: 20, bold: false)))
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if settings.value.fontID == id {
                                Image(systemName: "checkmark").fontWeight(.semibold)
                            }
                        }
                    }
                    .accessibilityAddTraits(settings.value.fontID == id ? .isSelected : [])
                }
            }
        }
    }
}
