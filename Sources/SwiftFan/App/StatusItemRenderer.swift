import AppKit

/// 菜单栏状态项：统一自绘，彩色/非彩色布局一致。
enum StatusItemRenderer {
    static func render(
        mode: MenuBarDisplayMode,
        temperature: Double?,
        rpm: Double?,
        percent: Double,
        colorTemperature: Bool
    ) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)

        let tempText = temperature.map { String(format: "%.0f°", $0) } ?? "—°"
        let rpmText = rpm.map { String(format: "%.0f", $0) } ?? String(format: "%.0f%%", percent)

        let bodyColor: NSColor = colorTemperature ? .labelColor : .black
        let tempColor: NSColor = {
            guard colorTemperature, let temperature else { return bodyColor }
            return TemperatureColorBand.band(for: temperature).nsColor
        }()
        let iconTint: NSColor = {
            if colorTemperature, let temperature {
                return TemperatureColorBand.band(for: temperature).nsColor
            }
            return .black
        }()

        let showIcon = mode.showsIcon
        let title = makeTitle(
            mode: mode,
            tempText: tempText,
            rpmText: rpmText,
            font: font,
            tempColor: tempColor,
            bodyColor: bodyColor
        )

        // 菜单栏按钮内容区高度约 22；保持图标与文字同一中线
        let height: CGFloat = 22
        let iconSide: CGFloat = 16
        let gap: CGFloat = (showIcon && title.length > 0) ? 4 : 0

        let textSize: CGSize = {
            guard title.length > 0 else { return .zero }
            return title.boundingRect(
                with: NSSize(width: 500, height: height),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).integral.size
        }()

        let width = (showIcon ? iconSide : 0) + gap + textSize.width
        let canvas = NSSize(width: max(1, width), height: height)

        // flipped: true → y=0 在顶部，与 UIKit 一致，居中更直观
        let image = NSImage(size: canvas, flipped: true) { rect in
            var x: CGFloat = 0

            if showIcon {
                if let symbol = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(symbolConfig) {
                    let iconRect = NSRect(
                        x: x,
                        y: (height - iconSide) / 2,
                        width: iconSide,
                        height: iconSide
                    )
                    drawTintedSymbol(symbol, in: iconRect, tint: iconTint, flipped: true)
                }
                x += iconSide + gap
            }

            if title.length > 0 {
                let textRect = NSRect(
                    x: x,
                    y: (height - textSize.height) / 2,
                    width: textSize.width + 1,
                    height: textSize.height
                )
                title.draw(
                    with: textRect,
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                )
            }
            return true
        }

        image.isTemplate = !colorTemperature
        return image
    }

    private static func makeTitle(
        mode: MenuBarDisplayMode,
        tempText: String,
        rpmText: String,
        font: NSFont,
        tempColor: NSColor,
        bodyColor: NSColor
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let pad = (mode.showsIcon && mode != .iconOnly) ? " " : ""

        switch mode {
        case .iconOnly:
            break
        case .iconTemp:
            result.append(piece(pad + tempText, font: font, color: tempColor))
        case .iconRPM:
            result.append(piece(pad + rpmText, font: font, color: bodyColor))
        case .iconTempRPM:
            result.append(piece(pad, font: font, color: bodyColor))
            result.append(piece(tempText, font: font, color: tempColor))
            result.append(piece(" ", font: font, color: bodyColor))
            result.append(piece(rpmText, font: font, color: bodyColor))
        case .tempRPM:
            result.append(piece(tempText, font: font, color: tempColor))
            result.append(piece(" ", font: font, color: bodyColor))
            result.append(piece(rpmText, font: font, color: bodyColor))
        }
        return result
    }

    private static func piece(_ string: String, font: NSFont, color: NSColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color
        ])
    }

    private static func drawTintedSymbol(
        _ symbol: NSImage,
        in rect: NSRect,
        tint: NSColor,
        flipped: Bool
    ) {
        let img = symbol.copy() as! NSImage
        img.size = rect.size
        img.isTemplate = true

        let offscreen = NSImage(size: rect.size, flipped: flipped) { r in
            img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
            tint.set()
            r.fill(using: .sourceAtop)
            return true
        }
        offscreen.isTemplate = false
        offscreen.draw(in: rect)
    }
}
