import SwiftUI
import UniformTypeIdentifiers

struct ContainersView: View {
    @EnvironmentObject var containerManager: ContainerManager

    @State private var editingContainer: WineContainer?
    @State private var showRuntimeImporter = false
    @State private var showPEInspectorPicker = false
    @State private var inspectedPE: PEBinaryInfo?
    @State private var exportURL: URL?
    @State private var showShareSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        runtimePackCard
                        containersListCard
                        peInspectorCard
                    }
                    .padding()
                }
                .refreshable {
                    containerManager.refreshRuntimeStatus()
                }
            }
            .navigationTitle("Konteynerler")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        var fresh = WineContainer.defaultWineContainer()
                        fresh.name = "Yeni Konteyner #\(containerManager.containers.count + 1)"
                        editingContainer = fresh
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundColor(SPTheme.accent)
                    }
                }
            }
            .sheet(item: $editingContainer) { item in
                ContainerEditorSheet(container: item) { saved in
                    containerManager.addOrUpdate(saved)
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let exportURL {
                    ActivityShareView(items: [exportURL])
                }
            }
            .fileImporter(
                isPresented: $showRuntimeImporter,
                allowedContentTypes: [.data, .archive, .folder, .item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    try? containerManager.importRuntimeItem(from: first)
                }
            }
            .fileImporter(
                isPresented: $showPEInspectorPicker,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    let accessed = first.startAccessingSecurityScopedResource()
                    defer { if accessed { first.stopAccessingSecurityScopedResource() } }
                    inspectedPE = PEBinaryInspector.inspect(url: first)
                }
            }
        }
    }

    private var runtimePackCard: some View {
        let rt = containerManager.runtimeStatus
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Yerel Emülasyon Paketleri (Documents/Runtimes)")
                        .font(.headline)
                        .foregroundColor(SPTheme.textPrimary)
                    Text("Toplam boyut: \(rt.formattedSize)")
                        .font(.caption)
                        .foregroundColor(SPTheme.textSecondary)
                }
                Spacer()
                StatusBadge(
                    text: rt.isLocalRuntimeComplete ? "Hazır" : "Eksik Paket",
                    color: rt.isLocalRuntimeComplete ? SPTheme.success : SPTheme.warning
                )
            }

            HStack(spacing: 8) {
                runtimePill("Wine", ok: rt.hasWineRuntime)
                runtimePill("Box64", ok: rt.hasBox64Runtime)
                runtimePill("MoltenVK", ok: rt.hasMoltenVK)
                runtimePill("RootFS", ok: rt.hasRootFS)
            }

            Text("iOS App Store dışı yerel Wine/Box64 çalışma dosyalarınızı veya UTM sanal makine imajınızı iOS Dosyalar → SteamPocket → Runtimes klasörüne kopyalayabilir veya aşağıdan içe aktarabilirsiniz.")
                .font(.caption2)
                .foregroundColor(SPTheme.textSecondary)

            Button {
                showRuntimeImporter = true
            } label: {
                Label("Runtime / RootFS Paketi İçe Aktar", systemImage: "square.and.arrow.down")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(SPTheme.surfaceElevated)
                    .foregroundColor(SPTheme.accent)
                    .cornerRadius(10)
            }
        }
        .padding(16)
        .spCard(elevated: true)
    }

    private var containersListCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Wine / UTM Profilleri")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)

            ForEach(containerManager.containers) { container in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(container.name)
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(SPTheme.textPrimary)
                            Text(container.backend.rawValue)
                                .font(.caption)
                                .foregroundColor(SPTheme.accent)
                        }
                        Spacer()
                        Button {
                            editingContainer = container
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .foregroundColor(SPTheme.accent)
                                .padding(8)
                                .background(SPTheme.surfaceElevated)
                                .clipShape(Circle())
                        }
                    }

                    HStack(spacing: 8) {
                        StatusBadge(text: container.resolution.rawValue, color: SPTheme.textSecondary)
                        StatusBadge(text: "\(container.memoryCapMB) MB", color: SPTheme.textSecondary)
                        StatusBadge(text: container.graphicsDriver == .dxvkMoltenVK ? "DXVK/Metal" : "WineD3D", color: SPTheme.success)
                    }

                    HStack(spacing: 10) {
                        Button {
                            exportURL = containerManager.exportUTMBootstrapScript(for: container, game: nil)
                            showShareSheet = true
                        } label: {
                            Label("UTM Kurulum Betiği (.sh)", systemImage: "terminal")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(SPTheme.background)
                                .foregroundColor(SPTheme.accent)
                                .cornerRadius(8)
                        }

                        if containerManager.containers.count > 1 {
                            Spacer()
                            Button(role: .destructive) {
                                containerManager.delete(container)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundColor(SPTheme.danger)
                            }
                        }
                    }
                }
                .padding(12)
                .background(SPTheme.background.opacity(0.55))
                .cornerRadius(12)
            }
        }
        .padding(16)
        .spCard()
    }

    private var peInspectorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass.circle.fill")
                    .foregroundColor(SPTheme.accent)
                Text("Windows .exe (PE32 / PE64) Analiz Aracı")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
            }

            Text("Herhangi bir Windows oyun .exe dosyasını seçerek mimarisini (x86/x64/ARM64), DirectX/Vulkan/Steamworks bağımlılıklarını ve Anti-Cheat durumunu doğrudan iPhone üzerinde analiz edin.")
                .font(.caption)
                .foregroundColor(SPTheme.textSecondary)

            Button {
                showPEInspectorPicker = true
            } label: {
                Label(".exe Dosyası Seç ve İncele", systemImage: "doc.text.magnifyingglass")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(SPTheme.accent)
                    .foregroundColor(.black)
                    .cornerRadius(10)
            }

            if let info = inspectedPE {
                VStack(alignment: .leading, spacing: 6) {
                    Text(info.fileName)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(info.isValidPE ? SPTheme.success : SPTheme.danger)
                    Text("Mimari: \(info.architecture) • \(info.subsystem)")
                        .font(.caption)
                        .foregroundColor(SPTheme.textPrimary)
                    if !info.sectionNames.isEmpty {
                        Text("Bölümler: \(info.sectionNames.joined(separator: ", "))")
                            .font(.caption2.monospaced())
                            .foregroundColor(SPTheme.textSecondary)
                    }
                    if !info.detectedFrameworks.isEmpty {
                        Text("Bağımlılıklar: \(info.detectedFrameworks.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundColor(SPTheme.warning)
                    }
                    Text(info.recommendation)
                        .font(.caption)
                        .foregroundColor(SPTheme.accent)
                }
                .padding(12)
                .background(SPTheme.background.opacity(0.6))
                .cornerRadius(10)
            }
        }
        .padding(16)
        .spCard()
    }

    private func runtimePill(_ name: String, ok: Bool) -> some View {
        StatusBadge(
            text: name,
            color: ok ? SPTheme.success : SPTheme.textSecondary,
            icon: ok ? "checkmark.circle.fill" : "circle.dashed"
        )
    }
}
