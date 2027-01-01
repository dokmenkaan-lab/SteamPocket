import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var jitManager: JITManager
    @EnvironmentObject var containerManager: ContainerManager
    @EnvironmentObject var gamepadManager: GamepadManager

    @State private var showSteamLogin = false
    @State private var apiKeyDraft = ""
    @State private var showPairingImporter = false
    @State private var noticeMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        steamAccountCard
                        stikJITPairingCard
                        hardwareGamepadCard
                        sideloadGuideCard
                    }
                    .padding()
                }
            }
            .navigationTitle("Ayarlar")
            .sheet(isPresented: $showSteamLogin) {
                SteamLoginSheet()
            }
            .fileImporter(
                isPresented: $showPairingImporter,
                allowedContentTypes: [.propertyList, .xml, .data, .item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        do {
                            try containerManager.importPairingFile(from: first)
                            jitManager.invalidateReadinessAfterPairingChange()
                            noticeMessage = jitManager.pairingValidation.statusSummary
                        } catch {
                            noticeMessage = "Pairing dosyası aktarılamadı: \(error.localizedDescription)"
                        }
                    }
                case .failure(let err):
                    noticeMessage = err.localizedDescription
                }
            }
            .onAppear {
                apiKeyDraft = appState.steamAPIKey
            }
        }
    }

    private var steamAccountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Steam Hesabı & API")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)

            if let account = appState.account {
                HStack(spacing: 12) {
                    AsyncImage(url: account.avatarURL.flatMap(URL.init)) { phase in
                        switch phase {
                        case .success(let img): img.resizable().scaledToFill()
                        default: Image(systemName: "person.fill").foregroundColor(SPTheme.accent)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.personaName)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(SPTheme.textPrimary)
                        Text("SteamID64: \(account.steamID64)")
                            .font(.caption2.monospaced())
                            .foregroundColor(SPTheme.textSecondary)
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    Button("Kütüphaneyi Yenile") {
                        Task { await appState.syncLibrary() }
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(SPTheme.accent)
                    .foregroundColor(.black)
                    .cornerRadius(9)

                    Button("Çıkış Yap", role: .destructive) {
                        appState.signOut()
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(SPTheme.danger.opacity(0.18))
                    .foregroundColor(SPTheme.danger)
                    .cornerRadius(9)
                }
            } else {
                Button {
                    showSteamLogin = true
                } label: {
                    Label("Steam Hesabına Bağlan", systemImage: "person.badge.key.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(SPTheme.accent)
                        .foregroundColor(.black)
                        .cornerRadius(10)
                }
            }

            Divider().background(SPTheme.border)

            VStack(alignment: .leading, spacing: 6) {
                Text("Steam Web API Anahtarı (İsteğe Bağlı — Keychain)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(SPTheme.textSecondary)
                HStack {
                    SecureField("API Key girin...", text: $apiKeyDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(9)
                        .background(SPTheme.surfaceElevated)
                        .cornerRadius(8)
                    Button("Kaydet") {
                        appState.saveAPIKey(apiKeyDraft)
                        noticeMessage = apiKeyDraft.isEmpty ? "Steam API anahtarı silindi." : "Steam API anahtarı Keychain'e kaydedildi."
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(SPTheme.surfaceElevated)
                    .foregroundColor(SPTheme.accent)
                    .cornerRadius(8)
                }
            }
        }
        .padding(16)
        .spCard(elevated: true)
    }

    private var stikJITPairingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("StikJIT Pairing Dosyası")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
                Spacer()
                StatusBadge(
                    text: containerManager.runtimeStatus.hasPairingFile ? "Yüklü" : "Yok",
                    color: containerManager.runtimeStatus.hasPairingFile ? SPTheme.success : SPTheme.textSecondary
                )
            }

            Text("idevice_pair veya Finder/AFC ile aldığınız pairingFile.plist dosyasını Documents/StikJIT/ klasörüne güvenle aktarabilirsiniz.")
                .font(.caption)
                .foregroundColor(SPTheme.textSecondary)

            Button {
                showPairingImporter = true
            } label: {
                Label("pairingFile.plist İçe Aktar", systemImage: "key.horizontal.fill")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(SPTheme.surfaceElevated)
                    .foregroundColor(SPTheme.accent)
                    .cornerRadius(10)
            }

            if let noticeMessage {
                Text(noticeMessage)
                    .font(.caption)
                    .foregroundColor(SPTheme.success)
            }
        }
        .padding(16)
        .spCard()
    }

    private var hardwareGamepadCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Fiziksel Oyun Kolları (MFi / Xbox / DualSense)")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
                Spacer()
                Button("Tara") {
                    gamepadManager.refreshConnectedControllers()
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(SPTheme.accent)
            }

            if gamepadManager.connectedControllers.isEmpty {
                Text("Bağlı fiziksel kontrolcü bulunamadı. Bluetooth üzerinden Xbox, PS5 DualSense veya Backbone bağladığınızda otomatik algılanır.")
                    .font(.caption)
                    .foregroundColor(SPTheme.textSecondary)
            } else {
                ForEach(gamepadManager.connectedControllers, id: \.self) { name in
                    HStack {
                        Image(systemName: "gamecontroller.fill")
                            .foregroundColor(SPTheme.success)
                        Text(name)
                            .font(.subheadline)
                            .foregroundColor(SPTheme.textPrimary)
                    }
                }
            }
        }
        .padding(16)
        .spCard()
    }

    private var sideloadGuideCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sideload & iOS Yerel Çalıştırma Gerçekleri")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)

            guideItem("1. Kurulum (.ipa)", "GitHub Releases'tan SteamPocket.ipa indirin ve SideStore, AltStore Classic, Sideloadly veya TrollStore ile imzalayıp kurun.")
            guideItem("2. JIT Etkinleştirme", "iOS 17.4–26+ cihazlarda StikDebug + LocalDevVPN kurarak tek dokunuşla CS_DEBUGGED JIT yetkisini açın.")
            guideItem("3. Steam Bağlantısı", "Steam OpenID ile resmi olarak giriş yapın. Oyun listenizin çekilmesi için Steam profil gizliliğinde 'Oyun Detayları: Herkese Açık' olmalı veya API Key girilmelidir.")
            guideItem("4. Yerel Emülasyon Sınırları", "iOS çekirdeği Windows .exe dosyalarını doğrudan çalıştırmaz; yalnızca JIT + Wine/Box64/UTM katmanı üzerinden hafif/indie oyunlar deneysel olarak çalıştırılabilir. Anti-Cheat içeren AAA oyunlar iOS yerel emülasyonda çalışmaz.")
        }
        .padding(16)
        .spCard()
    }

    private func guideItem(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundColor(SPTheme.accent)
            Text(detail)
                .font(.caption2)
                .foregroundColor(SPTheme.textSecondary)
        }
        .padding(.vertical, 2)
    }
}
