import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var jitManager: JITManager
    @EnvironmentObject var containerManager: ContainerManager

    @State private var searchText = ""
    @State private var filter: LibraryFilter = .all
    @State private var sortMode: LibrarySort = .playtime
    @State private var showSteamLogin = false
    @State private var selectedGame: SteamGame?
    @State private var showExeImporter = false
    @State private var showPairingImporter = false
    @State private var showAddAppIDAlert = false
    @State private var appIDInput = ""
    @State private var importError: String?

    enum LibraryFilter: String, CaseIterable {
        case all = "Tümü"
        case lightweight = "Yüksek Uyum"
        case localInstalled = "Yerel .exe"
    }

    enum LibrarySort: String, CaseIterable {
        case playtime = "Oynama Süresi"
        case alphabetical = "A → Z"
        case compatibility = "Uyumluluk"
    }

    private var filteredGames: [SteamGame] {
        let base = appState.games.filter { game in
            let matchesQuery = searchText.isEmpty || game.name.localizedCaseInsensitiveContains(searchText)
            let matchesFilter: Bool
            switch filter {
            case .all:
                matchesFilter = true
            case .lightweight:
                matchesFilter = game.compatibility == .lightweight
            case .localInstalled:
                matchesFilter = game.hasLocalBinary || game.isCustomLocalGame
            }
            return matchesQuery && matchesFilter
        }

        switch sortMode {
        case .playtime:
            return base.sorted { $0.playtimeForeverMinutes > $1.playtimeForeverMinutes }
        case .alphabetical:
            return base.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .compatibility:
            let rank: (CompatibilityTier) -> Int = {
                switch $0 {
                case .lightweight: return 0
                case .jitRequired: return 1
                case .unknown: return 2
                case .restricted: return 3
                }
            }
            return base.sorted { rank($0.compatibility) < rank($1.compatibility) }
        }
    }

    private var isSetupComplete: Bool {
        jitManager.pairingValidation.isUsable && jitManager.isJITReadyForWorkload && appState.account != nil
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        statusHeaderCard

                        if !isSetupComplete {
                            guidedReadinessCard
                        }

                        if let err = appState.libraryError {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundColor(SPTheme.warning)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Steam Kütüphanesi Uyarısı")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(SPTheme.warning)
                                    Text(err)
                                        .font(.caption)
                                        .foregroundColor(SPTheme.textPrimary)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .spCard()
                            .padding(.horizontal)
                        }

                        if let importError {
                            Text(importError)
                                .font(.caption)
                                .foregroundColor(SPTheme.danger)
                                .padding(.horizontal)
                        }

                        // Filter & action bar
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(LibraryFilter.allCases, id: \.self) { item in
                                    Button {
                                        filter = item
                                    } label: {
                                        Text(item.rawValue)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(filter == item ? SPTheme.accent : SPTheme.surface)
                                            .foregroundColor(filter == item ? .black : SPTheme.textPrimary)
                                            .clipShape(Capsule())
                                    }
                                }

                                Button {
                                    showAddAppIDAlert = true
                                } label: {
                                    Label("AppID Ekle", systemImage: "number.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(SPTheme.surfaceElevated)
                                        .foregroundColor(SPTheme.accent)
                                        .clipShape(Capsule())
                                }

                                Button {
                                    showExeImporter = true
                                } label: {
                                    Label("Yerel .exe", systemImage: "plus.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(SPTheme.surfaceElevated)
                                        .foregroundColor(SPTheme.accent)
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(.horizontal)
                        }

                        if appState.isSyncingLibrary {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .tint(SPTheme.accent)
                                Text("Steam kütüphaneniz senkronize ediliyor...")
                                    .font(.subheadline)
                                    .foregroundColor(SPTheme.textSecondary)
                            }
                            .padding(.vertical, 40)
                        } else if filteredGames.isEmpty {
                            emptyLibraryState
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 14) {
                                ForEach(filteredGames) { game in
                                    GameCardView(game: game)
                                        .onTapGesture {
                                            selectedGame = game
                                        }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .refreshable {
                    jitManager.refresh()
                    await appState.syncLibrary()
                }
            }
            .navigationTitle("SteamPocket")
            .searchable(text: $searchText, prompt: "Oyun ara...")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Picker("Sıralama", selection: $sortMode) {
                            ForEach(LibrarySort.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                            .foregroundColor(SPTheme.accent)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSteamLogin = true
                    } label: {
                        Image(systemName: appState.account == nil ? "person.crop.circle.badge.plus" : "person.crop.circle.fill")
                            .foregroundColor(SPTheme.accent)
                    }
                }
            }
            .sheet(isPresented: $showSteamLogin) {
                SteamLoginSheet()
            }
            .sheet(item: $selectedGame) { game in
                GameDetailSheet(game: game)
            }
            .alert("Steam AppID ile Oyun Ekle", isPresented: $showAddAppIDAlert) {
                TextField("örn: 413150 (Stardew Valley)", text: $appIDInput)
                    .keyboardType(.numberPad)
                Button("Ekle") {
                    if let parsed = Int(appIDInput.trimmingCharacters(in: .whitespacesAndNewlines)), parsed > 0 {
                        Task { _ = await appState.addSteamGameByAppID(parsed) }
                    }
                    appIDInput = ""
                }
                Button("İptal", role: .cancel) { appIDInput = "" }
            } message: {
                Text("Steam mağaza sayfasındaki sayısal AppID değerini girin; oyun kapağı ve uyumluluk bilgisi otomatik çekilir.")
            }
            .fileImporter(
                isPresented: $showExeImporter,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        do {
                            let dest = try containerManager.importGameExecutable(from: first)
                            appState.addCustomLocalGame(from: dest)
                            importError = nil
                        } catch {
                            importError = "Dosya aktarılamadı: \(error.localizedDescription)"
                        }
                    }
                case .failure(let err):
                    importError = err.localizedDescription
                }
            }
            .fileImporter(
                isPresented: $showPairingImporter,
                allowedContentTypes: [.propertyList, .xml, .data, .item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    do {
                        try containerManager.importPairingFile(from: first)
                        jitManager.invalidateReadinessAfterPairingChange()
                        importError = nil
                    } catch {
                        importError = "Pairing dosyası aktarılamadı: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private var statusHeaderCard: some View {
        HStack(spacing: 12) {
            if let account = appState.account {
                AsyncImage(url: account.avatarURL.flatMap(URL.init)) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Image(systemName: "person.crop.square.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundColor(SPTheme.accent)
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(account.personaName)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(SPTheme.textPrimary)
                        .lineLimit(1)
                    Text("\(appState.games.count) oyun • \(account.authMethod.rawValue)")
                        .font(.caption)
                        .foregroundColor(SPTheme.textSecondary)
                }
            } else {
                Image(systemName: "gamecontroller.fill")
                    .font(.title2)
                    .foregroundColor(SPTheme.accent)
                    .frame(width: 44, height: 44)
                    .background(SPTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Steam Hesabı Bağlı Değil")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(SPTheme.textPrimary)
                    Text("OpenID veya SteamID64 ile bağlanın")
                        .font(.caption)
                        .foregroundColor(SPTheme.textSecondary)
                }
            }

            Spacer()

            Button {
                appState.selectedTab = 1
            } label: {
                StatusBadge(
                    text: jitManager.isJITReadyForWorkload ? "JIT Hazır" : (jitManager.snapshot.isJITEnabled ? "JIT Açık" : "JIT Kapalı"),
                    color: jitManager.isJITReadyForWorkload ? SPTheme.success : (jitManager.snapshot.isJITEnabled ? SPTheme.accent : SPTheme.warning),
                    icon: jitManager.snapshot.isJITEnabled || jitManager.snapshot.pool.isReady ? "bolt.fill" : "bolt.slash"
                )
            }
        }
        .padding(12)
        .spCard()
        .padding(.horizontal)
    }

    private var guidedReadinessCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: "checklist")
                    .foregroundColor(SPTheme.accent)
                Text("Hızlı Kurulum Durumu (v2.0)")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
                Spacer()
                Text("StikJIT Dahili")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(SPTheme.success)
            }

            readinessStepRow(
                done: jitManager.pairingValidation.isUsable,
                title: "1. Pairing File (pairingFile.plist)",
                subtitle: jitManager.pairingValidation.statusSummary,
                buttonTitle: jitManager.pairingValidation.isUsable ? "Değiştir" : "İçe Aktar"
            ) {
                showPairingImporter = true
            }

            readinessStepRow(
                done: jitManager.isJITReadyForWorkload,
                title: "2. Dahili StikJIT (LocalDevVPN açık)",
                subtitle: jitManager.isJITReadyForWorkload
                    ? "ARM64 JIT havuzu (\(jitManager.snapshot.pool.sizeMB) MB) aktif!"
                    : "Tek dokunuşla DDI bağlar ve JIT'i etkinleştirir.",
                buttonTitle: jitManager.isBuiltInBusy ? "Açılıyor..." : (jitManager.isJITReadyForWorkload ? "Hazır" : "JIT Aç")
            ) {
                jitManager.triggerSelectedJITMethod()
            }

            readinessStepRow(
                done: appState.account != nil,
                title: "3. Steam Hesabı Bağlantısı",
                subtitle: appState.account.map { "\($0.personaName) bağlı." } ?? "Resmi Steam OpenID veya SteamID64 ile giriş yapın.",
                buttonTitle: appState.account == nil ? "Bağlan" : "Yenile"
            ) {
                if appState.account == nil {
                    showSteamLogin = true
                } else {
                    Task { await appState.syncLibrary() }
                }
            }
        }
        .padding(14)
        .spCard(elevated: true)
        .padding(.horizontal)
    }

    private func readinessStepRow(
        done: Bool,
        title: String,
        subtitle: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3)
                .foregroundColor(done ? SPTheme.success : SPTheme.warning)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundColor(SPTheme.textPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(SPTheme.textSecondary)
                    .lineLimit(2)
            }

            Spacer()

            Button(buttonTitle, action: action)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(done ? SPTheme.surface : SPTheme.accent)
                .foregroundColor(done ? SPTheme.textSecondary : .black)
                .cornerRadius(8)
        }
    }

    private var emptyLibraryState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 38))
                .foregroundColor(SPTheme.textSecondary)
            Text("Gösterilecek oyun yok")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)
            Text("Steam hesabınızı bağlayın, üstten AppID girin veya Dosyalar üzerinden yerel bir Windows .exe dosyası ekleyin.")
                .font(.caption)
                .foregroundColor(SPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .padding(.vertical, 36)
    }
}

private struct GameCardView: View {
    let game: SteamGame

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                AsyncImage(url: game.resolvedCapsuleURL ?? game.resolvedHeaderURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        ZStack {
                            SPTheme.surfaceElevated
                            VStack(spacing: 6) {
                                Image(systemName: game.isCustomLocalGame ? "doc.badge.gearshape" : "gamecontroller.fill")
                                    .font(.title2)
                                    .foregroundColor(SPTheme.accent)
                                Text(game.name)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(SPTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .padding(.horizontal, 8)
                            }
                        }
                    }
                }
                .frame(height: 190)
                .clipped()

                StatusBadge(
                    text: game.hasLocalBinary ? "Yerel Hazır" : game.compatibility.shortLabel,
                    color: game.hasLocalBinary ? SPTheme.accent : game.compatibility.badgeColor,
                    icon: game.hasLocalBinary ? "internaldrive.fill" : game.compatibility.systemImage
                )
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(game.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(SPTheme.textPrimary)
                    .lineLimit(1)

                HStack {
                    Text(game.formattedPlaytime)
                        .font(.caption2)
                        .foregroundColor(SPTheme.textSecondary)
                    Spacer()
                    if game.appID > 0 {
                        Text("#\(game.appID)")
                            .font(.caption2.monospaced())
                            .foregroundColor(SPTheme.textSecondary.opacity(0.75))
                    }
                }
            }
            .padding(10)
        }
        .spCard(cornerRadius: 14)
    }
}
