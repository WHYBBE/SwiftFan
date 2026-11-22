import Foundation
import AppKit

/// 与 root 守护进程 SwiftFanHelper 通信（Unix socket）。
enum HelperClient {
    static let socketPath = "/var/run/swiftfan.sock"
    static let helperLabel = "me.whynbnb.SwiftFan.helper"
    static let helperInstallPath = "/Library/PrivilegedHelperTools/me.whynbnb.SwiftFan.helper"
    static let plistPath = "/Library/LaunchDaemons/me.whynbnb.SwiftFan.helper.plist"

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: helperInstallPath)
            && FileManager.default.fileExists(atPath: plistPath)
    }

    static var isRunning: Bool {
        send("PING")?.hasPrefix("OK") == true
    }

    @discardableResult
    static func send(_ command: String) -> String? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        _ = socketPath.withCString { src in
            withUnsafeMutablePointer(to: &addr.sun_path) { dst in
                dst.withMemoryRebound(to: CChar.self, capacity: 104) { ptr in
                    strncpy(ptr, src, 103)
                }
            }
        }

        let ok = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard ok == 0 else { return nil }

        let payload = command + "\n"
        payload.withCString { cstr in
            _ = write(fd, cstr, strlen(cstr))
        }

        var buffer = [UInt8](repeating: 0, count: 1024)
        let n = read(fd, &buffer, buffer.count)
        guard n > 0 else { return nil }
        return String(bytes: buffer.prefix(n), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func setFan(index: Int, rpm: Double) -> Bool {
        let response = send("SET \(index) \(Int(rpm))")
        return response?.hasPrefix("OK") == true
    }

    static func releaseFan(index: Int) -> Bool {
        send("RELEASE \(index)")?.hasPrefix("OK") == true
    }

    static func releaseAll() -> Bool {
        send("RELEASEALL")?.hasPrefix("OK") == true
    }

    /// 通过 osascript 请求管理员权限安装 helper（类 iStat 的 privileged daemon）。
    static func installHelper(from helperBinaryURL: URL) -> (Bool, String) {
        let src = helperBinaryURL.path
        guard FileManager.default.fileExists(atPath: src) else {
            return (false, String(format: String(localized: "找不到 helper 二进制：%@\n请先 swift build -c release"), src))
        }

        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(helperLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(helperInstallPath)</string>
                <string>daemon</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>StandardErrorPath</key>
            <string>/var/log/me.whynbnb.SwiftFan.helper.err.log</string>
            <key>StandardOutPath</key>
            <string>/var/log/me.whynbnb.SwiftFan.helper.out.log</string>
        </dict>
        </plist>
        """

        let tmpPlist = FileManager.default.temporaryDirectory.appendingPathComponent("me.whynbnb.SwiftFan.helper.plist")
        do {
            try plist.write(to: tmpPlist, atomically: true, encoding: .utf8)
        } catch {
            return (false, String(format: String(localized: "无法写临时 plist: %@"), error.localizedDescription))
        }

        // shell 脚本：复制 binary + plist，bootstrap launchd
        let script = """
        set -e
        mkdir -p /Library/PrivilegedHelperTools
        cp "\(src)" "\(helperInstallPath)"
        chmod 755 "\(helperInstallPath)"
        chown root:wheel "\(helperInstallPath)"
        cp "\(tmpPlist.path)" "\(plistPath)"
        chmod 644 "\(plistPath)"
        chown root:wheel "\(plistPath)"
        launchctl bootout system/\(helperLabel) 2>/dev/null || true
        launchctl bootstrap system "\(plistPath)"
        launchctl enable system/\(helperLabel)
        launchctl kickstart -k system/\(helperLabel)
        """

        let tmpSh = FileManager.default.temporaryDirectory.appendingPathComponent("swiftfan-install-helper.sh")
        do {
            try script.write(to: tmpSh, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmpSh.path)
        } catch {
            return (false, String(format: String(localized: "无法写安装脚本: %@"), error.localizedDescription))
        }

        let appleScript = """
        do shell script "bash \(tmpSh.path)" with administrator privileges
        """

        var error: NSDictionary?
        if let obj = NSAppleScript(source: appleScript) {
            let result = obj.executeAndReturnError(&error)
            if let error {
                let msg = error[NSAppleScript.errorMessage] as? String ?? "\(error)"
                return (false, msg)
            }
            _ = result
        } else {
            return (false, String(localized: "无法创建 AppleScript"))
        }

        // 等待 socket 就绪
        for _ in 0..<20 {
            if isRunning { return (true, String(localized: "Helper 已安装并运行")) }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return (isInstalled, isRunning
                ? String(localized: "Helper 已运行")
                : String(localized: "已安装但尚未响应，请稍后重试或查看 /var/log/me.whynbnb.SwiftFan.helper.err.log"))
    }

    static func uninstallHelper() -> (Bool, String) {
        let script = """
        set -e
        launchctl bootout system/\(helperLabel) 2>/dev/null || true
        rm -f "\(plistPath)" "\(helperInstallPath)" "\(socketPath)"
        """
        let tmpSh = FileManager.default.temporaryDirectory.appendingPathComponent("swiftfan-uninstall-helper.sh")
        do {
            try script.write(to: tmpSh, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmpSh.path)
        } catch {
            return (false, error.localizedDescription)
        }
        let appleScript = "do shell script \"bash \(tmpSh.path)\" with administrator privileges"
        var error: NSDictionary?
        if let obj = NSAppleScript(source: appleScript) {
            _ = obj.executeAndReturnError(&error)
            if let error {
                return (false, error[NSAppleScript.errorMessage] as? String ?? "\(error)")
            }
        }
        return (true, String(localized: "Helper 已卸载"))
    }

    /// 定位同目录 / build 产物中的 helper
    static func resolveHelperBinary() -> URL? {
        let fm = FileManager.default
        // 1) 与主程序同目录
        if let exec = Bundle.main.executableURL?.deletingLastPathComponent() {
            let candidate = exec.appendingPathComponent("SwiftFanHelper")
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        // 2) 当前进程路径旁
        let argv0 = CommandLine.arguments[0]
        let execURL = URL(fileURLWithPath: argv0).resolvingSymlinksInPath()
        let sibling = execURL.deletingLastPathComponent().appendingPathComponent("SwiftFanHelper")
        if fm.isExecutableFile(atPath: sibling.path) { return sibling }

        // 3) 常见 SPM 路径
        let cwd = fm.currentDirectoryPath
        let candidates = [
            "\(cwd)/.build/release/SwiftFanHelper",
            "\(cwd)/.build/debug/SwiftFanHelper",
            execURL.deletingLastPathComponent().path + "/../SwiftFanHelper"
        ]
        for path in candidates {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            if fm.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }
}
