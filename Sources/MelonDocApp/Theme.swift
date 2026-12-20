import AppKit
import SwiftUI

enum MelonTheme {
    // MARK: - Warm Paper & 3-Color Semantic Palette
    static let sidebarBg = Color(hex: 0xF5F4F0)
    static let paperBg = Color(hex: 0xFAFAF7)
    static let panelBg = Color(hex: 0xF7F6F2)
    static let statusBarBg = Color(hex: 0xF5F4F0)
    static let hairline = Color(hex: 0xE6E5DF)
    static let activePill = Color(hex: 0xEAE9E3)
    static let hoverPill = Color(hex: 0xEFEFE9)

    /// Sage Green — structural tags `<tag>` and `</>` + diff accent
    static let tagSage = Color(hex: 0x2E7D52)
    /// Warm Amber-Brown — keys in `<meta>`, `<specs>`, `<io>`, `<decision>`
    static let keyAmber = Color(hex: 0x9A5B13)
    /// Deep Charcoal — primary body text
    static let bodyCharcoal = Color(hex: 0x242422)
    /// Title Ink — H1 document heading
    static let titleInk = Color(hex: 0x1D1D1B)
    /// Muted metadata / secondary captions
    static let mutedText = Color(hex: 0x7A7972)
    static let secondaryText = Color(hex: 0x5B5A54)

    /// Discipline highlight background (#F3F2EC, 6pt corner radius, zero border)
    static let disciplineBg = Color(hex: 0xF3F2EC)
    /// Focused inline block edit background (#F2F1EA)
    static let focusedEditBg = Color(hex: 0xF2F1EA)
    /// Subtle warm-sage tint for pending Agent diff blocks
    static let diffTintBg = Color(hex: 0xF2F5F2)
    /// Subtle warm-rose tint for deleted blocks awaiting review
    static let deletedTintBg = Color(hex: 0xF8F1F0)
    static let deletedAccent = Color(hex: 0xB84A39)

    /// Top review badge palette
    static let reviewBadgeBg = Color(hex: 0xF3EFE3)
    static let reviewBadgeText = Color(hex: 0x8C6226)

    /// Agent thread icon accent
    static let agentAccent = Color(hex: 0x4F63D2)

    // MARK: - AppKit NSColor counterparts (for NSTextView syntax highlighting)
    static let nsPaperBg = NSColor(hex: 0xFAFAF7)
    static let nsTagSage = NSColor(hex: 0x2E7D52)
    static let nsKeyAmber = NSColor(hex: 0x9A5B13)
    static let nsBodyCharcoal = NSColor(hex: 0x242422)
    static let nsTitleInk = NSColor(hex: 0x1D1D1B)
    static let nsMutedText = NSColor(hex: 0x7A7972)
    static let nsCodeBg = NSColor(hex: 0xF3F2EC)

    // MARK: - Typography
    static let titleFont = Font.system(size: 30, weight: .bold, design: .default)
    static let monoTagFont = Font.system(size: 13.5, weight: .medium, design: .monospaced)
    static let monoKeyFont = Font.system(size: 13.5, weight: .medium, design: .monospaced)
    static let bodyFont = Font.system(size: 14.5, weight: .regular, design: .default)
    static let sidebarItemFont = Font.system(size: 13, weight: .regular, design: .default)
    static let sidebarSectionFont = Font.system(size: 11.5, weight: .medium, design: .default)
    static let statusFont = Font.system(size: 11.5, weight: .regular, design: .default)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}
