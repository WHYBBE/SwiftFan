import AppKit
import SwiftUI
import Combine

/// SPM 可执行目标下，用 AppDelegate 管理菜单栏与主窗口生命周期。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var statusItemTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var controller: FanController { FanController.shared }

    private enum Prefs {
        /// 上次退出时主窗口是否处于打开状态；用于下次启动是否显示主窗口
        static let openMainWindowOnLaunch = "openMainWindowOnLaunch"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupPopover()
        setupMainMenu()
        observeControllerChanges()

        let shouldOpenMain = UserDefaults.standard.object(forKey: Prefs.openMainWindowOnLaunch) as? Bool ?? true
        if shouldOpenMain {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.showMainWindow()
            }
        }
    }

    /// 构建最小主菜单，提供系统「关于 SwiftFan / 设置 / 退出」
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App 菜单
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        let aboutItem = NSMenuItem(
            title: String(localized: "关于 SwiftFan"),
            action: #selector(showAboutPanel),
            keyEquivalent: ""
        )
        aboutItem.target = self
        appMenu.addItem(aboutItem)

        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: String(localized: "设置…"),
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)

        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: String(localized: "退出 SwiftFan"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenu.addItem(quitItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func showAboutPanel() {
        AppAbout.show()
    }

    @objc private func showSettings() {
        AppSettings.open()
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

        statusItemTimer?.invalidate()
        statusItemTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateStatusItemAppearance()
            }
        }
    }

    /// 设置变更时立刻刷新菜单栏（不等 1s 轮询）
    private func observeControllerChanges() {
        cancellables.removeAll()

        Publishers.CombineLatest4(
            controller.$menuBarDisplayMode,
            controller.$menuBarColorTemperature,
            controller.$primaryTemperature,
            controller.$appliedPercent
        )
        .combineLatest(controller.$fans)
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.updateStatusItemAppearance()
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .swiftFanPreferencesDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
            }
            .store(in: &cancellables)
    }

    @MainActor
    func updateStatusItemAppearance() {
        guard let button = statusItem?.button else { return }
        let mode = controller.menuBarDisplayMode
        let temp = controller.primaryTemperature
        let rpm = controller.primaryFanRPM
        let percent = controller.appliedPercent
        let colorTemp = controller.menuBarColorTemperature

        // 统一自绘，保证彩色/非彩色位置一致；非彩色为 template 随菜单栏反色
        button.title = ""
        button.attributedTitle = NSAttributedString(string: "")
        button.contentTintColor = nil
        button.imagePosition = .imageOnly
        button.image = StatusItemRenderer.render(
            mode: mode,
            temperature: temp,
            rpm: rpm,
            percent: percent,
            colorTemperature: colorTemp
        )
        statusItem?.length = NSStatusItem.variableLength
    }

    /// 打开设置窗口（accessory 模式下系统 Settings 场景常失效，改为自建窗口）
    @MainActor
    func showSettingsWindow() {
        popover?.performClose(nil)
        // 设置窗口不抢主窗口刷新档；关闭弹层后按主窗口是否可见回落
        if mainWindow?.isVisible == true {
            controller.setUIActivity(.mainWindow)
        } else {
            controller.setUIActivity(.background)
        }

        if let window = settingsWindow {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let root = PreferencesView(controller: controller)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hosting
        window.title = String(localized: "SwiftFan 设置")
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("SwiftFanSettingsWindow")
        window.delegate = self

        settingsWindow = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Popover

    private func setupPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 340, height: 380)
        popover.delegate = self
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
            if mainWindow?.isVisible == true {
                controller.setUIActivity(.mainWindow)
            } else {
                controller.setUIActivity(.background)
            }
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            if mainWindow?.isVisible != true {
                controller.setUIActivity(.menuBarPopover)
            }
        }
    }

    // MARK: - Main Window

    func showMainWindow() {
        UserDefaults.standard.set(true, forKey: Prefs.openMainWindowOnLaunch)
        popover?.performClose(nil)
        controller.setUIActivity(.mainWindow)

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
        controller.setUIActivity(.mainWindow)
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
        guard let window = notification.object as? NSWindow else { return }

        if window === settingsWindow {
            if mainWindow?.isVisible == true {
                controller.setUIActivity(.mainWindow)
            } else {
                controller.setUIActivity(.background)
                NSApp.setActivationPolicy(.accessory)
            }
            return
        }

        if window === mainWindow {
            UserDefaults.standard.set(false, forKey: Prefs.openMainWindowOnLaunch)
            if settingsWindow?.isVisible == true {
                controller.setUIActivity(.background)
            } else {
                controller.setUIActivity(.background)
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === mainWindow {
            UserDefaults.standard.set(true, forKey: Prefs.openMainWindowOnLaunch)
            controller.setUIActivity(.mainWindow)
        }
    }
}

extension AppDelegate: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        if mainWindow?.isVisible == true {
            controller.setUIActivity(.mainWindow)
        } else {
            controller.setUIActivity(.background)
        }
    }

    func popoverWillShow(_ notification: Notification) {
        if mainWindow?.isVisible != true {
            controller.setUIActivity(.menuBarPopover)
        }
    }
}
