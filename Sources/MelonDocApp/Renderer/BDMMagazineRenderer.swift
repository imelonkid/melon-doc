import AppKit
import MelonDocCore
import SwiftUI

/// Print / Magazine-grade editorial renderer for the `杂志刊物` (`BDMThemeID.editorialMagazine`) theme.
/// Renders pure theme-agnostic BDM v1.1 AST blocks as crisp ivory magazine spreads on a warm desk backdrop.
struct BDMMagazineDocumentView: View {
    let doc: BDMDocument
    let entries: [BlockDiffEntry]
    let workspaceRootURL: URL?
    let onPreviewFile: (URL) -> Void
    let onAccept: (String) -> Void
    let onRevert: (String) -> Void

    @Environment(\.bdmTheme) private var theme
    @State private var spreadIndex: Int = 0

    private struct MagazinePage: Identifiable {
        let id: Int
        let heroEntry: BlockDiffEntry?
        let columnsEntry: BlockDiffEntry?
        let trailingDisciplineEntry: BlockDiffEntry?
        let extraEntries: [BlockDiffEntry]
    }

    var body: some View {
        let pages = buildPages()
        let spreads = stride(from: 0, to: pages.count, by: 2).map { start in
            Array(pages[start..<min(start + 2, pages.count)])
        }
        let safeSpreadIdx = min(max(0, spreadIndex), max(0, spreads.count - 1))

        ZStack {
            theme.paperBg.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 14) {
                    if !spreads.isEmpty {
                        let currentPages = spreads[safeSpreadIdx]
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(currentPages) { page in
                                magazineSheet(page: page)
                                    .frame(maxWidth: .infinity, alignment: .top)
                            }
                        }
                        .frame(maxWidth: currentPages.count == 2 ? 1140 : 660)
                        .padding(.horizontal, 22)
                        .padding(.top, 16)
                        .padding(.bottom, 20)
                    }

                    if spreads.count > 1 {
                        HStack(spacing: 12) {
                            Button {
                                spreadIndex = max(0, safeSpreadIdx - 1)
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(safeSpreadIdx > 0 ? theme.titleInk : theme.mutedText.opacity(0.4))
                            }
                            .buttonStyle(.plain)
                            .disabled(safeSpreadIdx == 0)

                            Text("跨页 \(safeSpreadIdx + 1) / \(spreads.count)")
                                .font(.system(size: 11, design: .serif))
                                .foregroundStyle(theme.mutedText)

                            Button {
                                spreadIndex = min(spreads.count - 1, safeSpreadIdx + 1)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(safeSpreadIdx < spreads.count - 1 ? theme.titleInk : theme.mutedText.opacity(0.4))
                            }
                            .buttonStyle(.plain)
                            .disabled(safeSpreadIdx >= spreads.count - 1)
                        }
                        .padding(.bottom, 14)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            // Floating circular editorial page-flip buttons (matching print reader feel)
            if spreads.count > 1 {
                HStack {
                    if safeSpreadIdx > 0 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                spreadIndex = max(0, safeSpreadIdx - 1)
                            }
                        } label: {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(Color(hex: 0x2B2B28).opacity(0.85)))
                                .shadow(color: Color.black.opacity(0.18), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 14)
                    }

                    Spacer()

                    if safeSpreadIdx < spreads.count - 1 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                spreadIndex = min(spreads.count - 1, safeSpreadIdx + 1)
                            }
                        } label: {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(Color(hex: 0x2B2B28).opacity(0.85)))
                                .shadow(color: Color.black.opacity(0.18), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 14)
                    }
                }
            }
        }
    }

    // MARK: - Pagination Builder (Pure AST -> Magazine Pages)

    private func buildPages() -> [MagazinePage] {
        let contentEntries = entries.filter { $0.kind != .meta }
        var pages: [MagazinePage] = []
        var i = 0

        while i < contentEntries.count {
            let current = contentEntries[i]
            let block = current.currentBlock ?? current.baselineBlock

            // Cover / Opening Page: Hero Masthead + first Columns spread (+ optional trailing Discipline)
            if current.kind == .layout, block?.layout?.type == .hero {
                var colsEntry: BlockDiffEntry? = nil
                var discEntry: BlockDiffEntry? = nil
                i += 1
                if i < contentEntries.count,
                   contentEntries[i].kind == .layout,
                   (contentEntries[i].currentBlock ?? contentEntries[i].baselineBlock)?.layout?.type == .columns
                {
                    colsEntry = contentEntries[i]
                    i += 1
                    if i < contentEntries.count, contentEntries[i].kind == .discipline {
                        discEntry = contentEntries[i]
                        i += 1
                    }
                }
                pages.append(MagazinePage(
                    id: pages.count,
                    heroEntry: current,
                    columnsEntry: colsEntry,
                    trailingDisciplineEntry: discEntry,
                    extraEntries: []
                ))
                continue
            }

            // Dedicated 2-Column Editorial Page
            if current.kind == .layout, block?.layout?.type == .columns {
                var discEntry: BlockDiffEntry? = nil
                i += 1
                if i < contentEntries.count, contentEntries[i].kind == .discipline {
                    discEntry = contentEntries[i]
                    i += 1
                }
                pages.append(MagazinePage(
                    id: pages.count,
                    heroEntry: nil,
                    columnsEntry: current,
                    trailingDisciplineEntry: discEntry,
                    extraEntries: []
                ))
                continue
            }

            // Collect remaining standard blocks into a clean editorial sheet
            var extras: [BlockDiffEntry] = []
            while i < contentEntries.count {
                let next = contentEntries[i]
                let nextBlock = next.currentBlock ?? next.baselineBlock
                if next.kind == .layout,
                   (nextBlock?.layout?.type == .hero || nextBlock?.layout?.type == .columns)
                {
                    break
                }
                extras.append(next)
                i += 1
            }
            pages.append(MagazinePage(
                id: pages.count,
                heroEntry: nil,
                columnsEntry: nil,
                trailingDisciplineEntry: nil,
                extraEntries: extras
            ))
        }

        if pages.isEmpty {
            pages.append(MagazinePage(id: 0, heroEntry: nil, columnsEntry: nil, trailingDisciplineEntry: nil, extraEntries: contentEntries))
        }
        return pages
    }

    // MARK: - Single Magazine Ivory Page Sheet

    private func magazineSheet(page: MagazinePage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Running Header
            VStack(spacing: 7) {
                Text(doc.title)
                    .font(songtiFont(size: 10))
                    .foregroundStyle(theme.mutedText)
                    .lineLimit(1)
                Rectangle()
                    .fill(Color(hex: 0x9C9A94).opacity(0.55))
                    .frame(height: 0.75)
            }
            .padding(.bottom, page.heroEntry != nil ? 22 : 16)

            // Centered Masthead (if Page 1 has Hero)
            if let heroEntry = page.heroEntry, let heroSpec = (heroEntry.currentBlock ?? heroEntry.baselineBlock)?.layout {
                MagazineDiffWrapper(entry: heroEntry, onAccept: onAccept, onRevert: onRevert) {
                    mastheadView(spec: heroSpec)
                }
                .padding(.bottom, 18)

                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 0.8)
                    .padding(.bottom, 18)
            }

            // 2-Column Editorial Spread with crisp Vertical Hairline Divider
            if let colsEntry = page.columnsEntry, let colsSpec = (colsEntry.currentBlock ?? colsEntry.baselineBlock)?.layout {
                MagazineDiffWrapper(entry: colsEntry, onAccept: onAccept, onRevert: onRevert) {
                    twoColumnSpreadView(
                        sections: colsSpec.sections,
                        trailingDiscipline: page.trailingDisciplineEntry
                    )
                }
            }

            // Any extra non-column blocks (media, gallery, timeline, ADR, markdown)
            if !page.extraEntries.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(page.extraEntries) { entry in
                        MagazineDiffWrapper(entry: entry, onAccept: onAccept, onRevert: onRevert) {
                            magazineExtraBlock(entry: entry)
                        }
                    }
                }
            }

            Spacer(minLength: 10)
        }
        .padding(.horizontal, 26)
        .padding(.top, 20)
        .padding(.bottom, 26)
        .frame(minHeight: 620, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.cardBg)
                .shadow(color: Color.black.opacity(0.075), radius: 10, y: 3)
        )
    }

    // MARK: - Centered Print Masthead

    private func mastheadView(spec: BDMLayoutSpec) -> some View {
        VStack(spacing: 4) {
            if let eyebrow = spec.eyebrow, !eyebrow.isEmpty {
                Text(eyebrow.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(theme.accentText)
                    .padding(.bottom, 2)
            }

            if let title = spec.title, !title.isEmpty {
                Text(title)
                    .font(songtiFont(size: 27, weight: .medium))
                    .foregroundStyle(theme.titleInk)
                    .multilineTextAlignment(.center)
            }

            if let accent = spec.accent, !accent.isEmpty {
                Text(accent)
                    .font(.custom("Georgia-Italic", size: 35))
                    .foregroundStyle(theme.accentText)
                    .padding(.vertical, -2)
            }

            if let after = spec.titleAfter, !after.isEmpty {
                Text(after)
                    .font(songtiFont(size: 26, weight: .medium))
                    .foregroundStyle(theme.titleInk)
                    .multilineTextAlignment(.center)
            }

            if let subtitle = spec.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(songtiFont(size: 11.5).italic())
                    .foregroundStyle(theme.mutedText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 5)
            }
        }
        .frame(maxWidth: .infinity)
        .textSelection(.enabled)
    }

    // MARK: - 2-Column Editorial Spread + Vertical Hairline

    private func twoColumnSpreadView(
        sections: [BDMLayoutSection],
        trailingDiscipline: BlockDiffEntry?
    ) -> some View {
        let leftSection = sections.first
        let rightSection = sections.count > 1 ? sections[1] : nil

        return HStack(alignment: .top, spacing: 18) {
            if let left = leftSection {
                magazineColumn(section: left)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }

            if rightSection != nil {
                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 0.85)
                    .frame(maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 16) {
                    if let right = rightSection {
                        magazineColumn(section: right)
                    }
                    if let discEntry = trailingDiscipline,
                       let discBlock = discEntry.currentBlock ?? discEntry.baselineBlock
                    {
                        MagazineDiffWrapper(entry: discEntry, onAccept: onAccept, onRevert: onRevert) {
                            magazineRuleCallout(block: discBlock)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func magazineColumn(section: BDMLayoutSection) -> some View {
        let paragraphs = splitParagraphs(section.body)

        return VStack(alignment: .leading, spacing: 10) {
            if let badge = section.badge, !badge.isEmpty {
                Text(badge.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(theme.accentText.opacity(0.85))
            }

            if let title = section.title, !title.isEmpty {
                Text(title)
                    .font(songtiFont(size: 17.5, weight: .semibold))
                    .foregroundStyle(theme.titleInk)
                    .lineSpacing(3)
                    .padding(.bottom, 2)
                    .textSelection(.enabled)
            }

            if let mediaSrc = section.mediaSrc, !mediaSrc.isEmpty {
                // Lead paragraph -> inline figure with italic caption -> remaining paragraphs
                if let firstPara = paragraphs.first {
                    magazineParagraph(firstPara, dropcap: section.dropcap)
                }

                magazineInlineFigure(src: mediaSrc, caption: section.mediaCaption)
                    .padding(.vertical, 4)

                ForEach(Array(paragraphs.dropFirst().enumerated()), id: \.offset) { _, para in
                    magazineParagraph(para, dropcap: false)
                }
            } else {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { idx, para in
                    magazineParagraph(para, dropcap: section.dropcap && idx == 0)
                }
            }
        }
    }

    // MARK: - True Drop Cap (首字下沉) & Serif Book Paragraph

    @ViewBuilder
    private func magazineParagraph(_ text: String, dropcap: Bool) -> some View {
        if dropcap, let firstChar = text.first, text.count > 12 {
            let rest = String(text.dropFirst())
            // Put first ~18 chars beside the large 42pt drop cap (clean 2 lines), rest seamlessly below
            let splitCount = min(rest.count, 18)
            let splitIdx = rest.index(rest.startIndex, offsetBy: splitCount)
            let besideText = String(rest[..<splitIdx])
            let belowText = String(rest[splitIdx...])

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 7) {
                    Text(String(firstChar))
                        .font(songtiFont(size: 40, weight: .regular))
                        .foregroundStyle(theme.titleInk)
                        .lineLimit(1)
                        .padding(.top, -5)
                        .padding(.bottom, -5)

                    Text(magazineInlineAttributed(besideText))
                        .font(songtiFont(size: 12.5))
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(5.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !belowText.isEmpty {
                    Text(magazineInlineAttributed(belowText))
                        .font(songtiFont(size: 12.5))
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(5.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .textSelection(.enabled)
        } else {
            Text(magazineInlineAttributed(text))
                .font(songtiFont(size: 12.5))
                .foregroundStyle(theme.bodyInk)
                .lineSpacing(5.5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    // MARK: - Inline Publication Diagram Figure

    private func magazineInlineFigure(src: String, caption: String?) -> some View {
        let url = resolveWorkspaceMediaURL(src: src, workspaceRootURL: workspaceRootURL)
        return VStack(alignment: .center, spacing: 5) {
            if let url, let nsImage = WorkspaceImageCache.shared.image(for: url) {
                Button {
                    onPreviewFile(url)
                } label: {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("点击使用 QuickLook 放大查看图表")
            }

            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(songtiFont(size: 10).italic())
                    .foregroundStyle(theme.mutedText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2.5)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Cool-Indigo Rule Callout Box (`法则 · RULE`)

    private func magazineRuleCallout(block: BDMBlock) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text((block.disciplineLabel ?? "法则 · RULE").uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(theme.accentText)

            Text(magazineInlineAttributed(block.disciplineBody))
                .font(songtiFont(size: 12).italic())
                .foregroundStyle(Color(hex: 0x263144))
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(theme.accentSoft)
        )
    }

    // MARK: - Fallback for Extra Blocks (media, gallery, layout, discipline, markdown, etc.)

    @ViewBuilder
    private func magazineExtraBlock(entry: BlockDiffEntry) -> some View {
        if let block = entry.currentBlock ?? entry.baselineBlock {
            switch block.kind {
            case .discipline:
                magazineRuleCallout(block: block)
            case .media:
                if let media = block.media {
                    BDMMediaBlockView(item: media, workspaceRootURL: workspaceRootURL, onPreviewFile: onPreviewFile)
                }
            case .gallery:
                if let gallery = block.gallery {
                    BDMGalleryBlockView(spec: gallery, workspaceRootURL: workspaceRootURL, onPreviewFile: onPreviewFile)
                }
            case .layout:
                if let layout = block.layout {
                    BDMLayoutBlockView(spec: layout, workspaceRootURL: workspaceRootURL, onPreviewFile: onPreviewFile)
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    if block.isBDM {
                        Text(block.kind.displayName)
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(1.2)
                            .foregroundStyle(theme.accentText)
                    }
                    Text(magazineInlineAttributed(block.content))
                        .font(songtiFont(size: 12.5))
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(5.5)
                        .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - Helpers

    private func songtiFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font.custom("Songti SC", size: size).weight(weight)
    }

    private func splitParagraphs(_ text: String) -> [String] {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func magazineInlineAttributed(_ raw: String) -> AttributedString {
        if let parsed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return parsed
        }
        return AttributedString(raw)
    }
}

// MARK: - Pale-Pink Hover Diff Wrapper for Magazine Blocks

private struct MagazineDiffWrapper<Content: View>: View {
    let entry: BlockDiffEntry
    let onAccept: (String) -> Void
    let onRevert: (String) -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.bdmTheme) private var theme
    @State private var isHovering: Bool = false

    var body: some View {
        if entry.hasChanges {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(theme.diffAccent)
                    .frame(width: 3)
                content()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(theme.diffTintBg)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isHovering {
                    HStack(spacing: 6) {
                        Text("Agent 刚更新")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.mutedText)
                        Button("接受") { onAccept(entry.blockID) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(RoundedRectangle(cornerRadius: 5).fill(theme.accent))
                        Button("还原") { onRevert(entry.blockID) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.diffTintBg.opacity(0.96)))
                    .padding(6)
                }
            }
            .onHover { isHovering = $0 }
        } else {
            content()
        }
    }
}
