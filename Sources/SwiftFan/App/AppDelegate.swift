import AppKit
import SwiftUI

/// SPM 可执行目标下，用 AppDelegate 管理菜单栏与主窗口生命周期。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindow: NSWindow?
    private var controller: FanController { FanController.shared }

    private enum Prefs {
        /// 上次退出时主窗口是否处于打开状态；用于下次启动是否显示主窗口
        static let openMainWindowOnLaunch = "openMainWindowOnLaunch"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupPopover()

        let shouldOpenMain = UserDefaults.standard.object(forKey: Prefs.openMainWindowOnLaunch) as? Bool ?? true
        if shouldOpenMain {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.showMainWindow()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Dock 图标点击 / 再次打开应用：始终显示主窗口
        showMainWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 按当前主窗口是否可见写入启动偏好
        let mainVisible = mainWindow?.isVisible == true
        UserDefaults.standard.set(mainVisible, forKey: Prefs.openMainWindowOnLaunch)

        if !controller.isDemoMode {
            SMCService.shared.releaseAllFans()
        }
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem?.button else { return }

        button.action = #selector(togglePopover)
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusItemAppearance()

        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateStatusItemAppearance()
            }
        }
    }

    @MainActor
    private func updateStatusItemAppearance() {
        guard let button = statusItem?.button else { return }
        let mode = controller.menuBarDisplayMode
        let temp = controller.primaryTemperature
        let rpm = controller.primaryFanRPM
        let percent = controller.appliedPercent

        let fanImage = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: "SwiftFan")
        fanImage?.isTemplate = true

        if mode.showsIcon {
            button.image = fanImage
            button.imagePosition = .imageLeading
        } else {
            button.image = nil
            button.imagePosition = .noImage
        }

        switch mode {
        case .iconOnly:
            button.title = ""
        case .iconTemp:
            if let temp {
                button.title = String(format: " %.0f°", temp)
            } else {
                button.title = " —°"
            }
        case .iconRPM:
            if let rpm {
                button.title = String(format: " %.0f", rpm)
            } else {
                button.title = String(format: " %.0f%%", percent)
            }
        case .iconTempRPM:
            let t = temp.map { String(format: "%.0f°", $0) } ?? "—°"
            let r = rpm.map { String(format: "%.0f", $0) } ?? String(format: "%.0f%%", percent)
            button.title = " \(t) \(r)"
        case .tempRPM:
            let t = temp.map { String(format: "%.0f°", $0) } ?? "—°"
            let r = rpm.map { String(format: "%.0f", $0) } ?? String(format: "%.0f%%", percent)
            button.title = "\(t) \(r)"
        }

        // 无图标时略收紧；有文字时用 variable length
        statusItem?.length = NSStatusItem.variableLength
    }

    // MARK: - Popover

    private func setupPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 300, height: 360)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarView(
                controller: controller,
                openMainWindow: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.showMainWindow()
                },
                restart: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.restartApp()
                },
                quit: { [weak self] in
                    self?.quitApp()
                }
            )
        )
        self.popover = popover
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem?.button, let popover else { return }

        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showMainWindow()
            return
        }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // MARK: - Main Window

    func showMainWindow() {
        UserDefaults.standard.set(true, forKey: Prefs.openMainWindowOnLaunch)

        if let window = mainWindow {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let root = ContentView(controller: controller)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hosting
        window.title = "SwiftFan"
        window.titlebarAppearsTransparent = false
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("SwiftFanMainWindow")
        window.delegate = self

        mainWindow = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @MainActor
    private func quitApp() {
        let mainVisible = mainWindow?.isVisible == true
        UserDefaults.standard.set(mainVisible, forKey: Prefs.openMainWindowOnLaunch)

        if !controller.isDemoMode {
            SMCService.shared.releaseAllFans()
        }
        NSApp.terminate(nil)
    }

    /// 重启应用（保留当前「是否显示主窗口」偏好）
    @MainActor
    private func restartApp() {
        let mainVisible = mainWindow?.isVisible == true
        UserDefaults.standard.set(mainVisible, forKey: Prefs.openMainWindowOnLaunch)
        UserDefaults.standard.synchronize()

        if !controller.isDemoMode {
            SMCService.shared.releaseAllFans()
        }

        let path = Bundle.main.executablePath
            ?? CommandLine.arguments.first
            ?? ProcessInfo.processInfo.arguments.first

        guard let path, !path.isEmpty else {
            NSApp.terminate(nil)
            return
        }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        // 稍等当前进程退出后再启动，避免单实例冲突
        let escaped = path.replacingOccurrences(of: "'", with: "'\\''")
        task.arguments = ["-c", "sleep 0.4; exec '\(escaped)'"]
        try? task.run()

        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // 关闭主窗口 → 纯菜单栏模式，并记住下次只启菜单栏
        UserDefaults.standard.set(false, forKey: Prefs.openMainWindowOnLaunch)
        NSApp.setActivationPolicy(.accessory)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: Prefs.openMainWindowOnLaunch)
    }
}
