import Foundation

/// Serializes `BDMDocument` and `BDMBlock` structures back to canonical zero-indentation UTF-8 text.
/// Supports BDM v2.0 header-only `@block` syntax (primary) and lossless round-trip for legacy v1 `<tag>...</>`.
public enum BDMSerializer {
    /// Serializes a full `BDMDocument` to canonical BDM + Markdown text.
    public static func serialize(_ document: BDMDocument) -> String {
        serialize(blocks: document.blocks)
    }

    /// Serializes an ordered array of blocks separated by `\n\n` with a trailing `\n`.
    public static func serialize(blocks: [BDMBlock]) -> String {
        guard !blocks.isEmpty else { return "" }
        var rendered: [String] = []
        rendered.reserveCapacity(blocks.count)
        var seenV2Block = false

        for block in blocks {
            if block.isMarkdown {
                if block.tag == "md" || seenV2Block {
                    rendered.append(block.content.isEmpty ? "@md" : "@md\n\(block.content)")
                } else {
                    rendered.append(block.content)
                }
            } else {
                if block.syntaxVersion == .v2 {
                    seenV2Block = true
                }
                rendered.append(serialize(block: block))
            }
        }
        return rendered.joined(separator: "\n\n") + "\n"
    }

    /// Serializes a single `BDMBlock`.
    public static func serialize(block: BDMBlock) -> String {
        if block.isMarkdown {
            if block.tag == "md" {
                return block.content.isEmpty ? "@md" : "@md\n\(block.content)"
            }
            return block.content
        }

        switch block.syntaxVersion {
        case .v2:
            let header: String
            if let arg = block.headerArg, !arg.isEmpty {
                header = "@\(block.tag) \(arg)"
            } else {
                header = "@\(block.tag)"
            }
            if block.content.isEmpty {
                return header
            }
            return "\(header)\n\(block.content)"

        case .v1:
            if block.isUnclosed {
                if block.content.isEmpty {
                    return "<\(block.tag)>"
                }
                return "<\(block.tag)>\n\(block.content)"
            }
            if block.content.isEmpty {
                return "<\(block.tag)>\n</>"
            }
            return "<\(block.tag)>\n\(block.content)\n</>"
        }
    }
}
