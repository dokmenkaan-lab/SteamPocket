import SwiftUI

struct ContainerEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var container: WineContainer
    let onSave: (WineContainer) -> Void

    @State private var newEnvKey = ""
    @State private var newEnvValue = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Genel") {
                    TextField("Konteyner Adı", text: $container.name)
                    Picker("Çalıştırma Motoru", selection: $container.backend) {
                        ForEach(EmulationBackend.allCases) { backend in
                            Text(backend.rawValue).tag(backend)
                        }
                    }
                    Text(container.backend.summary)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("Grafik & Performans") {
                    Picker("Grafik Katmanı", selection: $container.graphicsDriver) {
                        ForEach(GraphicsDriver.allCases) { driver in
                            Text(driver.rawValue).tag(driver)
                        }
                    }
                    Picker("Çözünürlük", selection: $container.resolution) {
                        ForEach(ResolutionPreset.allCases) { res in
                            Text(res.label).tag(res)
                        }
                    }
                    Stepper("RAM Sınırı (Jetsam): \(container.memoryCapMB) MB", value: $container.memoryCapMB, in: 1024...6144, step: 256)
                    Stepper("Box64 Dynarec BigBlock: \(container.box64DynarecBigBlock)", value: $container.box64DynarecBigBlock, in: 0...3)
                    Toggle("Wine ESync", isOn: $container.enableESync)
                    Toggle("DXVK / Metal FPS Göstergesi (HUD)", isOn: $container.enableDXVKHud)
                }

                Section("UTM / Linux noVNC & Gamepad Köprüsü") {
                    TextField("Display URL (noVNC)", text: $container.bridgeDisplayURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Gamepad WebSocket URL", text: $container.bridgeGamepadWSURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("Ortam Değişkenleri (env.sh)") {
                    ForEach(container.customEnvironment.keys.sorted(), id: \.self) { key in
                        HStack {
                            Text(key).font(.caption.monospaced().bold())
                            Spacer()
                            Text(container.customEnvironment[key] ?? "")
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                        }
                    }
                    .onDelete { offsets in
                        let sortedKeys = container.customEnvironment.keys.sorted()
                        for idx in offsets {
                            container.customEnvironment.removeValue(forKey: sortedKeys[idx])
                        }
                    }

                    HStack {
                        TextField("KEY", text: $newEnvKey)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        TextField("VALUE", text: $newEnvValue)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Ekle") {
                            let k = newEnvKey.trimmingCharacters(in: .whitespaces)
                            guard !k.isEmpty else { return }
                            container.customEnvironment[k] = newEnvValue
                            newEnvKey = ""
                            newEnvValue = ""
                        }
                        .disabled(newEnvKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SPTheme.background)
            .navigationTitle("Konteyner Ayarları")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("İptal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        onSave(container)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}
