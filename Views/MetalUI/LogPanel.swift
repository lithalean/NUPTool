//
//  LogPanel.swift
//  NUPTool
//
//  A job's output in a dark box: coloured lines in a fixed-width face, wrapped to
//  the box, following the newest line as lines are added. Only the lines in view
//  are drawn, and each line is wrapped once per width, so long logs stay cheap.
//

import AppKit
import MetalUI

@MainActor
final class LogPanel {
    struct Line {
        var text: String
        var color: MUIColor = NXNStyle.text
        var bold = false
    }

    static let font = MUIFont(name: "Menlo-Regular", pointSize: 11)
    static let boldFont = MUIFont(name: "Menlo-Bold", pointSize: 11)
    static let lineHeight: Float = 15

    let id: MUIID
    /// Wrapped lines by index; a different text at an index (a new log) wraps again.
    private var wrapped: [Int: (text: String, parts: [String])] = [:]
    private var wrappedWidth: Float = 0
    private var shownCount = 0

    init(id: MUIID) { self.id = id }

    /// Puts the lines on the pasteboard.
    static func copy(_ lines: [Line]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.map(\.text).joined(separator: "\n"), forType: .string)
    }

    func widgets(_ lines: [Line], in rect: MUIRect, context: MUIContext) -> [any MUIWidget] {
        var out: [any MUIWidget] = [NXNFill(id: MUIID(id.raw + ".back"), frame: rect, color: MUIColor(r: 0, g: 0, b: 0, a: 0.3),
                                            cornerRadius: 8, borderWidth: 1, borderColor: NXNStyle.separator)]
        let inner = rect.insetBy(dx: 10, dy: 8)
        if inner.width != wrappedWidth { wrapped.removeAll(); wrappedWidth = inner.width }

        var rows: [(line: Line, text: String)] = []
        rows.reserveCapacity(lines.count)
        for (i, line) in lines.enumerated() {
            let parts: [String]
            if let cached = wrapped[i], cached.text == line.text { parts = cached.parts }
            else {
                let w = MUITextLayout.wrap(line.text, font: line.bold ? Self.boldFont : Self.font, maxWidth: inner.width - 8, context: context)
                parts = w.isEmpty ? [""] : w
                wrapped[i] = (line.text, parts)
            }
            rows += parts.map { (line, $0) }
        }
        let contentHeight = Float(rows.count) * Self.lineHeight + 16

        // New lines: jump to the newest (the content height is set first so the offset isn't clamped to the old one)
        if lines.count != shownCount {
            shownCount = lines.count
            context.scroll.setContentHeight(contentHeight, for: id, viewportHeight: rect.height)
            context.scroll.scroll(id, to: contentHeight - rect.height)
        }

        let key = id.raw
        out.append(MUIScrollView(id: id, frame: rect) { origin in
            var widgets: [any MUIWidget] = []
            let top = origin.y + 8
            let first = max(0, Int((rect.minY - top) / Self.lineHeight))
            let last = min(rows.count, Int((rect.maxY - top) / Self.lineHeight) + 1)
            if first < last {
                for i in first..<last {
                    let row = rows[i]
                    widgets.append(MUIText(id: MUIID("\(key).\(i)"), row.text, font: row.line.bold ? Self.boldFont : Self.font,
                                           position: MUIPoint(x: inner.minX, y: top + Float(i) * Self.lineHeight + Self.lineHeight / 2),
                                           color: row.line.color, hAlign: .leading, vAlign: .center))
                }
            }
            return (widgets, contentHeight)
        })
        return out
    }
}
