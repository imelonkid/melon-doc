# melon-doc

本地优先、面向人机协同的 AI 原生 BDM（Banana Document Markup）知识库 macOS 桌面应用与 CLI / MCP 工具链。

## 边界（强制）

- **职责范围**：本仓库仅负责本地 AI 原生 BDM 知识库核心库（`MelonDocCore`）、命令行与 MCP 服务（`melon-doc`）以及原生 macOS 桌面端（`MelonDocApp`），所有文档与 FTS5 索引均运行在用户本机文件系统中。
- **严禁越界**：本仓库不管理远程服务器、云端基础设施、平台注册表或跨项目运维编排；不在仓库中写入任何服务器地址、IP、端口、内网域名、私钥、凭据或内部运维路径。
- **公开仓库纪律**：`README.md` 仅面向最终用户与开发者介绍产品能力、安装与使用方式，不引用 `docs/MAINTAINING.md`；工程维护、技术选型例外与打包签名说明统一收录在 `docs/MAINTAINING.md`。

## 项目结构

- `Package.swift`：零外部网络依赖的 Swift Package 清单（macOS 14+，系统 SQLite3 + Foundation / AppKit / SwiftUI / Quartz / CoreServices）。
- `Sources/MelonDocCore/`：BDM + Markdown 容错解析与无损序列化、原子块级编辑、本地 Space 扫描与 SQLite FTS5 全文检索。
- `Sources/MelonDocCLI/`：`melon-doc` 命令行入口与标准 stdio MCP Server（JSON-RPC 2.0）。
- `Sources/MelonDocApp/`：原生 macOS 三色语义纸张画布应用（SwiftUI + AppKit）。
- `Tests/`：`MelonDocCoreTests` 与 `MelonDocCLITests` 单元测试与端到端测试。
- `docs/bdm-kb-syntax.md`：Knowledge Base BDM v1 语法与 CLI / MCP 块级协议规范。
- `examples/sample-space/`：开箱即用的中文 BDM + Markdown 示例知识库。
- `scripts/`：本地测试（`ci-test.sh`）与桌面端打包脚本（`package-desktop.sh`）。

## 开发约定

- 提交信息遵循 `<类型>(<范围>): <中文描述>`。
- PR 一律以 `main` 为目标，合入前须本地通过 `scripts/ci-test.sh`（`swift test`）验证。
- 所有对本地知识库文档的写入必须保持路径沙箱约束（不越出 Space 目录），并使用临时文件加原子重命名落盘。
