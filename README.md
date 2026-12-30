# SteamPocket (iOS `.ipa`)

**SteamPocket**, iPhone ve iPad cihazlarda **Steam hesabınıza doğrudan bağlanabilen**, oyun kütüphanenizi ve uyumluluk analizlerinizi gösteren, gerçek zamanlı **iOS JIT (`CS_DEBUGGED` / StikDebug / iOS 26 TXM)** tanılama yapan ve **deneysel yerel Wine / Box64 / UTM konteyner başlatıcı + sanal/fiziksel oyun kolu** altyapısını bir araya getiren açık kaynaklı bir SwiftUI + C iOS projesidir.

> **Otomatik `.ipa` Derleme:** Bu repo, GitHub Actions (`macos-latest` + Xcode + XcodeGen) ile her güncellemede gerçek ARM64 **`SteamPocket.ipa`** ve **`SteamPocket-TrollStore.tipa`** dosyalarını otomatik olarak derler ve **Releases** sekmesinde yayınlar.

---

## Özellikler

- **Resmi Steam Hesap Bağlantısı (Sunucusuz, Cihaz İçi)**
  - **Steam OpenID 2.0 WebView Girişi**: Resmi `steamcommunity.com/openid/login` sayfası üzerinden şifreniz veya **Steam Guard QR** ile doğrudan giriş yapar, OpenID imzasını Steam sunucularından doğrular ve `SteamID64` kimliğinizi alır.
  - **API Anahtarsız Kütüphane Senkronizasyonu**: Profil linki, kullanıcı adı veya `SteamID64` ile herkese açık oyun kütüphanenizi, oynama sürelerinizi ve yüksek çözünürlüklü Steam kapak görsellerini otomatik çeker.
  - **Opsiyonel Steam Web API Key**: iOS **Keychain** içinde güvenli olarak saklanır ve `IPlayerService/GetOwnedGames` / `ISteamUser/GetPlayerSummaries` üzerinden zengin veri çeker.
- **Gerçek iOS JIT & Çekirdek Telemetrisi (`SPJITBridge.c`)**
  - `csops(CS_OPS_STATUS)` ile anlık `CS_DEBUGGED` bayrağı ve ham code-signing bayrak okuması
  - `SecTaskCopyValueForEntitlement("get-task-allow")` ile sideload imza yetkisi kontrolü
  - `mmap(..., PROT_READ | PROT_WRITE | PROT_EXEC, MAP_JIT)` canlı bellek doğrulaması
  - `os_proc_available_memory()` ile iOS **Jetsam** bellek sınırı ve **Metal GPU** izleme
  - **LiveContainer** ortam algılama (`LC_HOME_PATH`)
  - **StikDebug** (`stikdebug://enable-jit?bundle-id=...&pid=...&script-name=universal.js`), **iOS 26 TXM/SPTM universal.js** breakpoint yardımcıları, **SideStore/AltStore (AltJIT)** ve *Wait for Debugger* desteği
- **Wine / Box64 / UTM Konteyner Yöneticisi & PE32/PE64 `.exe` Analizi**
  - `Documents/Containers/<id>/` altında gerçek `drive_c/`, `box64.conf`, `env.sh`, `launch.sh` ve `steam_appid.txt` üretimi
  - Cihaz içi **Windows PE32/PE64 İkili İnceleyici (`PEBinaryInspector.swift`)**: Herhangi bir `.exe` dosyasının `x86` / `x86_64` / `ARM64` mimarisini, GUI/Console alt sistemini ve `d3d11.dll`, `d3d12.dll`, `vulkan-1.dll`, `steam_api64.dll`, `EasyAntiCheat`, `BattlEye` gibi bağımlılıklarını yerel olarak analiz eder.
  - `Documents/Runtimes/` ve `Documents/StikJIT/pairingFile.plist` yönetimi (`UIFileSharingEnabled = true` ile iOS Dosyalar uygulamasından doğrudan erişim).
  - **UTM / Linux Guest Köprüsü**: Tek tuşla `steampocket-utm-bootstrap.sh` dışa aktarımı + `scripts/local-display-bridge.py` ile tam ekran noVNC ekran ve düşük gecikmeli WebSocket oyun kolu aktarımı.
- **Sanal & Fiziksel Oyun Kolu (`GameController` + Haptics)**
  - Çift analog çubuk, D-Pad, ABXY, L1/R1, L2/R2, Start/Select/Steam tuşlu şeffaf dokunmatik oyun kolu
  - Bluetooth / USB-C **Xbox, PlayStation DualSense, Backbone One ve MFi** kollarıyla otomatik eşleşme

---

## İndirme ve Kurulum (`.ipa`)

1. Bu reponun **[Releases](../../releases)** sayfasından en son **`SteamPocket.ipa`** dosyasını indirin.
2. iPhone / iPad cihazınıza aşağıdaki yöntemlerden biriyle kurun:
   - **SideStore / AltStore Classic** *(JIT için önerilen)*: `.ipa` dosyasını paylaş menüsüyle SideStore/AltStore üzerinden imzalayıp yükleyin.
   - **Sideloadly**: Bilgisayardan Apple ID ile imzalayıp yükleyin.
   - **TrollStore**: Releases içindeki **`SteamPocket-TrollStore.tipa`** dosyasını kullanın.
3. **JIT Etkinleştirme (iOS 17.4 – iOS 26+):**
   - [StikDebug](https://github.com/StikDebug/StikDebug) + LocalDevVPN kurun ve tek seferlik pairing işlemini tamamlayın.
   - SteamPocket → **JIT & Motor** sekmesinde **JIT'i Etkinleştir** butonuna dokunun (iOS 26 TXM cihazlarda *universal.js* anahtarını açın).

---

## UTM / Linux Wine Köprüsü ile Oyun Çalıştırma

iOS işletim sistemi donanım/çekirdek kısıtları nedeniyle Windows `.exe` dosyalarını doğrudan yerel olarak yürütemez; tam oyun yürütme için ya `Documents/Runtimes/` içine deneysel Wine/Box64/RootFS paketi eklemeniz ya da UTM / Linux konteyneri köprülemeniz gerekir:

```bash
# UTM Linux VM veya Linux/Wine ortamında:
chmod +x scripts/bootstrap-steam-wine.sh scripts/local-display-bridge.py
./scripts/bootstrap-steam-wine.sh <STEAM_APP_ID> 1280x720
```

Ardından SteamPocket içinde oyunu başlatıp üst çubuktan **Ekran (noVNC)** görünümüne geçerek sanal veya fiziksel oyun koluyla oynayabilirsiniz.

---

## Kaynaktan Derleme (macOS)

```bash
brew install xcodegen
xcodegen generate
open SteamPocket.xcodeproj
```

Veya komut satırından imzasız `.ipa` üretmek için:

```bash
xcodebuild -project SteamPocket.xcodeproj -scheme SteamPocket \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

---

## Teknik Sınırlar Hakkında Şeffaf Not

- iOS güvenlik mimarisi (W^X, Jetsam bellek sınırları, çekirdek çağrı kısıtları) nedeniyle yerel emülasyon **deneyseldir** ve yalnızca JIT açıkken hafif/2D/indie Windows oyunları veya UTM/Linux VM köprüsüyle pratiktir.
- Çekirdek seviyesi Anti-Cheat kullanan oyunlar (Easy Anti-Cheat, BattlEye, Vanguard vb.) yerel Wine/emülasyon ortamında çalışmaz.
- SteamPocket hiçbir Valve/Steam şifresini saklamaz; kimlik doğrulama yalnızca resmi Steam OpenID 2.0 üzerinden yapılır.

## Lisans

[MIT License](LICENSE)
