# Knowledge Base BDM v1 规范（Banana Document Markup for Knowledge Bases）

> 本文档定义 `melon-doc` 本地 AI 原生知识库所采用的 **Knowledge Base BDM v1** 语法规范、三色语义纸张视觉系统，以及面向 CLI 与 MCP 的原子块级读写协议。本规范向下兼容标准 Markdown，并承袭 Banana Document Markup（BDM）的零缩进扁平语义设计。

## 1. 核心设计原则

1. **零缩进齐左（Zero-Indentation Flush-Left）**：不设外层 `<document>` 包裹，也不在任何语义块内部添加缩进。所有开标签 `<tag>`、正文行、键值行与闭标签 `</>` 严格对齐同一左侧垂直基准线。
2. **统一闭标签 `</>`**：所有 BDM 语义块均以 `<tag_name>` 开启，以统一的 `</>` 闭合，消除重复拼写冗长闭标签带来的视觉噪音，同时大幅降低人眼与 LLM 的解析和编辑负担。
3. **标准 Markdown 是 100% 合法子集**：任何位于 BDM 标签之外的标准 Markdown 内容（标题、段落、列表、引用、表格、围栏代码块等）均合法解析为 `.markdown` 块。现有 `.md` 文件无需任何迁移即可直接打开、索引、渲染和按块编辑。
4. **纯本地文件即唯一事实源**：所有文档以 UTF-8 纯文本 `.md` 文件存储在本地目录（Space）中，天然兼容 Git、Spotlight 与任意外部编辑器；本地 SQLite FTS5 索引仅作为可重建的派生缓存。
5. **面向人机协同的原子块边界**：每个 BDM 语义块或 Markdown 片段都有确定性的块标识与行号范围，支持 AI Agent 通过 CLI / MCP 精确读取、更新、追加或删除单个语义块，而不破坏整篇文档的其余内容。

## 2. 三色语义色板与纸张视觉系统

全纸张画布严格克制色彩使用，不叠加多余卡片边框或装饰图标，仅依靠排版节奏与三色语义体系建立清晰层级：

| 语义角色 | 色值 | 排版与用途 |
|---|---|---|
| 纸张画布（Paper） | `#FAFAF7` | 主阅读与编辑画布底色，低眩光温润纸感 |
| 结构标签（Tag） | `#2E7D52`（鼠尾草绿） | Monospace，所有开标签 `<tag>` 与统一闭标签 `</>` |
| 键名 / 标签（Key / Label） | `#9A5B13`（暖琥珀棕） | Monospace，`<meta>` / `<specs>` / `<io>` 的键名及亮点小标题 |
| 正文内容（Body） | `#242422`（深炭黑） | 正文段落、列表条目、键值内容、决策说明与 Markdown 内容 |
| 纪律 / 轻高亮底色（Discipline / Highlight） | `#F3F2EC` | `<discipline>` 纪律块与关键命令区域的轻高亮底色（`6px` 圆角，无边框） |
| 聚焦编辑底色（Focused Block Edit） | `#F2F1EA` | 当前鼠标/键盘聚焦编辑中的语义块底色，零边框、零版面抖动 |

- **键值两列齐左网格**：`<meta>`、`<specs>`、`<io>` 中的键值行按两列齐左排版（左列键名固定宽度约 `140px–168px` 显示 `#9A5B13`，右列值自适应换行显示 `#242422`）。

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
6. **无损往返（Round-Trip）**：序列化时，BDM 块输出为：
   ```text
   <tag>
   ...content...
   </>
   ```
   相邻块之间使用单个空行（`\n\n`）分隔，文件末尾保留单个换行符 `\n`。

### 3.2 键值行解析规则

在 `<meta>`、`<specs>`、`<io>` 等键值类块中，每一行优先尝试按首个半角冒号 `:` 或全角冒号 `：` 拆分：

```text
键名: 值
```

- 键名去除首尾空白，值去除首尾空白；若某行不含冒号，则作为普通正文行渲染。
- `<meta>` 中约定常见键：`title`（标题）、`status`（状态）、`owner`（负责人）、`tags`（逗号分隔标签）、`updated`（更新日期）。

### 3.3 块标识（Block Addressing）

为确保 CLI / MCP 原子操作的确定性，文档内每个块按顺序分配：

- `index`：从 `0` 开始的全局块序号。
- `blockId`：确定性语义 ID，格式为 `<tag>#<occurrence>`（其中 Markdown 块的 `tag` 固定为 `markdown`，`occurrence` 为该标签在文档中从 `0` 开始的第几次出现）。例如：`meta#0`、`summary#0`、`discipline#0`、`decision#0`、`decision#1`、`markdown#0`。
- `startLine` / `endLine`：1-based 闭区间行号，方便快速定位与行级 Diff。
- `docHash`：整篇文档内容的 SHA-256 十六进制摘要（可取前 16 位或完整 64 位），用于乐观并发控制（防止 AI 覆盖人工刚刚保存的改动）。

## 4. 标准知识库标签词汇表

| 标签 | 类型 | 语义说明 | 渲染特征 |
|---|---|---|---|
| `<meta>` … `</>` | 键值网格 | 文档元信息（标题、状态、标签、负责人、更新日期） | 齐左两列键值网格，可提取至文档索引与元数据栏 |
| `<summary>` … `</>` | 段落流 | 摘要 / TL;DR，快速交代文档核心结论 | 标准炭黑正文流 |
| `<discipline>` … `</>` | 纪律高亮 | 不可违背的红线、硬性约束与工作纪律 | `#F3F2EC` 轻高亮底色，`6px` 圆角 |
| `<decision>` … `</>` | 决策记录 | 架构或产品决策（结论、背景、取舍与理由） | 标准炭黑正文流，支持键值前缀或 Markdown 列表 |
| `<specs>` … `</>` | 键值网格 | 关键参数、技术规格、端口/模型/阈值配置表 | 齐左两列键值网格（`#9A5B13` 键名） |
| `<io>` … `</>` | 键值网格 | 输入（Input）、输出（Output）、工具（Tools）契约 | 齐左两列键值网格（`#9A5B13` 键名） |
| `<pitfalls>` … `</>` | 避坑清单 | 常见陷阱、踩坑记录与规避办法 | 编号条目流 |
| `<sources>` … `</>` | 参考来源 | 相关文档路径、论文、代码引用与外部链接 | 条目流，支持链接/路径识别 |
| `<open_questions>` … `</>` | 待决问题 | 尚未定论的开放问题与后续待确认事项 | 清单条目流 |
| `<log>` … `</>` | 变更日志 | 按时间倒序或正序记录的演进日志与结论快照 | 条目流（建议 `YYYY-MM-DD: 说明`） |
| `<custom_tag>` … `</>` | 通用回退 | 任意符合 `[a-z][a-z0-9_-]*` 的自定义语义标签 | 显示绿色 `<custom_tag>` / `</>` 与炭黑正文 |

### 4.1 语法示例

```markdown
<meta>
title: 本地 AI 知识库架构约束
status: active
tags: bdm, architecture, local-first
updated: 2026-04-19
</>

<summary>
melon-doc 以本地 Markdown + BDM 文件为唯一事实源，通过块级协议向人类与 AI Agent 提供一致的读写体验。
</>

<discipline>
所有写入必须采用临时文件加原子重命名，严禁覆盖未校验并发哈希的文档。
</>

## 补充说明

在任意 BDM 块之外，都可以直接书写标准 Markdown 标题、列表与代码块。
```

## 5. 原子块级 CLI 与 MCP 协议

`melon-doc` CLI 与内建 MCP Server（JSON-RPC 2.0 over stdio）共享完全一致的 6 个核心原语，均作用于指定的本地 Space 根目录（严禁路径穿越到 Space 外部）：

### 5.1 工具清单

| 原语名称 | 作用 | 核心参数 | 返回内容 |
|---|---|---|---|
| `list_documents` | 列出 Space 中的文档 | `prefix?`（子目录前缀）, `tag?`（按标签过滤） | `documents[]`: `path`, `title`, `tags`, `blockCount`, `updatedAt`, `docHash` |
| `search_documents` | 全文与语义块检索（SQLite FTS5） | `query`（检索词）, `tag?`（限定块标签）, `limit?`（默认 20） | `matches[]`: `path`, `title`, `blockId`, `tag`, `snippet`, `rank` |
| `read_blocks` | 按块读取单篇文档 | `path`, `blockIds?`（按 ID 过滤）, `tags?`（按标签过滤） | `path`, `docHash`, `blocks[]`（含 `blockId`, `index`, `kind`, `tag`, `content`, `keyValues?`, `startLine`, `endLine`） |
| `update_block` | 原子更新指定语义块 | `path`, `blockId`（或 `index`）, `content`, `tag?`, `expectedDocHash?` | `path`, `docHash`, `block`（更新后的块对象） |
| `append_block` | 追加或插入新语义块 | `path`, `tag`（`markdown` 或 BDM 标签名）, `content`, `afterBlockId?`, `expectedDocHash?` | `path`, `docHash`, `block`（新插入的块对象） |
| `delete_block` | 原子删除指定语义块 | `path`, `blockId`（或 `index`）, `expectedDocHash?` | `path`, `docHash`, `deletedBlockId` |

### 5.2 安全性与并发约定

1. **路径沙箱**：所有 `path` 参数均为相对于 Space 根目录的路径；解析真实路径后必须位于 Space 目录之内，否则返回 `INVALID_PATH` 错误。
2. **乐观并发校验**：当调用方传入 `expectedDocHash` 且与当前磁盘文件哈希不一致时，拒绝写入并返回 `CONFLICT` 错误（附带最新 `docHash`），提示调用方重新 `read_blocks`。
3. **原子落盘**：所有写操作先写入同目录临时文件，再通过 POSIX `rename` 原子替换目标文件，并同步刷新 SQLite FTS5 索引。
4. **CLI 与 MCP 映射**：
   - CLI：`melon-doc --space <dir> <list|search|read|update|append|delete|index|mcp> ...`（支持 `--json` 输出结构化结果）。
   - MCP：`melon-doc mcp --space <dir>` 通过 stdio 暴露上述 6 个标准 MCP Tools，供 Claude Desktop、Cursor、Antigravity 等 AI 客户端直接调用。
