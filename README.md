# melon-doc

**本地优先、面向人机协同的 AI 原生 BDM 知识库（macOS 原生桌面端 + CLI + MCP Server）。**

`melon-doc` 将你的本地 Markdown 文件夹直接变成一座干净、结构化、可被人类与 AI Agent 共同读写的知识库：

- **100% 兼容标准 Markdown**：现有 `.md` 文件无需任何迁移即可打开、检索和编辑。
- **BDM v2.0 无闭标签 `@block` 语法**：借鉴 Markdown 的轻盈节奏，仅需顶格 `@meta`、`@hero`、`@columns 2`、`@decision`、`@rule`、`@media` 等行首声明，**告别冗长的 `</>` 闭标签与 `body:` 前缀**，同时向下兼容 v1 文档。
- **三层解耦与可插拔多主题渲染器**：Spec（零样式纯语义）→ Parser（纯 Swift 主题无关 AST）→ Multi-Theme Renderer（内置 `暖纸浅绿`、`经典暖白`、`深邃夜墨` 与单页书刊级 `杂志刊物` 四套主题，一键切换）。
- **三栏布局 + 左源码右实时预览分屏**：默认进入 AI Chat 入口、可收起主/次两级目录（最多二级层级），支持左源码实时高亮与右侧实时渲染预览，以及浅粉待审批块悬停 `对比 · 接受 · 还原`。
- **原子块级 CLI 与 MCP 协议**：内置 SQLite FTS5 本地全文索引与 6 个原子块操作原语，支持 Claude Desktop、Cursor 等 AI 工具通过 MCP 精确读写单个语义块。
- **零外部依赖、纯原生 Swift**：基于 macOS 14+ 原生 SwiftUI / AppKit 与系统 SQLite3 构建，启动迅速、完全离线可用。

## BDM v2.0 语法一览

```markdown
@meta
title: 架构决策记录
status: active
tags: architecture, bdm
updated: 2026-04-20

@summary
以本地纯文本文件作为唯一事实源，利用无闭标签 BDM v2.0 语义块实现人机协同编辑。

@decision ADR-001 本地纯文本目录作为唯一事实源
结论: 所有知识库文档直接以 UTF-8 .md 文件存放在本地目录中。
理由: 兼容 Git、云盘同步与任意外部编辑器，零锁定风险。

@rule 核心纪律
所有写入操作必须经过并发哈希校验，并采用 POSIX 原子重命名落盘。

@md
## 自由 Markdown 段落

在 `@md` 之后，你可以像平常一样书写标准 Markdown 标题、列表、引用与代码块。
```

完整的协议规范请参阅 [docs/bdm-v2-spec.md](docs/bdm-v2-spec.md)。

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

- `list_documents`：列出知识库文档及元数据（默认最多 2 层目录）
- `search_documents`：基于本地 SQLite FTS5 进行全文与按标签检索
- `read_blocks`：按块读取指定文档的结构化 AST 与并发哈希
- `update_block`：原子更新指定语义块
- `append_block`：在文档末尾或指定块之后插入新语义块（默认输出 BDM v2.0）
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

仓库内置 [examples/sample-space/](examples/sample-space/)，包含采用纯 BDM v2.0 语法编写的中文示例文档（含 `AGENTS.md`、`BDM 语法规范.md`、`架构决策记录.md`、`工作流与技能.md`、`多媒体与自定义布局.md`、`如何用AI十倍速学会任何技能.md` 以及 `研究/` 二级目录示例），开箱即可体验多主题渲染、分屏实时预览与 CLI / MCP 检索。

## License

MIT
