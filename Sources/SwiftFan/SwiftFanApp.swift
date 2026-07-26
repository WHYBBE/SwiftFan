import SwiftUI
import AppKit

/// SPM 启动入口。
/// - `@main` 必须在可执行 target 的源码中唯一存在
/// - 使用 `NSApplicationDelegateAdaptor` 管理菜单栏（SPM 无 Xcode App 模板的默认生命周期）
/// - 构建：`swift build -c release`
/// - 运行：`.build/release/SwiftFan`（建议用脚本打包为 .app）
@main
struct SwiftFanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // 主窗口由 AppDelegate 手动管理，这里提供 Settings 场景占位，
        // 并隐藏默认的 WindowGroup 避免 SPM 下多窗口冲突。
        Settings {
            SettingsView(controller: FanController.shared)
                .frame(width: 420, height: 360)
        }
    }
}
