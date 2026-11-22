> Vibe Coding而成（DeepSeek V4.1 Flash 1017 / OpenCode）

<p align="center">
  <img src="docs/images/icon.png" width="128" alt="SwiftFan 图标">
</p>

<h1 align="center">SwiftFan</h1>

<p align="center">基于 Swift / SwiftUI 的 macOS 风扇控制工具。</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white" alt="macOS 15+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2ea44f" alt="MIT License"></a>
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

---

## 截图

<p align="center">
  <img src="docs/images/menu-bar-zh.png" width="300" alt="菜单栏面板">
</p>

<p align="center"><em>菜单栏面板 — 模式切换、实时读数与快捷操作</em></p>

<p align="center">
  <img src="docs/images/main-window-zh.png" width="720" alt="主窗口">
</p>

<p align="center"><em>主窗口 — 概览、风扇曲线、传感器与诊断</em></p>

## 功能

- **界面支持中英文** — 跟随系统语言自动切换。
- **菜单栏常驻** — 不打开窗口也能随时查看与控制。
  - 左键点击：快速面板；右键点击：主窗口。
  - 五种显示样式：仅图标、图标 + 温度、图标 + 转速、图标 + 温度 + 转速、温度 + 转速。
  - 可选温度色阶（蓝 / 绿 / 橙 / 红）。
- **温度曲线自动调速** — 根据当前温度插值计算目标转速。
  - 内置预设：静音、均衡、性能。
  - 曲线编辑器支持拖拽控制点，双击画布添加控制点。
  - 超过 3000 RPM 时在图表内联提示，不弹窗打断。
- **手动与系统模式** — 固定转速百分比，或把控制权交还 macOS。
- **实时传感器** — 主温度、每个风扇的转速，以及带色阶的传感器列表。
- **诊断页** — 查看 SMC 数据源、Helper 状态与采样信息。
- **自适应刷新** — 菜单栏收起、菜单栏展开、主窗口分别使用独立刷新间隔，每行均可单独重置。
- **Root Helper** — 一个轻量 LaunchDaemon，通过 Unix socket 写入风扇转速。

## 要求

- macOS 15+
- Swift 6.0+
- Xcode 16+（发布 / Archive）
- 可选：[XcodeGen](https://github.com/yonaskolb/XcodeGen)（重新生成 `.xcodeproj`）

## 开始使用

### SPM（日常调试）

```bash
git clone https://github.com/whynbnb/SwiftFan.git
cd SwiftFan

./scripts/run.sh               # 构建并启动
./scripts/install-helper.sh    # 安装 root Helper（写风扇转速必需）
./scripts/package-app.sh       # 打包简易 .app → dist/
```

或手动构建：

```bash
swift build -c release
.build/release/SwiftFan
```

### Xcode（发布）

```bash
./scripts/generate-xcode.sh    # 首次，或修改 project.yml 后
open SwiftFan.xcodeproj
# Scheme: SwiftFan → Product → Archive

# 或命令行 Archive 到 dist/
./scripts/archive-xcode.sh
```

### 双轨工程结构

| 用途 | 方式 |
|------|------|
| **快速调试** | SPM：`swift build` / `./scripts/run.sh` |
| **发布打包** | Xcode：`SwiftFan.xcodeproj` → Archive |

源码均在 `Sources/`，两边共用。Xcode 工程由根目录 `project.yml` 生成。

### 为什么写入需要 Helper？

本机实测：用户态写 `F0Md` / `F0Tg` 返回 `kIOReturnNotPrivileged`（`0xe00002c1`）。

SwiftFan 提供 `SwiftFanHelper`：安装后作为 LaunchDaemon 监听 `/var/run/swiftfan.sock`，主程序经 socket 下发 `SET` / `RELEASE`。这与 iStat Menus 等工具的思路一致。

应用内：**设置 → 写入权限 → 安装 Helper…**（会弹出系统管理员密码框）。

## 使用

| 操作 | 说明 |
|------|------|
| 左键菜单栏图标 | 弹出快速面板 |
| 右键菜单栏图标 | 打开主窗口 |
| 自动曲线 | 按温度插值目标转速 % |
| 手动 | 固定转速百分比 |
| 系统默认 | 释放 SMC 强制控制，交还 macOS |

主窗口 → **曲线**：拖拽控制点编辑温度–转速曲线；双击画布添加点；选中控制点后可用滑条微调。

### 预设曲线

| 名称 | 特点 |
|------|------|
| 静音 | 高温才明显提速 |
| 均衡 | 默认推荐 |
| 性能 | 更早、更高转速 |

可在主窗口自由增删改曲线，设置会写入 `UserDefaults`。

### SPM 启动说明

SPM 的 `executableTarget` **不会**自动生成 `.app` 包，因此本项目：

1. 使用 `@main` + `App` + `NSApplicationDelegateAdaptor`
2. 在 `AppDelegate` 中手动创建 **NSStatusItem** 与 **NSWindow**
3. 关闭主窗口后切回 `.accessory`；打开窗口时切 `.regular`
4. 调试可用 `scripts/package-app.sh` 打简易包；正式发布用 Xcode Archive

## 架构

```
Sources/SwiftFan/
├── SwiftFanApp.swift          # @main 入口
├── App/AppDelegate.swift      # 菜单栏、窗口与主菜单
├── Models/                    # FanCurve / FanInfo
├── Services/
│   ├── SMCService.swift       # IOKit AppleSMC
│   ├── HelperClient.swift     # Helper 安装与 socket 通信
│   └── FanController.swift    # 轮询与控制逻辑
└── Views/                     # SwiftUI 界面
```

## 重要限制

1. **Apple Silicon**：读取温度通常可用；**写入风扇转速常被系统限制**，失败时界面仍可配置曲线并提示错误。
2. **Intel**：通过 SMC 写 `F0Md` / `F0Tg` 在多数机型可用，有时需 `sudo`。
3. 无法连接 SMC 时自动进入 **演示模式**（模拟温度波动，便于开发 UI）。
4. 退出应用时会尝试 `releaseAllFans()`，把控制权交还系统。

## 许可

[MIT](LICENSE) © 2026 0x574859

SwiftFan 会写入 SMC 风扇控制，请自行承担硬件风险，并合理设置转速上限。
