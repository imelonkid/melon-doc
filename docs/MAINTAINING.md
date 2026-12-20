# 维护与构建指南（Maintaining）

本文档记录 `melon-doc` 的工程维护约定、技术选型例外说明以及本地构建、打包与签名流程。

## 1. 技术选型例外（经用户批准）

- **默认基线**：桌面端默认选型为 Electron + `electron-builder`。
- **本项目选型**：采用 **原生 Swift + SwiftUI + AppKit**（macOS 14+），通过 Swift Package Manager 构建，零外部网络依赖，直接使用系统 `SQLite3`、`Foundation`、`AppKit`、`SwiftUI`、`Quartz`、`CoreServices`。
- **例外理由**：
  1. `melon-doc` 是深度聚焦 macOS 本地文件与纸张排版体验的轻量知识库工具，原生 SwiftUI / AppKit 在启动速度、内存占用、字体渲染、滚动流畅度与系统级快捷键/文件监控方面显著优于 Electron。
  2. 共享同一套 Swift `MelonDocCore` 核心库，可同时编译出桌面 App（`MelonDocApp`）与零运行时依赖的单二进制 CLI / MCP Server（`melon-doc`），避免 Node/Electron 运行时重复打包。
  3. 零外部 SwiftPM 依赖保证了离线可复现构建与极速 CI。

## 2. 本地验证与测试

在提交代码或发起 PR 前，请先在本地运行完整测试套件：

```bash
./scripts/ci-test.sh
```

该脚本会执行 `swift test`，覆盖 `MelonDocCoreTests` 与 `MelonDocCLITests`。

## 3. 桌面端构建与打包

使用打包脚本在本地生成 Release 产物并组装 `dist/MelonDoc.app`（同时将 `melon-doc` CLI 放入 App Bundle 的 `Contents/MacOS/` 以便桌面端一键安装/调用）：

```bash
./scripts/package-desktop.sh
```

默认输出路径：

- `dist/MelonDoc.app`（内含 `Contents/MacOS/MelonDocApp`、`Contents/MacOS/melon-doc` 与 `Contents/Info.plist`）
- `dist/melon-doc`（独立 CLI 二进制副本）

### 版本号注入

打包脚本支持通过环境变量注入构建版本号（开发态默认 `0.0.0`）：

```bash
APP_VERSION=0.1.0 BUILD_NUMBER=1 ./scripts/package-desktop.sh
```

### 签名与公证（可选）

本地开发默认不强制代码签名（或采用 ad-hoc 签名）。如需正式分发 macOS App，可在本地或发布流水线中配置 Apple Developer ID 证书并对 `dist/MelonDoc.app` 执行：

1. 使用 `codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY"` 依次签名内置 `melon-doc` 二进制与 `MelonDoc.app`。
2. 打包为 DMG 后通过 `xcrun notarytool submit` 提交公证，并使用 `xcrun stapler staple` 装订公证票据。
3. 使用 `spctl --assess --type execute -vv dist/MelonDoc.app` 核验 Gatekeeper 放行状态。

## 4. CI 说明

`.github/workflows/ci.yml` 在 PR 与 `main` 分支推送时运行 macOS 构建与 `swift test`，确保核心库、CLI 与桌面端目标均可正常编译且测试全绿。
