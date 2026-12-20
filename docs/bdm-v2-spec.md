# BDM v2.0 协议规范（Banana Document Markup v2.0）

> 本文档定义 `melon-doc` 当前采用的 **BDM v2.0** 纯语义文档协议。BDM v2.0 借鉴 Markdown 的轻盈书写体验，以**无闭标签的 `@block` 行首声明**替代 v1 的 `<tag> ... </>`，同时 100% 兼容标准 Markdown 与 v1 历史文档的只读解析。

## 1. 三层解耦架构（强制）

```text
┌─────────────────────────┐     ┌────────────────────────────┐     ┌───────────────────────────────────┐
│  1. BDM v2 Spec (规范)   │ ──▶ │  2. BDM Parser (语义 AST)   │ ──▶ │  3. Multi-Theme Renderer (渲染器)  │
│  纯语义 @block、零样式   │     │  纯 Swift 无 UI / 无配色    │     │  全部主题、色板、排版与编辑胶囊归此 │
└─────────────────────────┘     └────────────────────────────┘     └───────────────────────────────────┘
```

1. **Layer 1 — BDM v2 Spec（纯语义规范）**：仅表达文档的语义类型与内容结构，**严禁在文档中书写任何颜色、字号、边框或 CSS/HTML 样式**。
2. **Layer 2 — BDM Parser（主题无关 AST）**：`MelonDocCore` 以 **BDM v2.0** 为主格式解析并序列化，同时向下兼容历史 v1（`<tag>...</>`）文件的无损读取；核心库严禁引入 SwiftUI、AppKit 或任何颜色/排版概念。
3. **Layer 3 — Pluggable Multi-Theme Renderer（可插拔多主题渲染器）**：所有视觉呈现（`暖纸浅绿`、`经典暖白`、`深邃夜墨`、`杂志刊物` 等多套主题、编辑模式四类莫兰迪低饱和胶囊配色、浅粉待审批高亮与右上角悬浮审批条）**完全收敛在渲染器层**。

## 2. 核心语法规则

### 2.1 无闭标签 `@block` 头部语法

- **开启一个块**：在顶层行首（零缩进，不在围栏代码块内）书写 `@<tag>`，可选附带同行内联参数 `headerArg`：
  ```text
  @<tag> [inline-arg]
  ```
  标签名匹配 `[a-z][a-z0-9_-]*`（全小写）。
- **自然闭合（零 `</>`）**：BDM v2.0 **不需要任何闭合标签**。当前语义块在遇到下一个顶层 `@<tag>` 行或文件末尾（EOF）时自动结束。
- **标准 Markdown 100% 兼容**：
  - 文件开头若未出现 `@<tag>`，所有前置内容自动解析为 `.markdown` 块。
  - 在任意 BDM 块之后，书写 `@md` 即可切回自由标准 Markdown 段落流。
- **围栏代码块保护**：处于 Markdown 围栏代码块（`` ``` `` 或 `~~~`）内部时，行首的 `@<tag>` 与 `---` 一律视为代码文本，不触发块切分。
- **v1 历史兼容**：解析器仍支持读取历史 `<tag> ... </>` 块（记录 `syntaxVersion: .v1` 以保持无损往返），新写入与 `append_block` 默认统一输出 v2 `@block` 语法。

### 2.2 四大语义块分类（First-Class Shorthand Blocks）

BDM v2.0 将高频语义块归纳为四大语义族，渲染器在编辑模式下可按分类赋予克制的低饱和语义视觉识别：

| 语义分类 | 一等标签（Shorthand） | AST 映射与内联参数（`headerArg`）说明 |
|---|---|---|
| **结构 / 元信息** | `@meta`、`@specs`、`@io` | 扁平键值行 `key: value`（支持半角 `:` 与全角 `：`）；`@meta` 提取 `title` / `status` / `owner` / `tags` / `updated` |
| **布局 / 叙事** | `@hero`、`@columns <2\|3>`、`@split [ratio]`、`@cards [2\|3]`、`@timeline`、`@summary`、`@md` | `@hero` / `@columns` / `@split` / `@cards` / `@timeline` 直接映射为 `kind = .layout`（自动推断 `BDMLayoutType`）；`@columns 2` 设置 `columns = 2`；`@split 1:1` 设置 `ratio = "1:1"`；`@md` 切回 `.markdown` |
| **决策 / 规则** | `@decision [id & title]`、`@rule [label]`、`@pitfalls`、`@open_questions`、`@sources`、`@log` | `@decision ADR-001 标题` 将 `headerArg` 作为决策标题；`@rule 法则 · RULE` 映射为 `kind = .discipline`（`headerArg` 作为 `disciplineLabel`，正文为规则内容） |
| **多媒体** | `@media <src>`、`@gallery [2\|3]` | `@media assets/fig.png` 将 `headerArg` 作为 `src`（其余行可写 `caption:` / `ratio:` / `width:` / `kind:`）；`@gallery 2` 设置列数，每行写 `<src> \| <caption>`（或 `item: <src> \| <caption>`） |
| **自定义回退** | `@<custom_tag>` | 任意符合 `[a-z][a-z0-9_-]*` 的自定义语义标签 |

### 2.3 多分区布局分隔符与直写正文（Direct Prose）

在多分区布局块（`@columns`、`@split`、`@cards`、`@timeline`）内部，使用顶格 `---` 开启新的一栏或一项，无需任何 `body:` 前缀：

- **分区头简写**：
  - `---`：开启普通分区
  - `--- dropcap`：开启启用首字下沉（`dropcap: true`）的叙事分区
  - `--- SECTION 01 | 导师难题`：按 `|` 拆分出 `badge = "SECTION 01"` 与 `title = "导师难题"`
  - `--- v2.0 | 无闭标签协议`：在 `@timeline` 或 `@cards` 中同样映射为 `badge` + `title`
- **分区内字段与直写正文**：
  - 分区开头可写可选元数据键值行（`badge:`、`title:`、`subtitle:`、`media:` / `src:`、`caption:`、`dropcap:`）。
  - 紧随其后的所有段落（含空行分段、`**加粗**`、`*斜体*`、`` `行内代码` `` 及中文冒号）**直接作为该分区的 Markdown 正文（`section.body`）**，彻底告别 `body:` 前缀！

### 2.4 完整书写示例

```markdown
@meta
title: 如何用 AI 将任何技能的学习效率提升 10 倍
status: active
owner: editorial
tags: ai, learning, magazine
updated: 2026-04-20

@hero
title: 如何用
accent: AI
title_after: 10 倍速学会任何技能
subtitle: 一份基于真实教育研究的实战手册：导师制、主动测验、间隔复习与即时反馈。

@columns 2
--- dropcap
大多数人用 AI 学习的方式，和过去用搜索引擎没什么两样。提一个问题，拿到答案，点点头，然后划走。

那不叫学习，那叫借用。
--- SECTION 01 | 导师难题
1984 年，教育心理学家本杰明·布鲁姆发表研究指出：接受一对一导师辅导的学生，成绩高出约**两个标准差**。[1]

@rule 法则 · RULE
别把 AI 当搜索框用。把它当成你从未拥有过的私人导师。

@media assets/bloom-two-sigma.png
caption: 曲线为示意图，展示向右平移两个标准差的效果。[1]
ratio: 16:9

@md
## 延伸阅读

在 `@md` 之后，一切回到最纯粹的标准 Markdown 书写体验。
```

## 3. 块标识与原子 CLI / MCP 协议

### 3.1 确定性块标识（Block Addressing）

每个块按文档顺序分配：

- `index`：从 `0` 开始的全局块序号。
- `blockId`：确定性语义 ID，格式为 `<tag>#<occurrence>`（如 `meta#0`、`hero#0`、`columns#0`、`rule#0`、`decision#0`、`media#0`、`markdown#0`）。
- `startLine` / `endLine`：1-based 闭区间行号。
- `docHash`：整篇文档内容的 SHA-256 十六进制摘要，用于乐观并发校验。

### 3.2 六大原子块级原语

`melon-doc` CLI 与内建 MCP Server（JSON-RPC 2.0 over stdio）共享一致的 6 个原语，作用于本地 Space 目录（默认最多扫描 **2 层目录**，严格路径沙箱保护）：

| 原语名称 | 作用 | 核心参数 |
|---|---|---|
| `list_documents` | 列出 Space 中的文档（默认最多 2 层目录） | `prefix?`, `tag?` |
| `search_documents` | SQLite FTS5 全文与语义块检索 | `query`, `tag?`, `limit?` |
| `read_blocks` | 按块读取单篇文档的结构化 AST 与 `docHash` | `path`, `blockIds?`, `tags?` |
| `update_block` | 原子更新指定语义块（保留基线快照供桌面端审阅） | `path`, `blockId` / `index`, `content`, `tag?`, `expectedDocHash?` |
| `append_block` | 追加或插入新语义块（默认输出 v2 `@block` 语法） | `path`, `tag`, `content`, `afterBlockId?`, `expectedDocHash?` |
| `delete_block` | 原子删除指定语义块 | `path`, `blockId` / `index`, `expectedDocHash?` |

### 3.3 安全性与并发约定

1. **路径沙箱**：所有文档与多媒体相对路径解析后必须位于 Space 目录之内，否则返回 `INVALID_PATH`。
2. **乐观并发校验**：传入 `expectedDocHash` 不匹配时拒绝覆盖并返回 `CONFLICT`。
3. **POSIX 原子落盘**：写入同目录临时文件后通过 `rename` 原子替换目标文件，并异步刷新 SQLite FTS5 索引。
