import AppKit
import MelonDocCore
import SwiftUI

/// Restrained Morandi pill colors for BDM v2.0 Edit Mode & Source Highlighting.
struct BDMTagPillStyle: Equatable {
    let bg: Color
    let fg: Color
    let nsFg: NSColor
}

/// Pluggable renderer theme identifiers.
/// All visual styling lives strictly in the Renderer layer — never in BDM Spec or BDM Parser AST.
enum BDMThemeID: String, CaseIterable, Identifiable, Codable {
    case editorialLightGreen = "editorial_light_green"
    case classicPaper = "classic_paper"
    case midnightInk = "midnight_ink"
    case editorialMagazine = "editorial_magazine"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .editorialLightGreen: return "暖纸浅绿"
        case .classicPaper: return "经典暖白"
        case .midnightInk: return "深邃夜墨"
        case .editorialMagazine: return "杂志刊物"
        }
    }

    var shortLabel: String {
        switch self {
        case .editorialLightGreen: return "浅绿"
        case .classicPaper: return "暖白"
        case .midnightInk: return "夜墨"
        case .editorialMagazine: return "刊物"
        }
    }

    var swatchColor: Color {
        switch self {
        case .editorialLightGreen: return Color(hex: 0x47A882)
        case .classicPaper: return Color(hex: 0x9A5B13)
        case .midnightInk: return Color(hex: 0x263238)
        case .editorialMagazine: return Color(hex: 0x2C4470)
        }
    }

    var theme: BDMTheme {
        switch self {
        case .editorialLightGreen: return .editorialLightGreen
        case .classicPaper: return .classicPaper
        case .midnightInk: return .midnightInk
        case .editorialMagazine: return .editorialMagazine
        }
    }
}

/// Complete visual token set consumed by the Pluggable Multi-Theme Renderer and App chrome.
struct BDMTheme: Equatable {
    let id: BDMThemeID
    let colorScheme: ColorScheme

    // Surfaces
    let sidebarBg: Color
    let paperBg: Color
    let cardBg: Color
    let panelBg: Color
    let statusBarBg: Color
    let inputBg: Color
    let hairline: Color
    let activePill: Color
    let hoverPill: Color

    // Primary Accent
    let accent: Color
    let accentHover: Color
    let accentSoft: Color
    let accentText: Color
    let accentBorder: Color

    // Notebook Spine Accents
    let spinePalette: [Color]

    // BDM Semantic Syntax & Body Ink
    let tagColor: Color
    let keyColor: Color
    let bodyInk: Color
    let titleInk: Color
    let mutedText: Color
    let secondaryText: Color

    // Callout / Code / Inline Edit Surfaces
    let disciplineBg: Color
    let inlineCodeBg: Color
    let focusedEditBg: Color

    // Pending-Approval Diff Styling (soft pale pink/rose across light themes, subtle rose on dark)
    let diffTintBg: Color
    let diffAccent: Color
    let deletedTintBg: Color
    let deletedAccent: Color
    let reviewBadgeBg: Color
    let reviewBadgeText: Color

    // AppKit NSColor counterparts (for NSTextView source editor & window background)
    let nsPaperBg: NSColor
    let nsTagColor: NSColor
    let nsKeyColor: NSColor
    let nsBodyInk: NSColor
    let nsTitleInk: NSColor
    let nsMutedText: NSColor
    let nsCodeBg: NSColor

    /// 4-Category Restrained Morandi Tag Pill Palette (strictly in Renderer, adapted for Light & Dark themes).
    func tagPillStyle(for kind: BDMBlockKind) -> BDMTagPillStyle {
        let isDark = (colorScheme == .dark)
        switch kind {
        case .meta, .specs, .io, .custom:
            // Structure / Meta — Soft Sage
            return isDark
                ? BDMTagPillStyle(bg: Color(hex: 0x20322B), fg: Color(hex: 0x7EC4A6), nsFg: NSColor(hex: 0x7EC4A6))
                : BDMTagPillStyle(bg: Color(hex: 0xE8F0EC), fg: Color(hex: 0x366352), nsFg: NSColor(hex: 0x366352))
        case .layout, .summary, .markdown:
            // Layout / Narrative — Soft Mist-Blue
            return isDark
                ? BDMTagPillStyle(bg: Color(hex: 0x202C3A), fg: Color(hex: 0x8BB3DC), nsFg: NSColor(hex: 0x8BB3DC))
                : BDMTagPillStyle(bg: Color(hex: 0xE8EEF5), fg: Color(hex: 0x3A5676), nsFg: NSColor(hex: 0x3A5676))
        case .decision, .discipline, .pitfalls, .openQuestions, .sources, .log:
            // Decision / Rule — Soft Warm Apricot
            return isDark
                ? BDMTagPillStyle(bg: Color(hex: 0x352B20), fg: Color(hex: 0xDEB07A), nsFg: NSColor(hex: 0xDEB07A))
                : BDMTagPillStyle(bg: Color(hex: 0xF5EDE2), fg: Color(hex: 0x8A5A2B), nsFg: NSColor(hex: 0x8A5A2B))
        case .media, .gallery:
            // Multimedia — Soft Dusty-Lavender
            return isDark
                ? BDMTagPillStyle(bg: Color(hex: 0x2D2537), fg: Color(hex: 0xBFA3DB), nsFg: NSColor(hex: 0xBFA3DB))
                : BDMTagPillStyle(bg: Color(hex: 0xEFEAF5), fg: Color(hex: 0x664E7E), nsFg: NSColor(hex: 0x664E7E))
        }
    }

    // MARK: - Built-in Themes

    /// 1. 暖纸浅绿 (Default — Warm Cream + Fresh Light Sage-Mint Green)
    static let editorialLightGreen = BDMTheme(
        id: .editorialLightGreen,
        colorScheme: .light,
        sidebarBg: Color(hex: 0xF4F1E8),
        paperBg: Color(hex: 0xF7F5EE),
        cardBg: Color(hex: 0xFCFBF7),
        panelBg: Color(hex: 0xF4F1E8),
        statusBarBg: Color(hex: 0xF4F1E8),
        inputBg: Color.white,
        hairline: Color(hex: 0xE8E4DA),
        activePill: Color(hex: 0xEAE7DE),
        hoverPill: Color(hex: 0xEFECE3),
        accent: Color(hex: 0x47A882),
        accentHover: Color(hex: 0x3B9672),
        accentSoft: Color(hex: 0xE6F5EE),
        accentText: Color(hex: 0x2F8564),
        accentBorder: Color(hex: 0xBFE5D4),
        spinePalette: [
            Color(hex: 0x47A882),
            Color(hex: 0xCE776B),
            Color(hex: 0xC6934B),
            Color(hex: 0x5A84A2)
        ],
        tagColor: Color(hex: 0x2F8564),
        keyColor: Color(hex: 0x9A5B13),
        bodyInk: Color(hex: 0x1F2421),
        titleInk: Color(hex: 0x1F2421),
        mutedText: Color(hex: 0x7A7D78),
        secondaryText: Color(hex: 0x4E544F),
        disciplineBg: Color(hex: 0xEFECE2),
        inlineCodeBg: Color(hex: 0xECEAE3),
        focusedEditBg: Color(hex: 0xECE8DC),
        diffTintBg: Color(hex: 0xFDF1F1),
        diffAccent: Color(hex: 0xDF8A90),
        deletedTintBg: Color(hex: 0xFBE9E9),
        deletedAccent: Color(hex: 0xCF6A71),
        reviewBadgeBg: Color(hex: 0xFDF1F1),
        reviewBadgeText: Color(hex: 0xB8565E),
        nsPaperBg: NSColor(hex: 0xF7F5EE),
        nsTagColor: NSColor(hex: 0x2F8564),
        nsKeyColor: NSColor(hex: 0x9A5B13),
        nsBodyInk: NSColor(hex: 0x1F2421),
        nsTitleInk: NSColor(hex: 0x1F2421),
        nsMutedText: NSColor(hex: 0x7A7D78),
        nsCodeBg: NSColor(hex: 0xEFECE2)
    )

    /// 2. 经典暖白 (Classic Warm Paper — Crisp Ivory + Warm Slate & Amber)
    static let classicPaper = BDMTheme(
        id: .classicPaper,
        colorScheme: .light,
        sidebarBg: Color(hex: 0xF6F6F4),
        paperBg: Color(hex: 0xFCFCFA),
        cardBg: Color(hex: 0xFFFFFF),
        panelBg: Color(hex: 0xF6F6F4),
        statusBarBg: Color(hex: 0xF6F6F4),
        inputBg: Color.white,
        hairline: Color(hex: 0xE6E6E2),
        activePill: Color(hex: 0xECECE8),
        hoverPill: Color(hex: 0xF1F1EE),
        accent: Color(hex: 0x3A6EA5),
        accentHover: Color(hex: 0x2F5C8C),
        accentSoft: Color(hex: 0xEAF1F8),
        accentText: Color(hex: 0x2B5B8E),
        accentBorder: Color(hex: 0xC6D9EC),
        spinePalette: [
            Color(hex: 0x3A6EA5),
            Color(hex: 0x9A5B13),
            Color(hex: 0x5B7B6A),
            Color(hex: 0x8A5A7B)
        ],
        tagColor: Color(hex: 0x2B5B8E),
        keyColor: Color(hex: 0x9A5B13),
        bodyInk: Color(hex: 0x222220),
        titleInk: Color(hex: 0x181816),
        mutedText: Color(hex: 0x787873),
        secondaryText: Color(hex: 0x4F4F4B),
        disciplineBg: Color(hex: 0xF3F3EE),
        inlineCodeBg: Color(hex: 0xEFEFEA),
        focusedEditBg: Color(hex: 0xEFEFEA),
        diffTintBg: Color(hex: 0xFDF2F2),
        diffAccent: Color(hex: 0xDF8A90),
        deletedTintBg: Color(hex: 0xFBE9E9),
        deletedAccent: Color(hex: 0xCF6A71),
        reviewBadgeBg: Color(hex: 0xFDF2F2),
        reviewBadgeText: Color(hex: 0xB8565E),
        nsPaperBg: NSColor(hex: 0xFCFCFA),
        nsTagColor: NSColor(hex: 0x2B5B8E),
        nsKeyColor: NSColor(hex: 0x9A5B13),
        nsBodyInk: NSColor(hex: 0x222220),
        nsTitleInk: NSColor(hex: 0x181816),
        nsMutedText: NSColor(hex: 0x787873),
        nsCodeBg: NSColor(hex: 0xF3F3EE)
    )

    /// 3. 深邃夜墨 (Midnight Ink — Calm Dark Charcoal + Luminous Mint Green)
    static let midnightInk = BDMTheme(
        id: .midnightInk,
        colorScheme: .dark,
        sidebarBg: Color(hex: 0x171A1C),
        paperBg: Color(hex: 0x1C2023),
        cardBg: Color(hex: 0x23282C),
        panelBg: Color(hex: 0x171A1C),
        statusBarBg: Color(hex: 0x15181A),
        inputBg: Color(hex: 0x252B30),
        hairline: Color(hex: 0x2E3439),
        activePill: Color(hex: 0x262C31),
        hoverPill: Color(hex: 0x22272B),
        accent: Color(hex: 0x5EC29A),
        accentHover: Color(hex: 0x4FB089),
        accentSoft: Color(hex: 0x1F352E),
        accentText: Color(hex: 0x7AD5B1),
        accentBorder: Color(hex: 0x2D4F43),
        spinePalette: [
            Color(hex: 0x5EC29A),
            Color(hex: 0xD9877C),
            Color(hex: 0xD4A65E),
            Color(hex: 0x73A1C4)
        ],
        tagColor: Color(hex: 0x7AD5B1),
        keyColor: Color(hex: 0xE2AE67),
        bodyInk: Color(hex: 0xDFE4E8),
        titleInk: Color(hex: 0xF3F6F8),
        mutedText: Color(hex: 0x8D969E),
        secondaryText: Color(hex: 0xB8C1C9),
        disciplineBg: Color(hex: 0x242A2E),
        inlineCodeBg: Color(hex: 0x2A3136),
        focusedEditBg: Color(hex: 0x272D32),
        diffTintBg: Color(hex: 0x332225),
        diffAccent: Color(hex: 0xE0848C),
        deletedTintBg: Color(hex: 0x3A2124),
        deletedAccent: Color(hex: 0xE0737B),
        reviewBadgeBg: Color(hex: 0x382327),
        reviewBadgeText: Color(hex: 0xF0A0A7),
        nsPaperBg: NSColor(hex: 0x1C2023),
        nsTagColor: NSColor(hex: 0x7AD5B1),
        nsKeyColor: NSColor(hex: 0xE2AE67),
        nsBodyInk: NSColor(hex: 0xDFE4E8),
        nsTitleInk: NSColor(hex: 0xF3F6F8),
        nsMutedText: NSColor(hex: 0x8D969E),
        nsCodeBg: NSColor(hex: 0x242A2E)
    )

    /// 4. 杂志刊物 (Print Magazine Editorial — Warm Desk Backdrop + Ivory Book Sheets + Slate Indigo Accent)
    static let editorialMagazine = BDMTheme(
        id: .editorialMagazine,
        colorScheme: .light,
        sidebarBg: Color(hex: 0xF4F2ED),
        paperBg: Color(hex: 0xF0EEE9),
        cardBg: Color(hex: 0xFCFBF8),
        panelBg: Color(hex: 0xF4F2ED),
        statusBarBg: Color(hex: 0xF4F2ED),
        inputBg: Color.white,
        hairline: Color(hex: 0xE2DED6),
        activePill: Color(hex: 0xE8E5DC),
        hoverPill: Color(hex: 0xEEECE4),
        accent: Color(hex: 0x2C4470),
        accentHover: Color(hex: 0x22365B),
        accentSoft: Color(hex: 0xEAEEF6),
        accentText: Color(hex: 0x2C4470),
        accentBorder: Color(hex: 0xD2DCEB),
        spinePalette: [
            Color(hex: 0x2C4470),
            Color(hex: 0x8A5A44),
            Color(hex: 0x4A6B5D),
            Color(hex: 0x6E5B7B)
        ],
        tagColor: Color(hex: 0x2C4470),
        keyColor: Color(hex: 0x8A5A44),
        bodyInk: Color(hex: 0x1E1E1C),
        titleInk: Color(hex: 0x1E1E1C),
        mutedText: Color(hex: 0x7A7974),
        secondaryText: Color(hex: 0x3D3D3A),
        disciplineBg: Color(hex: 0xEAEEF6),
        inlineCodeBg: Color(hex: 0xEFECE5),
        focusedEditBg: Color(hex: 0xECE9E1),
        diffTintBg: Color(hex: 0xFDF1F1),
        diffAccent: Color(hex: 0xDF8A90),
        deletedTintBg: Color(hex: 0xFBE9E9),
        deletedAccent: Color(hex: 0xCF6A71),
        reviewBadgeBg: Color(hex: 0xFDF1F1),
        reviewBadgeText: Color(hex: 0xB8565E),
        nsPaperBg: NSColor(hex: 0xFCFBF8),
        nsTagColor: NSColor(hex: 0x2C4470),
        nsKeyColor: NSColor(hex: 0x8A5A44),
        nsBodyInk: NSColor(hex: 0x1E1E1C),
        nsTitleInk: NSColor(hex: 0x1E1E1C),
        nsMutedText: NSColor(hex: 0x7A7974),
        nsCodeBg: NSColor(hex: 0xEAEEF6)
    )
}

// MARK: - SwiftUI Environment Key

private struct BDMThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue: BDMTheme = .editorialLightGreen
}

extension EnvironmentValues {
    var bdmTheme: BDMTheme {
        get { self[BDMThemeEnvironmentKey.self] }
        set { self[BDMThemeEnvironmentKey.self] = newValue }
    }
}
