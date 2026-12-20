# Knowledge Base BDM v1.1 规范（历史兼容文档）

> **⚠️ 版本提示**：当前推荐协议已升级至 **[BDM v2.0 协议规范](bdm-v2-spec.md)**（无闭标签 `@block` 头部语法、一等布局/规则/多媒体简写、直写正文）。本文档记录的 v1 `<tag> ... </>` 语法现作为**历史只读与无损往返兼容格式**保留。

> 本文档定义 `melon-doc` 早期采用的 **Knowledge Base BDM v1.1** 语法规范、三层解耦架构（Spec → Parser → Pluggable Multi-Theme Renderer）、多媒体与自定义布局语义块，以及面向 CLI 与 MCP 的原子块级读写协议。本规范 100% 向下兼容标准 Markdown，并承袭 Banana Document Markup（BDM）的零缩进扁平语义设计。

## 1. 三层解耦架构（强制）

为确保文档资产长期可迁移、解析核心零 UI 依赖且视觉呈现可自由换肤，`melon-doc` 严格遵循三层分离原则：

```text
┌────────────────────────┐     ┌───────────────────────────┐     ┌──────────────────────────────────┐
│  1. BDM Spec (语法规范) │ ──▶ │  2. BDM Parser (语义 AST)  │ ──▶ │  3. Multi-Theme Renderer (渲染器) │
│  纯语义标签、零样式指令  │     │  纯 Swift 无 UI / 无配色   │     │  主题令牌、排版布局与交互全部归此   │
└────────────────────────┘     └───────────────────────────┘     └──────────────────────────────────┘
```

1. **Layer 1 — BDM Spec（纯语义规范）**：只描述文档的语义结构（如元信息、决策、规格、多媒体、布局意图），**不写任何色值、字号、阴影或边距**。
2. **Layer 2 — BDM Parser（主题无关 AST）**：`MelonDocCore` 将纯文本 `.md` 解析为强类型语义 AST（`BDMDocument` / `BDMBlock` / `BDMMediaItem` / `BDMGallerySpec` / `BDMLayoutSpec`），保持 100% 无损往返序列化与 FTS5 索引，严禁引入 SwiftUI、AppKit 或任何颜色/字体概念。
3. **Layer 3 — Pluggable Multi-Theme Renderer（可插拔多主题渲染器）**：所有视觉决策（颜色令牌、衬线/无衬线字体、无框两列排版、卡片间距、浅粉待审批高亮、多媒体控件、多套可切换主题如暖纸浅绿 / 经典暖白 / 深邃夜墨）**完全收敛在渲染器层**。

## 2. 核心语法设计原则

1. **零缩进齐左（Zero-Indentation Flush-Left）**：不设外层 `<document>` 包裹，也不在任何语义块内部添加缩进。所有开标签 `<tag>`、正文行、键值行、分隔线 `---` 与闭标签 `</>` 严格对齐同一左侧垂直基准线。
2. **统一闭标签 `</>`**：所有 BDM 语义块均以 `<tag_name>` 开启，以统一的 `</>` 闭合，消除重复拼写冗长闭标签带来的视觉噪音，大幅降低人眼与 LLM 的解析和编辑负担。
3. **标准 Markdown 是 100% 合法子集**：任何位于 BDM 标签之外的标准 Markdown 内容（标题、段落、列表、引用、表格、围栏代码块等）均合法解析为 `.markdown` 块。现有 `.md` 文件无需任何迁移即可直接打开、索引、渲染和按块编辑。
4. **纯本地文件即唯一事实源**：所有文档以 UTF-8 纯文本 `.md` 文件存储在本地目录（Space）中，天然兼容 Git、Spotlight 与任意外部编辑器；本地 SQLite FTS5 索引仅作为可重建的派生缓存。
5. **面向人机协同的原子块边界**：每个 BDM 语义块或 Markdown 片段都有确定性的块标识与行号范围，支持 AI Agent 通过 CLI / MCP 精确读取、更新、追加或删除单个语义块，而不破坏整篇文档的其余内容。

## 3. 词法与解析规则

### 3.1 块级切分规则

解析器按行扫描 UTF-8 文本（兼容 `\n` 与 `\r\n`，内部规范化为 `\n`）：

1. **围栏代码块保护**：当处于 Markdown 围栏代码块（`` ``` `` 或 `~~~`）内部时，行首的 `<tag>` 或 `</>` 视为代码文本，不触发 BDM 标签切分。
2. **开标签识别**：处于顶层（非 BDM 块内部、非围栏代码块内部）时，若整行匹配 `^<([a-z][a-z0-9_-]*)>[ \t]*$`，则开启一个 `bdm` 语义块，标签名为捕获组 `tag`。
3. **闭标签识别**：处于 BDM 块内部（且不在围栏代码块内部）时，若整行匹配 `^</>[ \t]*$`，则结束当前 BDM 块。
4. **容错恢复（Live Editing Safe）**：
   - 若文件到达末尾（EOF）时仍有未闭合的 BDM 块，将其内容截断至 EOF 并标记 `isUnclosed: true`，不抛异常。
   - 若顶层出现孤立的 `</>`，按普通 `.markdown` 文本保留，不破坏解析。
5. **Markdown 块归并**：任意位于 BDM 块之外的连续非空 Markdown 内容归并为 `.markdown` 块（连续空行仅作为块间分隔符，不生成空块）。
6. **无损往返（Round-Trip）**：序列化时，BDM 块原样保留内部 `content` 文本并输出为：
   ```text
   <tag>
   ...content...
   </>
   ```
   相邻块之间使用单个空行（`\n\n`）分隔，文件末尾保留单个换行符 `\n`。

### 3.2 键值行解析规则

在 `<meta>`、`<specs>`、`<io>`、`<media>`、`<gallery>` 与 `<layout>` 头部指令区中，每一行优先尝试按首个半角冒号 `:` 或全角冒号 `：` 拆分：

```text
键名: 值
```

- 键名去除首尾空白，值去除首尾空白；若某行不含冒号，则作为普通正文行保留。
- `<meta>` 中约定常见键：`title`（标题）、`status`（状态）、`owner`（负责人）、`tags`（逗号分隔标签）、`updated`（更新日期）。

### 3.3 块标识（Block Addressing）

为确保 CLI / MCP 原子操作的确定性，文档内每个块按顺序分配：

- `index`：从 `0` 开始的全局块序号。
- `blockId`：确定性语义 ID，格式为 `<tag>#<occurrence>`（其中 Markdown 块的 `tag` 固定为 `markdown`，`occurrence` 为该标签在文档中从 `0` 开始的第几次出现）。例如：`meta#0`、`layout#0`、`media#0`、`gallery#0`、`decision#0`、`markdown#0`。
- `startLine` / `endLine`：1-based 闭区间行号，方便快速定位与行级 Diff。
- `docHash`：整篇文档内容的 SHA-256 十六进制摘要，用于乐观并发控制（防止 AI 覆盖人工刚刚保存的改动）。

## 4. 标准知识库标签词汇表

### 4.1 文本与结构化语义块

| 标签 | 语义类别 | 说明 |
|---|---|---|
| `<meta>` … `</>` | 元信息键值 | 文档元信息（`title`、`status`、`owner`、`tags`、`updated`） |
| `<summary>` … `</>` | 摘要段落 | 摘要 / TL;DR，快速交代文档核心结论 |
| `<discipline>` … `</>` | 核心纪律 | 不可违背的红线、硬性约束与工作纪律 |
| `<decision>` … `</>` | 决策记录 | 架构或产品决策（支持 `ADR-001` 前缀与 `结论` / `理由` 键值行） |
| `<specs>` … `</>` | 规格参数 | 关键参数、技术规格、阈值配置表 |
| `<io>` … `</>` | 输入输出契约 | 输入（Input）、输出（Output）、工具（Tools）契约 |
| `<pitfalls>` … `</>` | 避坑清单 | 常见陷阱、踩坑记录与规避办法 |
| `<sources>` … `</>` | 参考来源 | 相关文档路径、论文、代码引用与外部链接 |
| `<open_questions>` … `</>` | 待决问题 | 尚未定论的开放问题与后续待确认事项 |
| `<log>` … `</>` | 变更日志 | 按时间记录的演进日志与结论快照（建议 `YYYY-MM-DD: 说明`） |
| `<custom_tag>` … `</>` | 通用回退 | 任意符合 `[a-z][a-z0-9_-]*` 的自定义语义标签 |

### 4.2 多媒体资源块（v1.1 新增）

多媒体资源路径优先采用相对于当前 Space 根目录的相对路径（如 `assets/arch-overview.png`），受路径沙箱约束保护。

#### `<media>` … `</>`

单个富媒体资源块（图片、视频、音频、PDF 或通用附件）：

| 键名 | 必填 | 可选值与说明 |
|---|---|---|
| `src` | 是 | Space 内相对路径（如 `assets/bdm-pipeline.png`） |
| `kind` | 否 | `image` \| `video` \| `audio` \| `pdf` \| `file`；省略时由扩展名自动推断（如 `.png`/`.jpg`/`.webp`/`.heic`/`.svg` → `image`，`.mp4`/`.mov` → `video`，`.mp3`/`.m4a`/`.wav` → `audio`，`.pdf` → `pdf`，其余 → `file`） |
| `caption` | 否 | 媒体下方说明文字 |
| `alt` | 否 | 替代文本 / 无障碍描述 |
| `ratio` | 否 | `16:9` \| `4:3` \| `1:1` \| `auto`（默认 `auto`） |
| `width` | 否 | `full` \| `wide` \| `compact`（默认 `wide`） |

示例：

```markdown
<media>
src: assets/bdm-pipeline.png
kind: image
caption: 图 1：本地文件经 Parser 生成语义 AST 并驱动多主题渲染器与 MCP 工具链
ratio: 16:9
width: full
</>
```

#### `<gallery>` … `</>`

多图并排画廊块，用于对比展示或视觉集合：

| 键名 | 必填 | 说明 |
|---|---|---|
| `columns` | 否 | `2` \| `3`（默认 `2`） |
| `item` | 是（可多行） | 格式为 `item: <src> \| <caption (optional)>`，可重复出现多行 |

示例：

```markdown
<gallery>
columns: 2
item: assets/arch-overview.png | 三层解耦架构总览
item: assets/theme-preview.png | 渲染器多主题色板对比
</>
```

### 4.3 自定义布局块（v1.1 新增）

#### `<layout>` … `</>`

声明文档段落的排版意图（Hero 头图区、左右分栏、多列网格、能力卡片、时间线），所有具体样式由当前渲染器主题决定：

- **头部指令区**（块开头至第一个 `---` 之前，均为扁平键值行）：
  - `type`（必填）：`hero` \| `split` \| `columns` \| `cards` \| `timeline`（其余值保留为自定义类型回退）
  - `columns`（可选）：`2` \| `3`（用于 `columns` / `cards`）
  - `ratio`（可选）：`1:1` \| `2:1` \| `1:2`（用于 `split` 左右栏宽比）
  - `eyebrow`（可选）：顶部微标签（如 `ARCHITECTURE · BDM V1.1`）
  - `title`（可选）：布局主标题
  - `accent` / `title_after`（可选）：刊物/报头式主标题中的强调词与后半段标题（例如 `title: 如何用` + `accent: AI` + `title_after: 10 倍速学会任何技能`）
  - `subtitle`（可选）：布局副标题 / 导语
  - `pills`（可选）：逗号分隔的关键词胶囊（如 `Local-First, Zero-Dependency, Multi-Theme`）
- **分区内容区**（可选，按顶格单行 `---` 切分为多个 `section`）：
  - 每个分区内支持扁平键值行：`title:`、`badge:`、`subtitle:`、`dropcap: true`（可选，指示刊物主题对该段启用首字下沉）、`media:`（或 `src:`）、`caption:`、`body:`，以及任意自由正文行（自动并入 `body`）。
- **纪律块可选标签**：`<discipline>` 块首行可写 `label: 法则 · RULE`（可选），用于向渲染器提供结构化提示标签；省略时保持纯文本兼容。

示例（Hero + Split + Timeline）：

```markdown
<layout>
type: hero
eyebrow: MELON-DOC · BDM V1.1
title: 语义与视觉彻底解耦的本地知识库
subtitle: 同一份纯文本 BDM 文档，既可供 AI Agent 精确读写，也可在多套原生主题下优雅呈现。
pills: 本地优先, 三层解耦, 多媒体与自定义布局
</>

<layout>
type: split
ratio: 1:1
---
title: 三层架构边界
badge: CORE
body: Spec 仅表达语义，Parser 输出零 UI 依赖的 AST，Renderer 负责所有主题色板与布局排版。
---
media: assets/arch-overview.png
caption: BDM 三层解耦架构图
</>

<layout>
type: timeline
title: 演进里程碑
---
badge: v1.0
title: 扁平语义块与 MCP 原子读写
body: 确立零缩进 BDM 语法、SQLite FTS5 检索与 6 个原子块操作原语。
---
badge: v1.1
title: 多媒体资源、自定义布局与多主题渲染器
body: 引入 media / gallery / layout 语义块，并实现可插拔多主题渲染体系。
</>
```

## 5. 渲染器主题约定（参考）

本节仅作为渲染器层的默认设计参考，不构成 BDM 语法约束。渲染器可自由提供多套主题（如 `暖纸浅绿`、`经典暖白`、`深邃夜墨`）：

- **阅读模式（默认）**：隐藏原始 `<tag>` / `</>` 标记，以无框两列排版、水平细分割线、富媒体视图与布局组件呈现纯净阅读体验；存在 AI Agent 待审阅变更的块以柔和浅粉底色标识，并在鼠标悬停时于右上角浮现 `对比 · 接受 · 还原` 操作条。
- **BDM 编辑模式**：以零缩进齐左三色语法高亮显示开闭标签与键值网格，支持双击块内编辑。
- **源码模式（`⌘E`）**：原生文本编辑器实时语法高亮编辑整篇文档。

## 6. 原子块级 CLI 与 MCP 协议

`melon-doc` CLI 与内建 MCP Server（JSON-RPC 2.0 over stdio）共享完全一致的 6 个核心原语，均作用于指定的本地 Space 根目录（严禁路径穿越到 Space 外部）：

### 6.1 工具清单

| 原语名称 | 作用 | 核心参数 | 返回内容 |
|---|---|---|---|
| `list_documents` | 列出 Space 中的文档（默认最多 2 层目录） | `prefix?`（子目录前缀）, `tag?`（按标签过滤） | `documents[]`: `path`, `title`, `tags`, `blockCount`, `updatedAt`, `docHash` |
| `search_documents` | 全文与语义块检索（SQLite FTS5） | `query`（检索词）, `tag?`（限定块标签）, `limit?`（默认 20） | `matches[]`: `path`, `title`, `blockId`, `tag`, `snippet`, `rank` |
| `read_blocks` | 按块读取单篇文档 | `path`, `blockIds?`（按 ID 过滤）, `tags?`（按标签过滤） | `path`, `docHash`, `blocks[]`（含 `blockId`, `index`, `kind`, `tag`, `content`, `keyValues?`, `media?`, `gallery?`, `layout?`, `startLine`, `endLine`） |
| `update_block` | 原子更新指定语义块 | `path`, `blockId`（或 `index`）, `content`, `tag?`, `expectedDocHash?` | `path`, `docHash`, `block`（更新后的块对象） |
| `append_block` | 追加或插入新语义块 | `path`, `tag`（`markdown` 或 BDM 标签名）, `content`, `afterBlockId?`, `expectedDocHash?` | `path`, `docHash`, `block`（新插入的块对象） |
| `delete_block` | 原子删除指定语义块 | `path`, `blockId`（或 `index`）, `expectedDocHash?` | `path`, `docHash`, `deletedBlockId` |

### 6.2 安全性与并发约定

1. **路径沙箱**：所有 `path` 与 `<media>` / `<gallery>` 相对路径解析真实路径后必须位于 Space 目录之内，否则返回 `INVALID_PATH` 错误。
2. **乐观并发校验**：当调用方传入 `expectedDocHash` 且与当前磁盘文件哈希不一致时，拒绝写入并返回 `CONFLICT` 错误（附带最新 `docHash`），提示调用方重新 `read_blocks`。
3. **原子落盘**：所有写操作先写入同目录临时文件，再通过 POSIX `rename` 原子替换目标文件，并同步刷新 SQLite FTS5 索引。
4. **CLI 与 MCP 映射**：
   - CLI：`melon-doc --space <dir> <list|search|read-blocks|update-block|append-block|delete-block|diff|mcp> ...`（支持 `--json` 输出结构化结果）。
   - MCP：`melon-doc mcp --space <dir>` 通过 stdio 暴露上述 6 个标准 MCP Tools，供 Claude Desktop、Cursor、Antigravity 等 AI 客户端直接调用。
