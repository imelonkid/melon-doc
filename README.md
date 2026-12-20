# melon-doc

**本地优先、面向人机协同的 AI 原生 BDM 知识库（macOS 原生桌面端 + CLI + MCP Server）。**

`melon-doc` 将你的本地 Markdown 文件夹直接变成一座干净、结构化、可被人类与 AI Agent 共同读写的知识库：

- **100% 兼容标准 Markdown**：现有 `.md` 文件无需任何迁移即可打开、检索和编辑。
- **Knowledge Base BDM v1 语义块**：采用零缩进齐左、统一闭标签 `</>` 的轻量语义语法（`<meta>`、`<summary>`、`<discipline>`、`<decision>`、`<specs>`、`<io>`、`<pitfalls>`、`<sources>`、`<open_questions>`、`<log>` 及任意自定义标签），让文档对人眼清爽、对 LLM 结构清晰。
- **克制的三色纸张画布**：温润纸底 `#FAFAF7`，仅以鼠尾草绿 `#2E7D52`（标签）、暖琥珀棕 `#9A5B13`（键名）与深炭黑 `#242422`（正文）建立清晰视觉层次，拒绝卡片堆叠与边框噪音。
- **原子块级 CLI 与 MCP 协议**：内置 SQLite FTS5 本地全文索引与 6 个原子块操作原语，支持 Claude Desktop、Cursor 等 AI 工具通过 MCP 精确读写单个语义块。
- **零外部依赖、纯原生 Swift**：基于 macOS 14+ 原生 SwiftUI / AppKit 与系统 SQLite3 构建，启动迅速、完全离线可用。

## 语法一览

```markdown
<meta>
title: 架构决策记录
status: active
tags: architecture, bdm
updated: 2026-04-19
</>

<summary>
以本地纯文本文件作为唯一事实源，利用 BDM 语义块实现人机协同编辑。
</>

<discipline>
所有写入操作必须经过并发哈希校验，并采用原子重命名落盘。
</>

## 自由 Markdown 段落

在 BDM 标签之外，你可以像平常一样书写标准 Markdown 标题、列表、引用与代码块。
```

完整的语法与协议说明请参阅 [docs/bdm-kb-syntax.md](docs/bdm-kb-syntax.md)。

## 快速开始

### 环境要求

- macOS 14 (Sonoma) 或更高版本
- Xcode Command Line Tools（Swift 5.9+）

### 构建与运行

```bash
# 运行全部测试
swift test

# 使用示例知识库体验 CLI
swift run melon-doc --space examples/sample-space list --json
swift run melon-doc --space examples/sample-space search "并发" --json

# 启动原生 macOS 桌面应用
swift run MelonDocApp
```

### 接入 AI 客户端（MCP）

`melon-doc` 内建基于 stdio 的 MCP Server（JSON-RPC 2.0），向 AI Agent 暴露以下 6 个工具：

- `list_documents`：列出知识库文档及元数据
- `search_documents`：基于本地 SQLite FTS5 进行全文与按标签检索
- `read_blocks`：按块读取指定文档的结构化内容与并发哈希
- `update_block`：原子更新指定语义块
- `append_block`：在文档末尾或指定块之后插入新语义块
- `delete_block`：原子删除指定语义块

在支持 MCP 的客户端配置中填入：

```json
{
  "mcpServers": {
    "melon-doc": {
      "command": "/path/to/melon-doc",
      "args": ["mcp", "--space", "/path/to/your/knowledge-base"]
    }
  }
}
```

## 示例知识库

仓库内置 [examples/sample-space/](examples/sample-space/)，包含 `AGENTS.md`、`BDM 语法规范.md`、`架构决策记录.md` 与 `工作流与技能.md` 四篇中文示例文档，可直接用于预览三色纸张画布与测试 CLI / MCP 检索。

## License

MIT
