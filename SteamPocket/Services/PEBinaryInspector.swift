import Foundation

/// Parses real Windows DOS/PE32/PE64 executable headers (.exe / .dll) locally on iOS
/// to determine architecture (x86/x64/ARM64), subsystem, and required DirectX/Vulkan/Steamworks DLLs.
enum PEBinaryInspector {
    static func inspect(url: URL) -> PEBinaryInfo {
        let fileName = url.lastPathComponent
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return invalidInfo(url: url, fileName: fileName, fileSize: fileSize, reason: "Dosya okunamadı.")
        }
        defer { try? handle.close() }

        // Read first 512 KB for PE header + import strings scan (keeps memory tiny on iOS)
        let sampleData = (try? handle.read(upToCount: 512 * 1024)) ?? Data()
        guard sampleData.count >= 64,
              sampleData[0] == 0x4D, // 'M'
              sampleData[1] == 0x5A  // 'Z'
        else {
            return invalidInfo(url: url, fileName: fileName, fileSize: fileSize, reason: "Geçerli bir Windows PE (.exe) başlığı (MZ) bulunamadı.")
        }

        let peOffset = Int(readUInt32LE(sampleData, at: 0x3C))
        guard peOffset > 0,
              peOffset + 24 < sampleData.count,
              sampleData[peOffset] == 0x50,     // 'P'
              sampleData[peOffset + 1] == 0x45, // 'E'
              sampleData[peOffset + 2] == 0x00,
              sampleData[peOffset + 3] == 0x00
        else {
            return invalidInfo(url: url, fileName: fileName, fileSize: fileSize, reason: "PE\\0\\0 imzası geçersiz.")
        }

        let machine = readUInt16LE(sampleData, at: peOffset + 4)
        let numberOfSections = Int(readUInt16LE(sampleData, at: peOffset + 6))
        let sizeOfOptionalHeader = Int(readUInt16LE(sampleData, at: peOffset + 20))

        let (archName, is64Bit): (String, Bool) = {
            switch machine {
            case 0x014C: return ("x86 (32-bit i386)", false)
            case 0x8664: return ("x86_64 (64-bit AMD64)", true)
            case 0xAA64: return ("ARM64 (Windows on ARM)", true)
            case 0x01C4: return ("ARMv7 Thumb-2", false)
            default: return (String(format: "Bilinmeyen (0x%04X)", machine), false)
            }
        }()

        let optHeaderOffset = peOffset + 24
        var subsystemText = "Bilinmiyor"
        if sizeOfOptionalHeader >= 70, optHeaderOffset + 70 < sampleData.count {
            let magic = readUInt16LE(sampleData, at: optHeaderOffset)
            let subsystemOffset = optHeaderOffset + 68
            if magic == 0x010B || magic == 0x020B, subsystemOffset + 2 <= sampleData.count {
                let subsystem = readUInt16LE(sampleData, at: subsystemOffset)
                switch subsystem {
                case 2: subsystemText = "Windows GUI (Grafik Uygulaması)"
                case 3: subsystemText = "Windows CUI (Konsol)"
                default: subsystemText = "Subsystem #\(subsystem)"
                }
            }
        }

        // Parse section names
        var sections: [String] = []
        let sectionTableOffset = optHeaderOffset + sizeOfOptionalHeader
        let clampedSections = min(numberOfSections, 16)
        for idx in 0..<clampedSections {
            let entryOffset = sectionTableOffset + idx * 40
            guard entryOffset + 8 <= sampleData.count else { break }
            let nameSlice = sampleData[entryOffset..<(entryOffset + 8)]
            let rawName = String(bytes: nameSlice.prefix(while: { $0 != 0 }), encoding: .ascii) ?? ""
            if !rawName.isEmpty {
                sections.append(rawName)
            }
        }

        // Scan binary ASCII strings for DirectX, Vulkan, Steamworks, Anti-Cheat, Engines
        let asciiText = String(decoding: sampleData, as: UTF8.self).lowercased()
        let signatures: [(needle: String, label: String)] = [
            ("steam_api64.dll", "Steamworks 64-bit"),
            ("steam_api.dll", "Steamworks 32-bit"),
            ("d3d12.dll", "DirectX 12"),
            ("d3d11.dll", "DirectX 11"),
            ("d3d9.dll", "DirectX 9"),
            ("vulkan-1.dll", "Vulkan"),
            ("opengl32.dll", "OpenGL"),
            ("sdl2.dll", "SDL2"),
            ("unityplayer.dll", "Unity Engine"),
            ("xinput1_", "XInput Gamepad"),
            ("easyanticheat", "Easy Anti-Cheat"),
            ("beservice", "BattlEye Anti-Cheat"),
            ("fmod", "FMOD Audio"),
            ("xaudio2", "XAudio2")
        ]

        var detected: [String] = []
        for sig in signatures where asciiText.contains(sig.needle) {
            detected.append(sig.label)
        }

        let recommendation: String
        if detected.contains("Easy Anti-Cheat") || detected.contains("BattlEye Anti-Cheat") {
            recommendation = "Çekirdek seviyesi Anti-Cheat tespit edildi. Yerel Wine/UTM emülasyonu bu oyunu engelleyecektir."
        } else if detected.contains("DirectX 12") {
            recommendation = "DirectX 12 tespit edildi. iOS bellek/GPU sınırları nedeniyle yerel çalıştırma çok ağır olabilir; DXVK + JIT + yüksek RAM önerilir."
        } else if is64Bit {
            recommendation = "64-bit Windows ikilisi: Box64 + Wine64 + DXVK/MoltenVK konteyneri (JIT aktif) önerilir."
        } else {
            recommendation = "32-bit Windows ikilisi: Wine WoW64 / Box86 + WineD3D veya DXVK konteyneri (JIT aktif) önerilir."
        }

        return PEBinaryInfo(
            fileURL: url,
            fileName: fileName,
            fileSizeBytes: fileSize,
            isValidPE: true,
            architecture: archName,
            is64Bit: is64Bit,
            subsystem: subsystemText,
            sectionNames: sections,
            detectedFrameworks: detected,
            recommendation: recommendation
        )
    }

    private static func invalidInfo(url: URL, fileName: String, fileSize: Int64, reason: String) -> PEBinaryInfo {
        PEBinaryInfo(
            fileURL: url,
            fileName: fileName,
            fileSizeBytes: fileSize,
            isValidPE: false,
            architecture: "Geçersiz",
            is64Bit: false,
            subsystem: "-",
            sectionNames: [],
            detectedFrameworks: [],
            recommendation: reason
        )
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
