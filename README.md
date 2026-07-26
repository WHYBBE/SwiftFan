# SwiftFan

基于 **Swift / SwiftUI / SPM** 的 macOS 风扇控制工具。

- 菜单栏常驻 + 主窗口双模式
- 按温度曲线自动调节风扇转速
- 手动转速 / 恢复系统控制
- 温度与风扇传感器读数

## 要求

- macOS 13+
- Swift 5.9+
- Xcode Command Line Tools（或完整 Xcode）

## SPM 启动说明

SPM 的 `executableTarget` **不会**自动生成 `.app` 包，也没有 Xcode App 模板的 `Info.plist` / 生命周期。本项目因此：

1. 使用 `@main` + `App` + `NSApplicationDelegateAdaptor`
2. 在 `AppDelegate` 中手动创建 **NSStatusItem（菜单栏）** 与 **NSWindow（主窗口）**
3. 关闭主窗口后切回 `.accessory`（纯菜单栏）；打开窗口时切 `.regular`
4. 可用 `scripts/package-app.sh` 打包成简易 `.app`

## 构建与运行

```bash
# 编译并运行（读温度/风扇）
./scripts/run.sh

# 安装 root Helper（写风扇，与 iStat Menus 同思路，需管理员密码）
./scripts/install-helper.sh

# 打包 .app（含 SwiftFanHelper）
./scripts/package-app.sh
open dist/SwiftFan.app
```

或：

```bash
swift build -c release
.build/release/SwiftFan
```

### 为什么写入需要 Helper？

本机实测：用户态写 `F0Md` / `F0Tg` 返回 `kIOReturnNotPrivileged`（`0xe00002c1`）。  
iStat Menus 通过 `/Library/.../com.bjango.istatmenus.daemon`（LaunchDaemon + root）写 SMC。  
SwiftFan 同样提供 `SwiftFanHelper`：安装后监听 `/var/run/swiftfan.sock`，主程序经 socket 下发 `SET` / `RELEASE`。

应用内：**设置 → 写入权限 → 安装 Helper…**（会弹出系统管理员密码框）。

## 使用

| 操作 | 说明 |
|------|------|
| 左键菜单栏图标 | 弹出快速面板 |
| 右键菜单栏图标 | 打开主窗口 |
| 自动曲线 | 按温度插值目标转速 % |
| 手动 | 固定转速百分比 |
| 系统默认 | 释放 SMC 强制控制 |

主窗口 → **曲线**：拖拽控制点编辑温度–转速曲线；双击画布添加点。

## 架构

```
Sources/SwiftFan/
├── SwiftFanApp.swift          # @main 入口
├── App/AppDelegate.swift      # 菜单栏 + 主窗口
├── Models/                    # FanCurve / FanInfo
├── Services/
│   ├── SMCService.swift       # IOKit AppleSMC
│   └── FanController.swift    # 轮询与控制逻辑
└── Views/                     # SwiftUI 界面
```

## 重要限制

1. **Apple Silicon**：读取温度通常可用；**写入风扇转速常被系统限制**，可能需要第三方内核扩展或无法写入。失败时界面仍可配置曲线，并提示错误。
2. **Intel**：通过 SMC 写 `F0Md` / `F0Tg` 在多数机型可用，有时需 `sudo`。
3. 无法连接 SMC 时自动进入 **演示模式**（模拟温度波动，便于开发 UI）。
4. 退出应用时会尝试 `releaseAllFans()`，把控制权交还系统。

## 预设曲线

| 名称 | 特点 |
|------|------|
| 静音 | 高温才明显提速 |
| 均衡 | 默认推荐 |
| 性能 | 更早、更高转速 |

可在主窗口自由增删改曲线，设置会写入 `UserDefaults`。

## 许可

MIT — 请自行承担硬件风险，合理设置转速上限。
