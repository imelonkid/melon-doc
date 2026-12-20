import AppKit
import SwiftUI

enum MelonTheme {
    /// Active theme backing store synchronized by `AppState.setTheme(_:)`.
    /// Views in `Renderer/` read `@Environment(\.bdmTheme)` directly; chrome views also stay in sync here.
    static var active: BDMTheme = .editorialLightGreen

    static var sidebarBg: Color { active.sidebarBg }
    static var paperBg: Color { active.paperBg }
    static var cardBg: Color { active.cardBg }
    static var panelBg: Color { active.panelBg }
    static var statusBarBg: Color { active.statusBarBg }
    static var inputBg: Color { active.inputBg }
    static var hairline: Color { active.hairline }
    static var activePill: Color { active.activePill }
    static var hoverPill: Color { active.hoverPill }

    static var accentTeal: Color { active.accent }
    static var accentTealHover: Color { active.accentHover }
    static var accentTealSoft: Color { active.accentSoft }
    static var accentGreenText: Color { active.accentText }
    static var accentGreenBorder: Color { active.accentBorder }

    static var spineTeal: Color { active.spinePalette[0] }
    static var spineTerracotta: Color { active.spinePalette[1] }
    static var spineAmber: Color { active.spinePalette[2] }
    static var spineSlate: Color { active.spinePalette[3] }

    static var tagSage: Color { active.tagColor }
    static var keyAmber: Color { active.keyColor }
    static var bodyCharcoal: Color { active.bodyInk }
    static var titleInk: Color { active.titleInk }
    static var mutedText: Color { active.mutedText }
    static var secondaryText: Color { active.secondaryText }

    static var disciplineBg: Color { active.disciplineBg }
    static var inlineCodeBg: Color { active.inlineCodeBg }
    static var focusedEditBg: Color { active.focusedEditBg }

    static var diffTintBg: Color { active.diffTintBg }
    static var diffAccent: Color { active.diffAccent }
    static var deletedTintBg: Color { active.deletedTintBg }
    static var deletedAccent: Color { active.deletedAccent }

    static var reviewBadgeBg: Color { active.reviewBadgeBg }
    static var reviewBadgeText: Color { active.reviewBadgeText }
    static var agentAccent: Color { active.accent }

    static var nsPaperBg: NSColor { active.nsPaperBg }
    static var nsTagSage: NSColor { active.nsTagColor }
    static var nsKeyAmber: NSColor { active.nsKeyColor }
    static var nsBodyCharcoal: NSColor { active.nsBodyInk }
    static var nsTitleInk: NSColor { active.nsTitleInk }
    static var nsMutedText: NSColor { active.nsMutedText }
    static var nsCodeBg: NSColor { active.nsCodeBg }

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
