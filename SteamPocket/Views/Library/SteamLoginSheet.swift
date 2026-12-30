import SwiftUI
import WebKit

struct SteamLoginSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    enum LoginMode: Int, CaseIterable {
        case openID = 0
        case quickProfile = 1
    }

    @State private var mode: LoginMode = .openID
    @State private var profileInput: String = ""
    @State private var apiKeyInput: String = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                VStack(spacing: 14) {
                    Picker("Bağlantı Yöntemi", selection: $mode) {
                        Text("Steam Giriş (OpenID)").tag(LoginMode.openID)
                        Text("Profil / SteamID64").tag(LoginMode.quickProfile)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if let errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(SPTheme.danger)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(SPTheme.textPrimary)
                            Spacer()
                        }
                        .padding(12)
                        .background(SPTheme.danger.opacity(0.15))
                        .cornerRadius(12)
                        .padding(.horizontal)
                    }

                    if mode == .openID {
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield.fill")
                                    .foregroundColor(SPTheme.success)
                                Text("Resmi Steam OpenID sayfası üzerinden Steam Guard veya QR ile doğrudan bağlanın. Şifreniz SteamPocket tarafından görülmez.")
                                    .font(.caption)
                                    .foregroundColor(SPTheme.textSecondary)
                            }
                            .padding(.horizontal)

                            ZStack {
                                SteamOpenIDWebView(
                                    url: appState.authService.buildOpenIDLoginURL(),
                                    onCallback: { callbackURL in
                                        handleOpenIDCallback(callbackURL)
                                    }
                                )
                                .cornerRadius(14)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(SPTheme.border, lineWidth: 1)
                                )
                                .padding(.horizontal)

                                if isLoading {
                                    Color.black.opacity(0.55)
                                        .cornerRadius(14)
                                        .padding(.horizontal)
                                    VStack(spacing: 10) {
                                        ProgressView()
                                            .tint(SPTheme.accent)
                                        Text("Steam kimliği doğrulanıyor...")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(SPTheme.textPrimary)
                                    }
                                }
                            }
                        }
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Steam Profil URL, Kullanıcı Adı veya SteamID64")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(SPTheme.textPrimary)

                                    TextField("örn: 76561198000000000 veya steamcommunity.com/id/...", text: $profileInput)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(12)
                                        .background(SPTheme.surfaceElevated)
                                        .cornerRadius(10)
                                        .foregroundColor(SPTheme.textPrimary)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Steam Web API Anahtarı (İsteğe Bağlı)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(SPTheme.textPrimary)

                                    SecureField("steamcommunity.com/dev/apikey", text: $apiKeyInput)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(12)
                                        .background(SPTheme.surfaceElevated)
                                        .cornerRadius(10)
                                        .foregroundColor(SPTheme.textPrimary)

                                    Text("API anahtarı olmadan da herkese açık Steam oyun kütüphaneniz otomatik çekilir. API anahtarı eklerseniz iOS Keychain'de güvenle saklanır.")
                                        .font(.caption)
                                        .foregroundColor(SPTheme.textSecondary)
                                }

                                Button {
                                    handleQuickConnect()
                                } label: {
                                    HStack {
                                        if isLoading {
                                            ProgressView().tint(.black)
                                        } else {
                                            Image(systemName: "link.circle.fill")
                                        }
                                        Text(isLoading ? "Bağlanıyor..." : "Steam Hesabına Bağlan")
                                            .fontWeight(.semibold)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(SPTheme.accent)
                                    .foregroundColor(.black)
                                    .cornerRadius(12)
                                }
                                .disabled(isLoading || profileInput.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            .padding()
                            .spCard()
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.vertical, 10)
            }
            .navigationTitle("Steam'e Bağlan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
            .onAppear {
                apiKeyInput = appState.steamAPIKey
            }
        }
    }

    private func handleOpenIDCallback(_ url: URL) {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        Task {
            do {
                try await appState.completeOpenIDLogin(callbackURL: url)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func handleQuickConnect() {
        isLoading = true
        errorMessage = nil
        Task {
            do {
                try await appState.connectWithProfileInput(profileInput, optionalAPIKey: apiKeyInput)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}

private struct SteamOpenIDWebView: UIViewRepresentable {
    let url: URL
    let onCallback: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCallback: onCallback)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(SPTheme.surface)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCallback: (URL) -> Void
        private var didCapture = false

        init(onCallback: @escaping (URL) -> Void) {
            self.onCallback = onCallback
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let targetURL = navigationAction.request.url,
               targetURL.host == SteamAuthService.callbackHost {
                decisionHandler(.cancel)
                if !didCapture {
                    didCapture = true
                    onCallback(targetURL)
                }
                return
            }
            decisionHandler(.allow)
        }
    }
}
