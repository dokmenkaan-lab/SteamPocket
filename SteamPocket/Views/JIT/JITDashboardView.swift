import SwiftUI

struct JITDashboardView: View {
    @EnvironmentObject var jitManager: JITManager
    @EnvironmentObject var containerManager: ContainerManager

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        jitHeroCard
                        jitMethodCard
                        diagnosticsCard
                        installedToolsCard
                    }
                    .padding()
                }
                .refreshable {
                    jitManager.refresh()
                }
            }
            .navigationTitle("JIT & Motor")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        jitManager.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(SPTheme.accent)
                    }
                }
            }
        }
    }

    private var jitHeroCard: some View {
        let snap = jitManager.snapshot
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill((snap.isJITEnabled ? SPTheme.success : SPTheme.warning).opacity(0.18))
                        .frame(width: 54, height: 54)
                    Image(systemName: snap.isJITEnabled ? "bolt.fill" : "bolt.slash.fill")
                        .font(.title2)
                        .foregroundColor(snap.isJITEnabled ? SPTheme.success : SPTheme.warning)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(snap.isJITEnabled ? "JIT Etkin (CS_DEBUGGED)" : "JIT Devre Dışı")
                        .font(.headline)
                        .foregroundColor(SPTheme.textPrimary)
                    Text("PID: \(snap.pid) • Flags: \(snap.csFlagsHex)")
                        .font(.caption.monospaced())
                        .foregroundColor(SPTheme.textSecondary)
                }

                Spacer()
            }

            if snap.isLiveContainer {
                HStack(spacing: 8) {
                    Image(systemName: "cube.transparent.fill")
                        .foregroundColor(SPTheme.accent)
                    Text("LiveContainer ortamı algılandı. StikDebug kullanırken LiveContainer ayarlarından 'Use LiveContainer's Bundle ID' seçeneğini açın.")
                        .font(.caption)
                        .foregroundColor(SPTheme.textPrimary)
                }
                .padding(10)
                .background(SPTheme.accent.opacity(0.12))
                .cornerRadius(10)
            }

            if let message = jitManager.lastActionMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(SPTheme.accent)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SPTheme.background.opacity(0.6))
                    .cornerRadius(10)
            }

            HStack(spacing: 10) {
                Button {
                    jitManager.triggerSelectedJITMethod()
                } label: {
                    HStack {
                        if jitManager.isWaitingForDebugger {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "bolt.circle.fill")
                        }
                        Text(snap.isJITEnabled ? "JIT Durumunu Yenile" : "JIT'i Etkinleştir")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(snap.isJITEnabled ? SPTheme.success : SPTheme.accent)
                    .foregroundColor(.black)
                    .cornerRadius(12)
                }

                if jitManager.isWaitingForDebugger {
                    Button {
                        jitManager.stopWaitingForDebugger()
                    } label: {
                        Text("Durdur")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .background(SPTheme.surfaceElevated)
                            .foregroundColor(SPTheme.danger)
                            .cornerRadius(12)
                    }
                }
            }
        }
        .padding(16)
        .spCard(elevated: true)
    }

    private var jitMethodCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("JIT Etkinleştirme Yöntemi")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)

            ForEach(JITMethod.allCases) { method in
                Button {
                    jitManager.selectedMethod = method
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: jitManager.selectedMethod == method ? "largecircle.fill.circle" : "circle")
                            .foregroundColor(jitManager.selectedMethod == method ? SPTheme.accent : SPTheme.textSecondary)
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(method.rawValue)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(SPTheme.textPrimary)
                            Text(method.subtitle)
                                .font(.caption)
                                .foregroundColor(SPTheme.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(jitManager.selectedMethod == method ? SPTheme.surfaceElevated : SPTheme.background.opacity(0.45))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }

            Divider().background(SPTheme.border)

            Toggle(isOn: $jitManager.enableTXMUniversalScript) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("iOS 26 TXM / SPTM Universal Betiği (universal.js)")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(SPTheme.textPrimary)
                    Text("StikDebug'a script-name=universal.js parametresini ekler ve TXM RX bölge protokolünü açar.")
                        .font(.caption2)
                        .foregroundColor(SPTheme.textSecondary)
                }
            }
            .tint(SPTheme.accent)

            if jitManager.enableTXMUniversalScript && jitManager.snapshot.supportsTXMHooks {
                Button {
                    jitManager.runTXMUniversalHandshake()
                } label: {
                    Label("TXM RX JIT Bölgesini Hazırla ve Ayrıl (64 MB)", systemImage: "memorychip")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(SPTheme.surfaceElevated)
                        .foregroundColor(jitManager.snapshot.isJITEnabled ? SPTheme.success : SPTheme.textSecondary)
                        .cornerRadius(10)
                }
                .disabled(!jitManager.snapshot.isJITEnabled)
            }
        }
        .padding(16)
        .spCard()
    }

    private var diagnosticsCard: some View {
        let snap = jitManager.snapshot
        return VStack(alignment: .leading, spacing: 10) {
            Text("Donanım & Çekirdek Telemetrisi")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)

            diagnosticRow(title: "get-task-allow Yetkisi", value: snap.hasGetTaskAllow ? "Mevcut" : "Yok", ok: snap.hasGetTaskAllow)
            diagnosticRow(title: "CS_DEBUGGED Bayrağı", value: snap.isJITEnabled ? "Aktif (\(snap.csFlagsHex))" : "Kapalı (\(snap.csFlagsHex))", ok: snap.isJITEnabled)
            diagnosticRow(title: "MAP_JIT Bellek Testi", value: snap.mapJITProbeSucceeded ? "RX/RWX Başarılı" : "Kısıtlı", ok: snap.mapJITProbeSucceeded)
            diagnosticRow(title: "Kullanılabilir Bellek (Jetsam)", value: snap.memorySummary, ok: snap.availableMemoryGB >= 1.5 || snap.physicalMemoryGB >= 4.0)
            diagnosticRow(title: "Metal GPU", value: snap.gpuName, ok: true)
            diagnosticRow(title: "İşlemci / Sistem", value: "\(snap.processorCount) çekirdek • \(snap.osVersion)", ok: true)
        }
        .padding(16)
        .spCard()
    }

    private var installedToolsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Algılanan Yardımcı Uygulamalar")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    StatusBadge(text: "StikDebug", color: jitManager.isStikDebugInstalled ? SPTheme.success : SPTheme.textSecondary, icon: jitManager.isStikDebugInstalled ? "checkmark" : "xmark")
                    StatusBadge(text: "SideStore", color: jitManager.isSideStoreInstalled ? SPTheme.success : SPTheme.textSecondary, icon: jitManager.isSideStoreInstalled ? "checkmark" : "xmark")
                    StatusBadge(text: "AltStore", color: jitManager.isAltStoreInstalled ? SPTheme.success : SPTheme.textSecondary, icon: jitManager.isAltStoreInstalled ? "checkmark" : "xmark")
                    StatusBadge(text: "UTM", color: jitManager.isUTMInstalled ? SPTheme.success : SPTheme.textSecondary, icon: jitManager.isUTMInstalled ? "checkmark" : "xmark")
                }
            }

            Text("Not: Uygulamanın sideload edildiği imzalama aracı (SideStore / AltStore / Sideloadly) get-task-allow yetkisini ekler. App Store / kurumsal sertifikalarda JIT açılmaz.")
                .font(.caption2)
                .foregroundColor(SPTheme.textSecondary)
        }
        .padding(16)
        .spCard()
    }

    private func diagnosticRow(title: String, value: String, ok: Bool) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundColor(SPTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundColor(ok ? SPTheme.success : SPTheme.warning)
        }
        .padding(.vertical, 3)
    }
}
