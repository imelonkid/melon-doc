import Foundation

/// Parsed CLI command and options for `melon-doc`.
public enum CLICommand: Equatable, Sendable {
    case help
    case version
    case list(prefix: String?, tag: String?)
    case search(query: String, tag: String?, limit: Int)
    case readBlocks(relativePath: String, blockIDs: [String], tags: [String])
    case updateBlock(
        relativePath: String,
        blockID: String,
        content: String?,
        readFromStdin: Bool,
        tag: String?,
        expectedDocHash: String?
    )
    case appendBlock(
        relativePath: String,
        tag: String,
        content: String?,
        readFromStdin: Bool,
        afterBlockID: String?,
        expectedDocHash: String?
    )
    case deleteBlock(
        relativePath: String,
        blockID: String,
        expectedDocHash: String?
    )
    case diff(relativePath: String?)
    case mcp
}

/// Top-level parsed CLI invocation.
public struct CLIInvocation: Equatable, Sendable {
    public let workspacePath: String
    public let jsonOutput: Bool
    public let command: CLICommand

    public init(workspacePath: String, jsonOutput: Bool, command: CLICommand) {
        self.workspacePath = workspacePath
        self.jsonOutput = jsonOutput
        self.command = command
    }
}

/// Errors produced when parsing CLI arguments.
public enum CLIParseError: Error, LocalizedError, Equatable, Sendable {
    case missingValue(flag: String)
    case unknownFlag(String)
    case unknownCommand(String)
    case missingArgument(String)
    case invalidValue(flag: String, value: String)

    public var errorDescription: String? {
        switch self {
        case .missingValue(let flag):
            return "Missing value for flag \(flag)"
        case .unknownFlag(let flag):
            return "Unknown flag: \(flag)"
        case .unknownCommand(let cmd):
            return "Unknown command: \(cmd)"
        case .missingArgument(let desc):
            return "Missing required argument: \(desc)"
        case .invalidValue(let flag, let value):
            return "Invalid value '\(value)' for flag \(flag)"
        }
    }
}

/// Zero-dependency argument parser for `melon-doc`.
public enum CLIParser {
    public static let versionString = "0.1.0"

    public static let usageText = """
    melon-doc — Local AI-native BDM v2.0 (@block) + Markdown knowledge base CLI & MCP server

    USAGE:
      melon-doc <command> [arguments] [options]

    BDM v2.0 SYNTAX:
      Header-only `@<tag> [arg]` blocks with zero closing `</>` tags (ends at next `@<tag>` or EOF):
      @meta, @specs, @io, @hero, @columns <2|3>, @split [ratio], @cards [2|3], @timeline,
      @summary, @md, @decision [title], @rule [label], @pitfalls, @open_questions, @sources,
      @log, @media <src>, @gallery [2|3], and custom @<tag>. Legacy v1 `<tag>...</>` is read-compatible.

    COMMANDS:
      list                           List documents with block counts and pending diff counts
      search <query>                 Full-text search across workspace blocks (SQLite FTS5)
      read-blocks <rel-path>         List all BDM v2.0 / Markdown blocks with IDs, tags, and content
      update-block <rel-path>        Atomically update one block (keeps baseline intact for diff review)
      append-block <rel-path>        Atomically append or insert a new BDM v2.0 @block (zero `</>`)
      delete-block <rel-path>        Atomically delete one block
      diff [rel-path]                Show pending block-level diffs (for one doc or entire workspace)
      mcp                            Start MCP (Model Context Protocol) JSON-RPC 2.0 server over stdio

    GLOBAL OPTIONS:
      --workspace, --space, -w <dir> Workspace root directory (default: current directory)
      --json                         Output structured JSON
      -h, --help                     Show this help message
      -v, --version                  Show version

    COMMAND OPTIONS:
      list:         --prefix <dir> --tag <tag>
      search:       --tag <tag> --limit <n>
      read-blocks:  --block <id> (repeatable) --tag <tag> (repeatable)
      update-block: --block <id> (--content <text> | --stdin) [--tag <tag>] [--expected-hash <hash>]
      append-block: --tag <tag> (--content <text> | --stdin) [--after <block-id>] [--expected-hash <hash>]
      delete-block: --block <id> [--expected-hash <hash>]
    """

    public static func parse(
        _ args: [String],
        currentDirectory: String = FileManager.default.currentDirectoryPath
    ) throws -> CLIInvocation {
        if args.isEmpty {
            return CLIInvocation(workspacePath: currentDirectory, jsonOutput: false, command: .help)
        }

        var workspacePath = currentDirectory
        var jsonOutput = false

        // First pass: extract global flags anywhere in args, leaving subcommand + subcommand args/flags.
        var remaining: [String] = []
        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--" {
                remaining.append(contentsOf: args[(i + 1)...])
                break
            }
            if arg == "--workspace" || arg == "--space" || arg == "-w" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                workspacePath = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--workspace=") {
                workspacePath = String(arg.dropFirst("--workspace=".count))
                i += 1
            } else if arg.hasPrefix("--space=") {
                workspacePath = String(arg.dropFirst("--space=".count))
                i += 1
            } else if arg == "--json" {
                jsonOutput = true
                i += 1
            } else if arg == "-h" || arg == "--help" {
                return CLIInvocation(workspacePath: workspacePath, jsonOutput: jsonOutput, command: .help)
            } else if arg == "-v" || arg == "--version" {
                return CLIInvocation(workspacePath: workspacePath, jsonOutput: jsonOutput, command: .version)
            } else {
                remaining.append(arg)
                i += 1
            }
        }

        guard let subcommand = remaining.first else {
            return CLIInvocation(workspacePath: workspacePath, jsonOutput: jsonOutput, command: .help)
        }

        let subArgs = Array(remaining.dropFirst())
        let command: CLICommand

        switch subcommand {
        case "help":
            command = .help
        case "version":
            command = .version
        case "list":
            command = try parseList(subArgs)
        case "search":
            command = try parseSearch(subArgs)
        case "read-blocks", "read":
            command = try parseReadBlocks(subArgs)
        case "update-block", "update":
            command = try parseUpdateBlock(subArgs)
        case "append-block", "append":
            command = try parseAppendBlock(subArgs)
        case "delete-block", "delete":
            command = try parseDeleteBlock(subArgs)
        case "diff":
            command = try parseDiff(subArgs)
        case "mcp":
            if let unexpected = subArgs.first {
                throw CLIParseError.unknownFlag(unexpected)
            }
            command = .mcp
        default:
            throw CLIParseError.unknownCommand(subcommand)
        }

        return CLIInvocation(workspacePath: workspacePath, jsonOutput: jsonOutput, command: command)
    }

    // MARK: - Subcommand Parsers

    private static func parseList(_ args: [String]) throws -> CLICommand {
        var prefix: String?
        var tag: String?
        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--prefix" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                prefix = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--prefix=") {
                prefix = String(arg.dropFirst("--prefix=".count))
                i += 1
            } else if arg == "--tag" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                tag = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--tag=") {
                tag = String(arg.dropFirst("--tag=".count))
                i += 1
            } else {
                throw CLIParseError.unknownFlag(arg)
            }
        }
        return .list(prefix: prefix, tag: tag)
    }

    private static func parseSearch(_ args: [String]) throws -> CLICommand {
        var positionals: [String] = []
        var tag: String?
        var limit = 20
        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--tag" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                tag = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--tag=") {
                tag = String(arg.dropFirst("--tag=".count))
                i += 1
            } else if arg == "--limit" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                guard let parsed = Int(args[i + 1]), parsed > 0 else {
                    throw CLIParseError.invalidValue(flag: arg, value: args[i + 1])
                }
                limit = parsed
                i += 2
            } else if arg.hasPrefix("--limit=") {
                let raw = String(arg.dropFirst("--limit=".count))
                guard let parsed = Int(raw), parsed > 0 else {
                    throw CLIParseError.invalidValue(flag: "--limit", value: raw)
                }
                limit = parsed
                i += 1
            } else if arg.hasPrefix("-") {
                throw CLIParseError.unknownFlag(arg)
            } else {
                positionals.append(arg)
                i += 1
            }
        }
        let query = positionals.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            throw CLIParseError.missingArgument("<query>")
        }
        return .search(query: query, tag: tag, limit: limit)
    }

    private static func parseReadBlocks(_ args: [String]) throws -> CLICommand {
        var positionals: [String] = []
        var blockIDs: [String] = []
        var tags: [String] = []
        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--block" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                blockIDs.append(args[i + 1])
                i += 2
            } else if arg.hasPrefix("--block=") {
                blockIDs.append(String(arg.dropFirst("--block=".count)))
                i += 1
            } else if arg == "--tag" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                tags.append(args[i + 1])
                i += 2
            } else if arg.hasPrefix("--tag=") {
                tags.append(String(arg.dropFirst("--tag=".count)))
                i += 1
            } else if arg.hasPrefix("-") {
                throw CLIParseError.unknownFlag(arg)
            } else {
                positionals.append(arg)
                i += 1
            }
        }
        guard let relPath = positionals.first, !relPath.isEmpty else {
            throw CLIParseError.missingArgument("<rel-path>")
        }
        return .readBlocks(relativePath: relPath, blockIDs: blockIDs, tags: tags)
    }

    private static func parseUpdateBlock(_ args: [String]) throws -> CLICommand {
        var positionals: [String] = []
        var blockID: String?
        var content: String?
        var readFromStdin = false
        var tag: String?
        var expectedDocHash: String?

        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--block" || arg == "--block-id" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                blockID = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--block=") {
                blockID = String(arg.dropFirst("--block=".count))
                i += 1
            } else if arg.hasPrefix("--block-id=") {
                blockID = String(arg.dropFirst("--block-id=".count))
                i += 1
            } else if arg == "--content" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                content = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--content=") {
                content = String(arg.dropFirst("--content=".count))
                i += 1
            } else if arg == "--stdin" {
                readFromStdin = true
                i += 1
            } else if arg == "--tag" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                tag = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--tag=") {
                tag = String(arg.dropFirst("--tag=".count))
                i += 1
            } else if arg == "--expected-hash" || arg == "--expected-doc-hash" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                expectedDocHash = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--expected-hash=") {
                expectedDocHash = String(arg.dropFirst("--expected-hash=".count))
                i += 1
            } else if arg.hasPrefix("-") {
                throw CLIParseError.unknownFlag(arg)
            } else {
                positionals.append(arg)
                i += 1
            }
        }

        guard let relPath = positionals.first, !relPath.isEmpty else {
            throw CLIParseError.missingArgument("<rel-path>")
        }
        guard let resolvedBlockID = blockID, !resolvedBlockID.isEmpty else {
            throw CLIParseError.missingArgument("--block <id>")
        }
        guard content != nil || readFromStdin else {
            throw CLIParseError.missingArgument("--content <text> or --stdin")
        }

        return .updateBlock(
            relativePath: relPath,
            blockID: resolvedBlockID,
            content: content,
            readFromStdin: readFromStdin,
            tag: tag,
            expectedDocHash: expectedDocHash
        )
    }

    private static func parseAppendBlock(_ args: [String]) throws -> CLICommand {
        var positionals: [String] = []
        var tag: String?
        var content: String?
        var readFromStdin = false
        var afterBlockID: String?
        var expectedDocHash: String?

        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--tag" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                tag = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--tag=") {
                tag = String(arg.dropFirst("--tag=".count))
                i += 1
            } else if arg == "--content" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                content = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--content=") {
                content = String(arg.dropFirst("--content=".count))
                i += 1
            } else if arg == "--stdin" {
                readFromStdin = true
                i += 1
            } else if arg == "--after" || arg == "--after-block" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                afterBlockID = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--after=") {
                afterBlockID = String(arg.dropFirst("--after=".count))
                i += 1
            } else if arg == "--expected-hash" || arg == "--expected-doc-hash" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                expectedDocHash = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--expected-hash=") {
                expectedDocHash = String(arg.dropFirst("--expected-hash=".count))
                i += 1
            } else if arg.hasPrefix("-") {
                throw CLIParseError.unknownFlag(arg)
            } else {
                positionals.append(arg)
                i += 1
            }
        }

        guard let relPath = positionals.first, !relPath.isEmpty else {
            throw CLIParseError.missingArgument("<rel-path>")
        }
        guard let resolvedTag = tag, !resolvedTag.isEmpty else {
            throw CLIParseError.missingArgument("--tag <tag>")
        }
        guard content != nil || readFromStdin else {
            throw CLIParseError.missingArgument("--content <text> or --stdin")
        }

        return .appendBlock(
            relativePath: relPath,
            tag: resolvedTag,
            content: content,
            readFromStdin: readFromStdin,
            afterBlockID: afterBlockID,
            expectedDocHash: expectedDocHash
        )
    }

    private static func parseDeleteBlock(_ args: [String]) throws -> CLICommand {
        var positionals: [String] = []
        var blockID: String?
        var expectedDocHash: String?

        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--block" || arg == "--block-id" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                blockID = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--block=") {
                blockID = String(arg.dropFirst("--block=".count))
                i += 1
            } else if arg.hasPrefix("--block-id=") {
                blockID = String(arg.dropFirst("--block-id=".count))
                i += 1
            } else if arg == "--expected-hash" || arg == "--expected-doc-hash" {
                guard i + 1 < args.count else { throw CLIParseError.missingValue(flag: arg) }
                expectedDocHash = args[i + 1]
                i += 2
            } else if arg.hasPrefix("--expected-hash=") {
                expectedDocHash = String(arg.dropFirst("--expected-hash=".count))
                i += 1
            } else if arg.hasPrefix("-") {
                throw CLIParseError.unknownFlag(arg)
            } else {
                positionals.append(arg)
                i += 1
            }
        }

        guard let relPath = positionals.first, !relPath.isEmpty else {
            throw CLIParseError.missingArgument("<rel-path>")
        }
        guard let resolvedBlockID = blockID, !resolvedBlockID.isEmpty else {
            throw CLIParseError.missingArgument("--block <id>")
        }

        return .deleteBlock(
            relativePath: relPath,
            blockID: resolvedBlockID,
            expectedDocHash: expectedDocHash
        )
    }

    private static func parseDiff(_ args: [String]) throws -> CLICommand {
        var positionals: [String] = []
        for arg in args {
            if arg.hasPrefix("-") {
                throw CLIParseError.unknownFlag(arg)
            }
            positionals.append(arg)
        }
        return .diff(relativePath: positionals.first)
    }
}
