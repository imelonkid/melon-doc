import Foundation

/// Serializes `BDMDocument` and `BDMBlock` structures back to canonical zero-indentation UTF-8 text.
public enum BDMSerializer {
    /// Serializes a full `BDMDocument` to canonical BDM + Markdown text.
    public static func serialize(_ document: BDMDocument) -> String {
        serialize(blocks: document.blocks)
    }

    /// Serializes an ordered array of blocks separated by `\n\n` with a trailing `\n`.
    public static func serialize(blocks: [BDMBlock]) -> String {
        guard !blocks.isEmpty else { return "" }
        let rendered = blocks.map { serialize(block: $0) }
        return rendered.joined(separator: "\n\n") + "\n"
    }

    /// Serializes a single `BDMBlock`.
    public static func serialize(block: BDMBlock) -> String {
        if block.isMarkdown {
            return block.content
        }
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
