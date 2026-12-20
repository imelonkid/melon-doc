import AppKit
import SwiftUI

enum MelonTheme {
    // MARK: - Warm Cream + Fresh Light Sage-Mint Green Editorial Palette
    static let sidebarBg = Color(hex: 0xF4F1E8)
    static let paperBg = Color(hex: 0xF7F5EE)
    static let cardBg = Color(hex: 0xFCFBF7)
    static let panelBg = Color(hex: 0xF4F1E8)
    static let statusBarBg = Color(hex: 0xF4F1E8)
    static let hairline = Color(hex: 0xE8E4DA)
    static let activePill = Color(hex: 0xEAE7DE)
    static let hoverPill = Color(hex: 0xEFECE3)

    /// Primary Accent — Fresh Light Sage-Mint Green (#47A882)
    static let accentTeal = Color(hex: 0x47A882)
    static let accentTealHover = Color(hex: 0x3B9672)
    static let accentTealSoft = Color(hex: 0xE6F5EE)
    static let accentGreenText = Color(hex: 0x2F8564)
    static let accentGreenBorder = Color(hex: 0xBFE5D4)

    /// Notebook Spine Accents (softer, lighter editorial tones)
    static let spineTeal = Color(hex: 0x47A882)
    static let spineTerracotta = Color(hex: 0xCE776B)
    static let spineAmber = Color(hex: 0xC6934B)
    static let spineSlate = Color(hex: 0x5A84A2)

    /// BDM 3-Color Semantic Tokens
    static let tagSage = Color(hex: 0x2F8564)
    static let keyAmber = Color(hex: 0x9A5B13)
    static let bodyCharcoal = Color(hex: 0x1F2421)
    static let titleInk = Color(hex: 0x1F2421)
    static let mutedText = Color(hex: 0x7A7D78)
    static let secondaryText = Color(hex: 0x4E544F)

    /// Discipline highlight, inline code pill & focused edit surfaces
    static let disciplineBg = Color(hex: 0xEFECE2)
    static let inlineCodeBg = Color(hex: 0xECEAE3)
    static let focusedEditBg = Color(hex: 0xECE8DC)

    /// Soft Pale Pink / Light Red for Pending-Approval Agent Diff Blocks
    static let diffTintBg = Color(hex: 0xFDF1F1)
    static let diffAccent = Color(hex: 0xDF8A90)
    /// Subtle rose tint for deleted blocks awaiting review
    static let deletedTintBg = Color(hex: 0xFBE9E9)
    static let deletedAccent = Color(hex: 0xCF6A71)

    /// Review badge palette (soft rose matching pending-approval blocks)
    static let reviewBadgeBg = Color(hex: 0xFDF1F1)
    static let reviewBadgeText = Color(hex: 0xB8565E)

    /// Agent icon accent
    static let agentAccent = Color(hex: 0x47A882)

    // MARK: - AppKit NSColor counterparts (for NSTextView syntax highlighting)
    static let nsPaperBg = NSColor(hex: 0xF7F5EE)
    static let nsTagSage = NSColor(hex: 0x2F8564)
    static let nsKeyAmber = NSColor(hex: 0x9A5B13)
    static let nsBodyCharcoal = NSColor(hex: 0x1F2421)
    static let nsTitleInk = NSColor(hex: 0x1F2421)
    static let nsMutedText = NSColor(hex: 0x7A7D78)
    static let nsCodeBg = NSColor(hex: 0xEFECE2)

    // MARK: - Editorial Typography
    static let brandSerifFont = Font.system(size: 22, weight: .bold, design: .serif).italic()
    static let titleFont = Font.system(size: 24, weight: .bold, design: .serif)
    static let cardTitleSerifFont = Font.system(size: 14, weight: .semibold, design: .serif)
    static let eyebrowFont = Font.system(size: 9.5, weight: .bold, design: .default)
    static let monoTagFont = Font.system(size: 12.5, weight: .medium, design: .monospaced)
    static let monoKeyFont = Font.system(size: 12.5, weight: .medium, design: .monospaced)
    static let bodyFont = Font.system(size: 13.5, weight: .regular, design: .default)
    static let sidebarItemFont = Font.system(size: 12.5, weight: .regular, design: .default)
    static let sidebarSectionFont = Font.system(size: 10, weight: .semibold, design: .default)
    static let statusFont = Font.system(size: 11, weight: .regular, design: .default)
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
