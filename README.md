# SteamPocket v2.0.0 (iOS `.ipa` / `.tipa`)

**SteamPocket**, iPhone ve iPad cihazlarda **resmi Steam OpenID ile hesabınıza bağlanan**, gömülü **Dahili StikJIT (`StikJIT.xcframework` + `SteamPocketJITHelper.appex`)** sayesinde kendi **`pairingFile.plist`** dosyanızla doğrudan uygulama içinden JIT açabilen, **ARM64 W^X JIT bellek havuzu**, **Wine / Box64 / UTM konteyner yöneticisi**, **Windows PE32/PE64 `.exe` analiz aracı** ve **sanal oyun kolu / fare trackpad + fiziksel kontrolcü** desteğini tek çatı altında sunan açık kaynaklı bir SwiftUI + C iOS uygulamasıdır.

---

## Hızlı Kurulum (`.ipa` / SideStore / AltStore)

### Yöntem 1: SideStore veya AltStore Kaynağı (Otomatik Güncelleme)
SideStore veya AltStore Classic içinde **Sources → +** bölümüne şu adresi ekleyin:

```text
https://raw.githubusercontent.com/dokmenkaan-lab/SteamPocket/main/apps.json
```

> **Çok Önemli:** SideStore veya AltStore kurulum sırasında sorarsa **`Keep App Extensions`** seçeneğini mutlaka **açık** bırakın; Dahili StikJIT yardımcı uzantısı (`SteamPocketJITHelper.appex`) bu uzantı üzerinden çalışır.

### Yöntem 2: Doğrudan `.ipa` / `.tipa` İndirme
**[Releases](../../releases)** sekmesinden son sürümü indirin:
- **`SteamPocket.ipa`**: SideStore, AltStore Classic, Sideloadly, ESign ve LiveContainer için imzasız ARM64 iOS paketi.
- **`SteamPocket-TrollStore.tipa`**: TrollStore cihazları için `get-task-allow` ve `increased-memory-limit` yetkileriyle ad-hoc imzalı paket.

---

## Pairing File ile Dahili StikJIT Kurulumu (Bilgisayarsız)

1. Cihazınızda **Geliştirici Modu (Developer Mode)** açık olsun (iOS 17.4 – iOS 26/27+).
2. **LocalDevVPN** bağlantısını açın.
3. SteamPocket uygulamasını açın → ana ekrandaki **Hızlı Kurulum** kartından veya **JIT & Motor → pairingFile.plist İçe Aktar** butonundan eşleştirme dosyanızı seçin (alternatif olarak iOS **Dosyalar → SteamPocket → StikJIT → `pairingFile.plist`** konumuna bırakabilirsiniz).
4. **JIT'i Hazırla (Prepare)** veya doğrudan **JIT'i Etkinleştir** butonuna dokunun:
   - `SteamPocketJITHelper.appex` ayrı bir süreç olarak başlar, LocalDevVPN (`10.7.0.1`) ve Bonjour `_remotepairing._tcp` üzerinden cihaza bağlanır.
   - Gerekli Developer Disk Image (DDI / Cryptex) dosyalarını indirip otomatik bağlar.
   - Cihazda TXM/SPTM varsa `universal.js` ile çift eşlemeli (RX+RW) ARM64 JIT havuzunu (32–256 MB) ayırır ve temiz biçimde ayrılır.
   - **Canlı ARM64 JIT Kod Yürütme Testi** (`add w0, w0, w1; ret` → `21 + 21 = 42`) ile dinamik kod çalıştırmanın aktif olduğunu anında doğrular.

> **LiveContainer Kullanıcıları:** LiveContainer uygulama uzantılarını başlatamadığı için SteamPocket otomatik olarak LiveContainer ortamını (`LC_HOME_PATH`) algılar ve **StikDebug** yöntemine yönlendirir (LiveContainer ayarlarında *Use LiveContainer's Bundle ID* açık olmalıdır).

---

## Özellikler

- **Resmi Steam Hesap Bağlantısı (Sunucusuz)**
  - **Steam OpenID 2.0 WebView** (Steam Guard / QR kod destekli, sunucudan `check_authentication` doğrulamalı)
  - Profil linki, kullanıcı adı veya `SteamID64` ile API anahtarsız kütüphane çekme + opsiyonel **Steam Web API Key** (iOS Keychain)
  - **Steam AppID ile doğrudan oyun ekleme**, oynama süresi/uyumluluk sıralaması ve 128 MB kapak önbelleği
- **Dahili StikJIT + Çoklu JIT Yöntemleri**
  - **Dahili StikJIT (`StikJIT.xcframework` v2.0.1 + `SteamPocketJITHelper.appex`)**
  - **StikDebug** (`stikdebug://enable-jit`), **AltStore / SideStore (AltJIT)** ve **Wait for Debugger**
  - Gerçek zamanlı `csops(CS_DEBUGGED)`, `get-task-allow`, TXM/SPTM durumu, Jetsam RAM (`os_proc_available_memory`) ve Metal GPU telemetrisi
  - Çift eşlemeli W^X ARM64 JIT bellek havuzu (`SPJITBridge.c`) ve canlı makine kodu testi (`21 + 21 = 42`)
- **Wine / Box64 / UTM Konteyner Yöneticisi & PE32/PE64 `.exe` Analizi**
  - `Documents/Containers/` altında `drive_c`, `box64.conf`, `env.sh`, `launch.sh` ve `steam_appid.txt` üretimi
  - Cihaz içi **PE32/PE64 İkili İnceleyici** (`PEBinaryInspector.swift`): Mimari (x86/x64/ARM64), DirectX/Vulkan/Steamworks/Anti-Cheat DLL analizi
  - UTM / Linux Wine köprüsü için [`scripts/bootstrap-steam-wine.sh`](scripts/bootstrap-steam-wine.sh) ve [`scripts/local-display-bridge.py`](scripts/local-display-bridge.py) (noVNC + Gamepad + Fare + Klavye WebSocket köprüsü)
- **Oyun Oturumu & Kontrolcüler**
  - Oyun açılışında otomatik Dahili StikJIT aktivasyonu
  - Şeffaflık ayarlı **Sanal Oyun Kolu** (çift analog, D-Pad, ABXY, L1/R1/L2/R2, Start/Select/Steam)
  - **Fare Dokunmatik Alanı (Trackpad)** + Sol/Sağ Tık + hızlı PC klavye tuşları (`ESC`, `TAB`, `ENTER`, `SPACE`, `CTRL`, `ALT`, `F11`, `WASD`)
  - Bluetooth / USB-C **Xbox, PlayStation DualSense, Backbone One ve MFi** fiziksel kol desteği

---

## Kaynaktan Derleme (macOS / Xcode 27+)

```bash
mkdir -p Vendor
curl -fSL -o Vendor/StikJIT.xcframework.zip \
  "https://github.com/StikDebug/StikJIT/releases/download/2.0.1/StikJIT.xcframework.zip"
unzip -q Vendor/StikJIT.xcframework.zip -d Vendor/
brew install xcodegen
xcodegen generate
open SteamPocket.xcodeproj
```

## Lisans & Üçüncü Parti Bileşenler
- SteamPocket kaynak kodu: [MIT License](LICENSE)
- Gömülü [StikJIT.xcframework](https://github.com/StikDebug/StikJIT): MPL-2.0
