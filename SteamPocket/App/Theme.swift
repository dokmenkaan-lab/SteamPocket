import SwiftUI

enum SPTheme {
    static let background = Color(red: 0.055, green: 0.078, blue: 0.106)       // #0E141B
    static let surface = Color(red: 0.098, green: 0.145, blue: 0.200)          // #192533
    static let surfaceElevated = Color(red: 0.133, green: 0.196, blue: 0.275)  // #223246
    static let accent = Color(red: 0.400, green: 0.753, blue: 0.957)           // #66C0F4 Steam Cyan
    static let accentStrong = Color(red: 0.102, green: 0.624, blue: 1.000)     // #1A9FFF
    static let success = Color(red: 0.290, green: 0.871, blue: 0.502)          // #4ADE80
    static let warning = Color(red: 0.984, green: 0.749, blue: 0.141)          // #FBBF24
    static let danger = Color(red: 0.973, green: 0.443, blue: 0.443)           // #F87171
    static let textPrimary = Color(red: 0.918, green: 0.945, blue: 0.973)
    static let textSecondary = Color(red: 0.580, green: 0.667, blue: 0.757)
    static let border = Color.white.opacity(0.09)
}

struct SPCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var elevated: Bool = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(elevated ? SPTheme.surfaceElevated : SPTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(SPTheme.border, lineWidth: 1)
            )
    }
}

extension View {
    func spCard(cornerRadius: CGFloat = 16, elevated: Bool = false) -> some View {
        modifier(SPCardModifier(cornerRadius: cornerRadius, elevated: elevated))
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundColor(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(color.opacity(0.16))
        )
        .overlay(
            Capsule()
                .stroke(color.opacity(0.35), lineWidth: 0.8)
        )
    }
}
