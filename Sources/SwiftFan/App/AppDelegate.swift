import AppKit
import SwiftUI

/// SPM 可执行目标下，用 AppDelegate 管理菜单栏与主窗口生命周期。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindow: NSWindow?
    private var controller: FanController { FanController.shared }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupPopover()

        // 首次启动打开主窗口，便于用户发现
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.showMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 退出时尽量交还系统控制，避免风扇卡在强制转速
        if !controller.isDemoMode {
            SMCService.shared.releaseAllFans()
        }
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem?.button else { return }

        button.image = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: "SwiftFan")
        button.imagePosition = .imageLeading
        button.action = #selector(togglePopover)
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // 周期性更新菜单栏标题
        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateStatusTitle()
            }
        }
        Task { @MainActor in
            updateStatusTitle()
        }
    }

    @MainActor
    private func updateStatusTitle() {
        guard let button = statusItem?.button else { return }
        if let temp = controller.primaryTemperature {
            button.title = String(format: " %.0f°", temp)
        } else {
            button.title = ""
        }
    }

    // MARK: - Popover (菜单栏面板)

    private func setupPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 280, height: 320)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarView(
                controller: controller,
                openMainWindow: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.showMainWindow()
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

        // 右键：直接打开主窗口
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
        if !controller.isDemoMode {
            SMCService.shared.releaseAllFans()
        }
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // 关闭主窗口后回到纯菜单栏模式
        NSApp.setActivationPolicy(.accessory)
    }
}
