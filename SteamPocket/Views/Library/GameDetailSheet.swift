import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct GameDetailSheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var jitManager: JITManager
    @EnvironmentObject var containerManager: ContainerManager
    @Environment(\.dismiss) private var dismiss

    @State var game: SteamGame
    @State private var storeDetails: SteamStoreDetails?
    @State private var peInfo: PEBinaryInfo?
    @State private var showExePicker = false
    @State private var exportedScriptURL: URL?
    @State private var showShareSheet = false
    @State private var statusBanner: String?

    private var selectedContainer: WineContainer {
        appState.container(for: game)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Header Artwork
                        AsyncImage(url: storeDetails?.headerImage.flatMap(URL.init) ?? game.resolvedHeaderURL) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            default:
                                ZStack {
                                    SPTheme.surfaceElevated
                                    Image(systemName: "gamecontroller.fill")
                                        .font(.largeTitle)
                                        .foregroundColor(SPTheme.accent)
                                }
                            }
                        }
                        .frame(height: 185)
                        .clipped()
                        .cornerRadius(16)

                        // Title & Badges
                        VStack(alignment: .leading, spacing: 8) {
                            Text(game.name)
                                .font(.title2.weight(.bold))
                                .foregroundColor(SPTheme.textPrimary)

                            HStack(spacing: 8) {
                                StatusBadge(
                                    text: game.compatibility.rawValue,
                                    color: game.compatibility.badgeColor,
                                    icon: game.compatibility.systemImage
                                )
                                if game.appID > 0 {
                                    StatusBadge(
                                        text: "AppID \(game.appID)",
                                        color: SPTheme.accent
                                    )
                                }
                            }

                            if let desc = storeDetails?.shortDescription, !desc.isEmpty {
                                Text(desc)
                                    .font(.caption)
                                    .foregroundColor(SPTheme.textSecondary)
                                    .padding(.top, 2)
                            }
                        }

                        // Primary Launch Action
                        VStack(spacing: 10) {
                            Button {
                                appState.updateGame(game)
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    appState.launchGame(game)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "play.fill")
                                    Text("Oyunu Başlat (Konteyner / Oturum)")
                                        .fontWeight(.bold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(SPTheme.success)
                                .foregroundColor(.black)
                                .cornerRadius(13)
                            }

                            if !jitManager.isJITReadyForWorkload {
                                HStack(spacing: 8) {
                                    Image(systemName: jitManager.pairingValidation.isUsable ? "bolt.circle.fill" : "bolt.slash.fill")
                                        .foregroundColor(jitManager.pairingValidation.isUsable ? SPTheme.accent : SPTheme.warning)
                                    Text(
                                        jitManager.pairingValidation.isUsable && jitManager.selectedMethod == .builtInStikJIT
                                            ? "Pairing dosyası hazır: Oyun açıldığında Dahili StikJIT otomatik olarak etkinleştirilecek."
                                            : "JIT şu an kapalı. JIT & Motor sekmesinden pairingFile.plist ekleyin veya StikDebug / AltJIT açın."
                                    )
                                    .font(.caption)
                                    .foregroundColor(SPTheme.textSecondary)
                                }
                            }
                        }
                        .padding(14)
                        .spCard(elevated: true)

                        // Container & Launch Configuration
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Çalıştırma Konteyneri")
                                .font(.headline)
                                .foregroundColor(SPTheme.textPrimary)

                            Picker("Konteyner", selection: Binding(
                                get: { game.assignedContainerID ?? containerManager.containers.first?.id ?? UUID() },
                                set: { newID in
                                    game.assignedContainerID = newID
                                    appState.updateGame(game)
                                }
                            )) {
                                ForEach(containerManager.containers) { container in
                                    Text("\(container.name) (\(container.resolution.rawValue))")
                                        .tag(container.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(SPTheme.accent)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Başlatma Argümanları (Launch Options)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(SPTheme.textSecondary)
                                TextField("örn: -windowed -dx11 -novid", text: $game.launchArguments)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(10)
                                    .background(SPTheme.surfaceElevated)
                                    .cornerRadius(9)
                                    .onChange(of: game.launchArguments) { _ in
                                        appState.updateGame(game)
                                    }
                            }

                            // Local Windows .exe Binding
                            Divider().background(SPTheme.border)

                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Yerel Windows .exe Dosyası")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(SPTheme.textPrimary)
                                    Text(game.localExecutablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Atanmadı (Dosyalar'dan seçilebilir)")
                                        .font(.caption)
                                        .foregroundColor(game.hasLocalBinary ? SPTheme.success : SPTheme.textSecondary)
                                }
                                Spacer()
                                Button("Seç / İçe Aktar") {
                                    showExePicker = true
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(SPTheme.surfaceElevated)
                                .foregroundColor(SPTheme.accent)
                                .cornerRadius(9)
                            }

                            if let peInfo {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("PE32/PE64 İkili Analizi")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(SPTheme.accent)
                                    Text("Mimari: \(peInfo.architecture) • \(peInfo.subsystem)")
                                        .font(.caption)
                                        .foregroundColor(SPTheme.textPrimary)
                                    if !peInfo.detectedFrameworks.isEmpty {
                                        Text("Tespit Edilen DLL'ler: \(peInfo.detectedFrameworks.joined(separator: ", "))")
                                            .font(.caption)
                                            .foregroundColor(SPTheme.warning)
                                    }
                                    Text(peInfo.recommendation)
                                        .font(.caption2)
                                        .foregroundColor(SPTheme.textSecondary)
                                }
                                .padding(10)
                                .background(SPTheme.background.opacity(0.6))
                                .cornerRadius(10)
                            }

                            Button {
                                containerManager.materializeContainerFiles(selectedContainer, forGame: game)
                                exportedScriptURL = containerManager.exportUTMBootstrapScript(for: selectedContainer, game: game)
                                showShareSheet = true
                            } label: {
                                Label("UTM / Wine Başlatma Betiğini Dışa Aktar (.sh)", systemImage: "square.and.arrow.up")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(SPTheme.surfaceElevated)
                                    .foregroundColor(SPTheme.accent)
                                    .cornerRadius(10)
                            }
                        }
                        .padding(14)
                        .spCard()

                        if let statusBanner {
                            Text(statusBanner)
                                .font(.caption)
                                .foregroundColor(SPTheme.accent)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Oyun Detayı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
            .task {
                if let path = game.localExecutablePath, FileManager.default.fileExists(atPath: path) {
                    peInfo = PEBinaryInspector.inspect(url: URL(fileURLWithPath: path))
                }
                if game.appID > 0 {
                    if let details = await appState.libraryService.fetchStoreDetails(appID: game.appID) {
                        storeDetails = details
                        let inferred = details.inferredCompatibility()
                        if game.compatibility != inferred {
                            game.compatibility = inferred
                            appState.updateGame(game)
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $showExePicker,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        do {
                            let imported = try containerManager.importGameExecutable(from: url)
                            game.localExecutablePath = imported.path
                            peInfo = PEBinaryInspector.inspect(url: imported)
                            appState.updateGame(game)
                            statusBanner = "Yerel ikili bağlandı: \(imported.lastPathComponent)"
                        } catch {
                            statusBanner = "Hata: \(error.localizedDescription)"
                        }
                    }
                case .failure(let err):
                    statusBanner = err.localizedDescription
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let exportedScriptURL {
                    ActivityShareView(items: [exportedScriptURL])
                }
            }
        }
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
