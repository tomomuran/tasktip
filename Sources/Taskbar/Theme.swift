import AppKit
import SwiftUI

enum Theme {
    // テキストやアイコンの着色用。ダーク側は暗い背景で映えるよう明るめ
    // メニューバーの装飾でも同じ色を使うため NSColor を一次定義にする
    static let accentNSColor = NSColor.dynamic(
        light: NSColor(srgbRed: 0.80, green: 0.28, blue: 0.13, alpha: 1),
        dark: NSColor(srgbRed: 1.0, green: 0.49, blue: 0.32, alpha: 1)
    )

    static let accent = Color(nsColor: accentNSColor)

    // 白文字を載せる塗り用。両モード共通で12pt白文字がWCAG AA(4.5:1)を満たす深さ
    static let accentFill = Color(.sRGB, red: 0.80, green: 0.28, blue: 0.13, opacity: 1)

    static let breakNSColor = NSColor.dynamic(
        light: NSColor(srgbRed: 0.13, green: 0.50, blue: 0.31, alpha: 1),
        dark: NSColor(srgbRed: 0.38, green: 0.78, blue: 0.53, alpha: 1)
    )

    static let breakColor = Color(nsColor: breakNSColor)

    static let cardFill = Color.primary.opacity(0.05)
    static let cardStroke = Color.primary.opacity(0.06)
    static let insetFill = Color.primary.opacity(0.045)
    static let controlFill = Color.primary.opacity(0.06)
    static let hoverFill = Color.primary.opacity(0.08)

    // NSPopover.contentSize と PopoverRootView.frame の両方がこの値を参照する
    static let popoverContentSize = CGSize(width: 860, height: 560)
}

extension NSColor {
    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }
}
