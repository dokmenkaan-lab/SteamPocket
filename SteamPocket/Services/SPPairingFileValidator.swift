import Foundation

struct PairingFileValidationResult: Equatable {
    let exists: Bool
    let isValidPlist: Bool
    let maskedUDID: String?
    let hasHostID: Bool
    let hasCertificates: Bool
    let fileSizeBytes: Int64
    let statusSummary: String

    var isUsable: Bool {
        exists && isValidPlist && (hasCertificates || hasHostID || maskedUDID != nil)
    }
}

/// Validates Documents/StikJIT/pairingFile.plist safely without logging private keys or certificates.
enum SPPairingFileValidator {
    static func validate(url: URL) -> PairingFileValidationResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return PairingFileValidationResult(
                exists: false,
                isValidPlist: false,
                maskedUDID: nil,
                hasHostID: false,
                hasCertificates: false,
                fileSizeBytes: 0,
                statusSummary: "pairingFile.plist henüz eklenmedi."
            )
        }

        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return PairingFileValidationResult(
                exists: true,
                isValidPlist: false,
                maskedUDID: nil,
                hasHostID: false,
                hasCertificates: false,
                fileSizeBytes: size,
                statusSummary: "Dosya okunamadı veya boş."
            )
        }

        guard let rawPlist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = rawPlist as? [String: Any] else {
            return PairingFileValidationResult(
                exists: true,
                isValidPlist: false,
                maskedUDID: nil,
                hasHostID: false,
                hasCertificates: false,
                fileSizeBytes: size,
                statusSummary: "Geçersiz plist biçimi. idevice_pair / Finder eşleştirme dosyasını seçin."
            )
        }

        let udidRaw = (dict["UDID"] as? String) ?? (dict["udid"] as? String)
        let maskedUDID = udidRaw.map { str -> String in
            let suffix = str.suffix(6)
            return "••••\(suffix)"
        }
        let hasHostID = (dict["HostID"] as? String)?.isEmpty == false
        let hasCerts = (dict["RootCertificate"] != nil) || (dict["HostCertificate"] != nil) || (dict["DeviceCertificate"] != nil)

        let summary: String
        if hasCerts && hasHostID {
            summary = "Geçerli StikJIT Pairing dosyası hazır\(maskedUDID.map { " (\($0))" } ?? "")."
        } else if hasCerts || hasHostID {
            summary = "Pairing plist okundu; bazı alanlar eksik olabilir."
        } else {
            summary = "Plist dosyası okundu ancak beklenen pairing anahtarları (HostID / Sertifika) bulunamadı."
        }

        return PairingFileValidationResult(
            exists: true,
            isValidPlist: true,
            maskedUDID: maskedUDID,
            hasHostID: hasHostID,
            hasCertificates: hasCerts,
            fileSizeBytes: size,
            statusSummary: summary
        )
    }
}
