import SwiftUI
import UniformTypeIdentifiers

struct JITDashboardView: View {
    @EnvironmentObject var jitManager: JITManager
    @EnvironmentObject var containerManager: ContainerManager

    @State private var showPairingImporter = false
    @State private var showLogs = false

    private let poolSizeOptions = [32, 64, 128, 256]

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        jitHeroCard
                        pairingFileCard
                        jitMethodCard
                        if jitManager.selectedMethod == .builtInStikJIT {
                            builtInStikJITControlsCard
                        }
                        jitPoolAndSmokeTestCard
                        diagnosticsCard
                        installedToolsCard
                    }
                    .padding()
                }
                .refreshable {
                    jitManager.refresh()
                    await jitManager.queryTXMStatusFromHelper()
                }
            }
            .navigationTitle("JIT & Motor")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        jitManager.refresh()
                        Task { await jitManager.queryTXMStatusFromHelper() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(SPTheme.accent)
                    }
                }
            }
            .task {
                jitManager.refresh()
                await jitManager.queryTXMStatusFromHelper()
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
                        jitManager.lastActionMessage = containerManager.lastStatusMessage
                    } catch {
                        jitManager.lastActionMessage = "Pairing dosyası aktarılamadı: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private var jitHeroCard: some View {
        let snap = jitManager.snapshot
        let activeColor = jitManager.isJITReadyForWorkload ? SPTheme.success : (snap.isJITEnabled ? SPTheme.accent : SPTheme.warning)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(activeColor.opacity(0.18))
                        .frame(width: 54, height: 54)
                    Image(systemName: snap.isJITEnabled || snap.pool.isReady ? "bolt.fill" : "bolt.slash.fill")
                        .font(.title2)
                        .foregroundColor(activeColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(jitManager.isJITReadyForWorkload ? "JIT & Bellek Havuzu Hazır" : (snap.isJITEnabled ? "CS_DEBUGGED Aktif" : "JIT Devre Dışı"))
                        .font(.headline)
                        .foregroundColor(SPTheme.textPrimary)
                    Text("PID: \(snap.pid) • Flags: \(snap.csFlagsHex) • TXM: \(jitManager.txmStatus.rawValue)")
                        .font(.caption2.monospaced())
                        .foregroundColor(SPTheme.textSecondary)
                }
                Spacer()
            }

            if snap.isLiveContainer {
                HStack(spacing: 8) {
                    Image(systemName: "cube.transparent.fill")
                        .foregroundColor(SPTheme.accent)
                    Text("LiveContainer ortamı algılandı. Dahili StikJIT burada kullanılamaz; StikDebug yöntemini seçip LiveContainer ayarlarında 'Use LiveContainer's Bundle ID' açın.")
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
                    .background(SPTheme.background.opacity(0.65))
                    .cornerRadius(10)
            }

            HStack(spacing: 10) {
                Button {
                    jitManager.triggerSelectedJITMethod()
                } label: {
                    HStack {
                        if jitManager.isBuiltInBusy || jitManager.isWaitingForDebugger {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "bolt.circle.fill")
                        }
                        Text(jitManager.isJITReadyForWorkload ? "JIT Durumunu Doğrula" : "JIT'i Etkinleştir")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(jitManager.isJITReadyForWorkload ? SPTheme.success : SPTheme.accent)
                    .foregroundColor(.black)
                    .cornerRadius(12)
                }
                .disabled(jitManager.isBuiltInBusy)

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

    private var pairingFileCard: some View {
        let pv = jitManager.pairingValidation
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("StikJIT Pairing Dosyası", systemImage: "key.horizontal.fill")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
                Spacer()
                StatusBadge(
                    text: pv.isUsable ? "Geçerli" : (pv.exists ? "Kontrol Et" : "Eksik"),
                    color: pv.isUsable ? SPTheme.success : (pv.exists ? SPTheme.warning : SPTheme.danger),
                    icon: pv.isUsable ? "checkmark.seal.fill" : "exclamationmark.circle"
                )
            }

            Text(pv.statusSummary)
                .font(.caption)
                .foregroundColor(SPTheme.textSecondary)

            HStack(spacing: 10) {
                Button {
                    showPairingImporter = true
                } label: {
                    Label(pv.exists ? "pairingFile.plist Değiştir" : "pairingFile.plist İçe Aktar", systemImage: "doc.badge.plus")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(SPTheme.surfaceElevated)
                        .foregroundColor(SPTheme.accent)
                        .cornerRadius(10)
                }
            }

            Text("Konum: Dosyalar → SteamPocket → StikJIT → pairingFile.plist (Finder/AFC veya idevice_pair ile de kopyalanabilir; içerik asla loglanmaz).")
                .font(.caption2)
                .foregroundColor(SPTheme.textSecondary.opacity(0.85))
        }
        .padding(16)
        .spCard()
    }

    private var jitMethodCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("JIT Etkinleştirme Yöntemi")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)

            ForEach(JITMethod.allCases) { method in
                let disabled = (method == .builtInStikJIT && !jitManager.isBuiltInSupported)
                Button {
                    if !disabled {
                        jitManager.selectedMethod = method
                    }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: jitManager.selectedMethod == method ? "largecircle.fill.circle" : "circle")
                            .foregroundColor(disabled ? SPTheme.textSecondary.opacity(0.4) : (jitManager.selectedMethod == method ? SPTheme.accent : SPTheme.textSecondary))
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(method.rawValue)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(disabled ? SPTheme.textSecondary : SPTheme.textPrimary)
                            Text(disabled ? (jitManager.builtInAvailabilityError ?? method.subtitle) : method.subtitle)
                                .font(.caption)
                                .foregroundColor(SPTheme.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(jitManager.selectedMethod == method ? SPTheme.surfaceElevated : SPTheme.background.opacity(0.45))
                    .cornerRadius(10)
                    .opacity(disabled ? 0.6 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(disabled)
            }
        }
        .padding(16)
        .spCard()
    }

    private var builtInStikJITControlsCard: some View {
        let readiness = jitManager.builtInReadiness
        let readinessColor: Color = {
            switch readiness {
            case .ready: return SPTheme.success
            case .unreachable, .notReady: return SPTheme.danger
            case .checking: return SPTheme.accent
            case .idle: return SPTheme.textSecondary
            }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dahili StikJIT Hazırlık & DDI")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
                Spacer()
                StatusBadge(text: readiness.badgeText, color: readinessColor)
            }

            if let detail = readiness.detailMessage {
                Text(detail)
                    .font(.caption)
                    .foregroundColor(readinessColor)
            }

            HStack(spacing: 10) {
                Button {
                    Task { await jitManager.prepareBuiltInJIT() }
                } label: {
                    Label("JIT'i Hazırla (Prepare)", systemImage: "wrench.and.screwdriver.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(SPTheme.surfaceElevated)
                        .foregroundColor(SPTheme.accent)
                        .cornerRadius(10)
                }
                .disabled(jitManager.isBuiltInBusy)

                Button {
                    Task { await jitManager.resetBuiltInDDICache() }
                } label: {
                    Label("DDI Sıfırla", systemImage: "trash.circle")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(SPTheme.surfaceElevated)
                        .foregroundColor(SPTheme.warning)
                        .cornerRadius(10)
                }
                .disabled(jitManager.isBuiltInBusy)
            }

            Toggle(isOn: $jitManager.forceJITScript) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Force JIT Script (universal.js)")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(SPTheme.textPrimary)
                    Text("TXM algılamasını atlayarak universal.js betiğini zorla çalıştırır (varsayılan: kapalı).")
                        .font(.caption2)
                        .foregroundColor(SPTheme.textSecondary)
                }
            }
            .tint(SPTheme.accent)

            VStack(alignment: .leading, spacing: 6) {
                Text("Ön Gereksinimler (İlk Kullanım Kontrol Listesi)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(SPTheme.accent)
                Text("1. iOS 17.4 veya üzeri ve Geliştirici Modu açık olmalı.\n2. Uygulama get-task-allow ile ve 'Keep App Extensions' açık olarak imzalanmalı.\n3. LocalDevVPN bağlı olmalı (Wi-Fi yoksa hücresel + LocalDevVPN + Uçak Modu).\n4. Hazırlık art arda başarısız olursa cihazı yeniden başlatın veya 'DDI Sıfırla' kullanın.")
                    .font(.caption2)
                    .foregroundColor(SPTheme.textSecondary)
            }
            .padding(10)
            .background(SPTheme.background.opacity(0.55))
            .cornerRadius(10)

            if !jitManager.helperLogs.isEmpty {
                DisclosureGroup("StikJIT Helper Günlüğü (\(jitManager.helperLogs.count))", isExpanded: $showLogs) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(jitManager.helperLogs.suffix(20).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(SPTheme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(SPTheme.accent)
            }
        }
        .padding(16)
        .spCard()
    }

    private var jitPoolAndSmokeTestCard: some View {
        let pool = jitManager.snapshot.pool
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ARM64 W^X JIT Bellek Havuzu")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
                Spacer()
                StatusBadge(
                    text: pool.isReady ? "\(pool.sizeMB) MB Aktif" : "Hazır Değil",
                    color: pool.isReady ? SPTheme.success : SPTheme.textSecondary
                )
            }

            HStack {
                Text("Hedef Havuz Boyutu")
                    .font(.caption)
                    .foregroundColor(SPTheme.textSecondary)
                Spacer()
                Picker("Havuz Boyutu", selection: $jitManager.jitPoolSizeMB) {
                    ForEach(poolSizeOptions, id: \.self) { mb in
                        Text("\(mb) MB").tag(mb)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            if pool.isReady {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mod: \(pool.isTXMDualMapped ? "TXM Çift Eşlemeli RX+RW (universal.js)" : "Standart W^X / MAP_JIT")")
                        .font(.caption)
                        .foregroundColor(SPTheme.success)
                    Text("RX: \(pool.rxHex) • RW: \(pool.rwHex)")
                        .font(.caption2.monospaced())
                        .foregroundColor(SPTheme.textSecondary)
                }
            }

            Button {
                jitManager.runARM64SmokeTest()
            } label: {
                Label("Canlı ARM64 JIT Kod Yürütme Testi (21 + 21)", systemImage: "cpu")
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(SPTheme.surfaceElevated)
                    .foregroundColor(jitManager.snapshot.isJITEnabled || pool.isReady ? SPTheme.success : SPTheme.textSecondary)
                    .cornerRadius(10)
            }

            if let smoke = jitManager.lastSmokeTestSummary {
                Text(smoke)
                    .font(.caption2.monospaced())
                    .foregroundColor(smoke.hasPrefix("BAŞARILI") ? SPTheme.success : SPTheme.warning)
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
            diagnosticRow(title: "TXM / SPTM Durumu", value: jitManager.txmStatus.rawValue, ok: true)
            diagnosticRow(title: "Helper Uzantısı", value: SPBuiltInJITClient.shared.helperBundleIdentifier != nil ? "Gömülü (.appex)" : "Eksik", ok: SPBuiltInJITClient.shared.helperBundleIdentifier != nil)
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
