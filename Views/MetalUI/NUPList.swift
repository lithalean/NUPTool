//
//  NUPList.swift
//  NUPTool
//
//  Rows grouped in cards under section headings, drawn with MetalUI: NXNative's
//  settings list (NXNative/GameUI/Shared/NXNSettingsList.swift) with the
//  launcher's own settings left out, desktop sizes only, and the rows this app
//  needs added: a path with buttons beside it, a game file, a notice, a status
//  (a Setup check, an Xbox 360 title).
//

import Foundation
import MetalUI

/// One row (or heading, or note) of the list.
enum NUPItem {
    /// A trailing button in a path row.
    struct Action {
        var title: String
        var enabled = true
        var run: () -> Void
    }

    /// A section heading above a card.
    case header(String)
    /// Small text under a card; `color` nil = secondary.
    case footer(String, color: MUIColor? = nil)
    /// A coloured message in a card of its own (a missing requirement).
    case notice(id: String, text: String, color: MUIColor)
    /// A button row.
    case button(id: String, title: String, role: NXNRole, enabled: Bool, action: () -> Void)
    /// A label and its value.
    case value(id: String, label: String, value: String)
    /// A switch.
    case toggle(id: String, label: String, note: String, isOn: Bool, enabled: Bool, action: () -> Void)
    /// A one-line text entry.
    case field(id: String, label: String, note: String, text: String, placeholder: String, enabled: Bool, onChange: (String) -> Void)
    /// A label, a path (middle-truncated; red when `missing`) and buttons after it.
    case path(id: String, label: String, path: String, missing: Bool, actions: [Action])
    /// A game file: its name, what it holds (or its error), its role in the NUP, and a remove button.
    case file(id: String, name: String, detail: String, warning: Bool, role: String, roleWarning: Bool, removable: Bool, remove: () -> Void)
    /// A line under a status row's title.
    struct Detail {
        var text: String
        var mono = false
        var color: MUIColor = NXNStyle.secondary
    }

    /// Work in progress (a spinner and what it is doing).
    case progress(id: String, text: String)
    /// A glyph, a title with lines under it, a tag and buttons on the right (a Setup check, an Xbox 360 title).
    case status(id: String, glyph: String, glyphColor: MUIColor, title: String, details: [Detail], tag: String, tagColor: MUIColor, actions: [Action])
}

@MainActor
struct NUPList {
    let metrics = NXNMetrics.desktop
    let interaction: NXNInteraction
    /// false while a modal is up: rows draw but take no focus or clicks.
    var interactive: Bool

    static let warning = MUIColor(r: 1.0, g: 0.62, b: 0.2)
    static let error = NXNStyle.destructive
    static let success = MUIColor(r: 0.3, g: 0.82, b: 0.45)

    /// File details: title IDs and versions line up in a fixed-width face.
    static let mono = MUIFont(name: "Menlo-Regular", pointSize: 11)

    private var fieldHeight: Float { 24 }
    private var hpad: Float { 14 }
    private var buttonHeight: Float { 22 }
    private var buttonFont: MUIFont { .system(pointSize: 12) }

    // MARK: Geometry

    private func noteLines(_ text: String, width: Float, font: MUIFont, context: MUIContext) -> [String] {
        text.isEmpty ? [] : MUITextLayout.wrap(text, font: font, maxWidth: max(width, 60), context: context)
    }

    private func roleWidth(_ role: String, context: MUIContext) -> Float {
        role.isEmpty ? 0 : context.measureText(role, .system(pointSize: 11, weight: .semibold)) + 10
    }

    /// A file row's detail runs from the name's left edge to the role.
    private func fileDetailWidth(_ role: String, rowWidth: Float, context: MUIContext) -> Float {
        rowWidth - hpad * 2 - 22 - roleWidth(role, context: context) - 30
    }

    private func rowHeight(_ item: NUPItem, rowWidth: Float, context: MUIContext) -> Float {
        let pad = metrics.rowPadding
        switch item {
        case .button, .progress, .value, .path:
            return metrics.rowMinHeight
        case .notice(_, let text, _):
            let lines = noteLines(text, width: rowWidth - hpad * 2 - 22, font: metrics.labelFont, context: context)
            return max(pad * 2 + Float(lines.count) * metrics.labelLine, metrics.rowMinHeight)
        case .toggle(_, _, let note, _, _, _):
            let lines = noteLines(note, width: rowWidth - hpad * 2 - metrics.toggle.width - 10, font: metrics.noteFont, context: context)
            return max(pad * 2 + metrics.labelLine + (lines.isEmpty ? 0 : 2 + Float(lines.count) * metrics.noteLine), metrics.rowMinHeight)
        case .field(_, _, let note, _, _, _, _):
            let lines = noteLines(note, width: rowWidth - hpad * 2, font: metrics.noteFont, context: context)
            return pad * 2 + metrics.labelLine + (lines.isEmpty ? 0 : 2 + Float(lines.count) * metrics.noteLine) + 8 + fieldHeight
        case .file(_, _, let detail, let warning, let role, _, _, _):
            let font = warning ? metrics.noteFont : Self.mono
            let lines = noteLines(detail, width: fileDetailWidth(role, rowWidth: rowWidth, context: context), font: font, context: context)
            return max(pad * 2 + metrics.labelLine + 2 + Float(max(lines.count, 1)) * metrics.noteLine, metrics.rowMinHeight)
        case .status(_, _, _, _, let details, let tag, _, let actions):
            let width = statusDetailWidth(tag: tag, actions: actions, rowWidth: rowWidth, context: context)
            let lines = details.reduce(0) { $0 + noteLines($1.text, width: width, font: $1.mono ? Self.mono : metrics.noteFont, context: context).count }
            return max(pad * 2 + metrics.labelLine + (lines == 0 ? 0 : 2 + Float(lines) * metrics.noteLine), metrics.rowMinHeight)
        case .header, .footer:
            return 0
        }
    }

    private func actionsWidth(_ actions: [NUPItem.Action], context: MUIContext) -> Float {
        actions.reduce(0) { $0 + context.measureText($1.title, buttonFont) + 22 + 8 }
    }

    /// A status row's details run from the title's left edge to the tag and buttons.
    private func statusDetailWidth(tag: String, actions: [NUPItem.Action], rowWidth: Float, context: MUIContext) -> Float {
        rowWidth - hpad * 2 - 22 - roleWidth(tag, context: context) - actionsWidth(actions, context: context) - 10
    }

    // MARK: Content

    /// The list's rows from `origin` down, `width` wide, and their total height (for MUIScrollView).
    func content(_ items: [NUPItem], origin: MUIPoint, width: Float, context: MUIContext) -> (widgets: [any MUIWidget], height: Float) {
        var out: [any MUIWidget] = []
        let inset = metrics.inset
        let cardWidth = width - inset * 2
        var y = origin.y + 6
        var i = 0
        var card = 0
        while i < items.count {
            switch items[i] {
            case .header(let title):
                y += 10
                out.append(MUIText(id: MUIID("list.header.\(i)"), title.uppercased(), font: metrics.headerFont,
                                   position: MUIPoint(x: origin.x + inset + hpad, y: y), color: NXNStyle.secondary,
                                   hAlign: .leading, vAlign: .top))
                y += metrics.header * 1.3 + 6
                i += 1
                continue
            case .footer(let text, let color):
                let lines = noteLines(text, width: cardWidth - hpad * 2, font: metrics.noteFont, context: context)
                y -= 2
                out.append(MUIMultilineText(id: MUIID("list.footer.\(i)"), text,
                                            frame: MUIRect(x: origin.x + inset + hpad, y: y, width: cardWidth - hpad * 2, height: Float(lines.count) * metrics.noteLine),
                                            font: metrics.noteFont, color: color ?? NXNStyle.secondary, lineHeight: metrics.noteLine))
                y += Float(lines.count) * metrics.noteLine + 6
                i += 1
                continue
            default:
                break
            }
            // One card: the rows up to the next heading or note
            var rows: [(index: Int, item: NUPItem)] = []
            while i < items.count {
                if case .header = items[i] { break }
                if case .footer = items[i] { break }
                rows.append((i, items[i]))
                i += 1
            }
            let heights = rows.map { rowHeight($0.item, rowWidth: cardWidth, context: context) }
            let total = heights.reduce(0, +)
            let cardRect = MUIRect(x: origin.x + inset, y: y, width: cardWidth, height: total)
            out.append(NXNFill(id: MUIID("list.card.\(card)"), frame: cardRect, color: NXNStyle.card, cornerRadius: metrics.cardRadius))
            var rowY = y
            for (n, row) in rows.enumerated() {
                let r = MUIRect(x: cardRect.minX, y: rowY, width: cardWidth, height: heights[n])
                let radius: Float = rows.count == 1 ? metrics.cardRadius : (n == 0 || n == rows.count - 1 ? metrics.cardRadius * 0.6 : 0)
                out += self.row(row.item, key: "list.row.\(row.index)", frame: r, radius: radius, context: context)
                if n < rows.count - 1 {
                    out.append(NXNFill(id: MUIID("list.sep.\(row.index)"), frame: MUIRect(x: r.minX + 14, y: r.maxY - context.pixel, width: r.width - 14, height: context.pixel),
                                       color: NXNStyle.separator))
                }
                rowY += heights[n]
            }
            let footerNext = i < items.count && { if case .footer = items[i] { return true }; return false }()
            y += total + (footerNext ? 8 : 12)
            card += 1
        }
        return (out, y - origin.y + 12)
    }

    // MARK: Rows

    private func row(_ item: NUPItem, key: String, frame r: MUIRect, radius: Float, context: MUIContext) -> [any MUIWidget] {
        var out: [any MUIWidget] = []
        let id = MUIID(key)
        let pad = metrics.rowPadding
        let textX = r.minX + hpad
        let rightX = r.maxX - hpad

        func rowButton(enabled: Bool, action: @escaping () -> Void) {
            out.append(NXNButton(id: id, frame: r, title: nil, kind: .row, cornerRadius: radius, enabled: enabled, interactive: interactive, action: action))
        }
        func label(_ text: String, dim: Bool, width: Float) {
            out.append(MUIText(id: MUIID(key + ".label"), text, font: metrics.labelFont,
                               in: MUIRect(x: textX, y: r.minY + pad, width: width, height: metrics.labelLine),
                               color: dim ? NXNStyle.text.opacity(0.4) : NXNStyle.text))
        }
        func note(_ text: String, x: Float, width: Float, font: MUIFont, color: MUIColor) {
            let lines = noteLines(text, width: width, font: font, context: context)
            guard !lines.isEmpty else { return }
            out.append(MUIMultilineText(id: MUIID(key + ".note"), text,
                                        frame: MUIRect(x: x, y: r.minY + pad + metrics.labelLine + 2, width: width, height: Float(lines.count) * metrics.noteLine),
                                        font: font, color: color, lineHeight: metrics.noteLine))
        }

        switch item {
        case .notice(_, let text, let color):
            out.append(MUIText(id: MUIID(key + ".icon"), "⚠", font: .system(pointSize: metrics.label, weight: .bold),
                               in: MUIRect(x: textX, y: r.minY + pad, width: 18, height: metrics.labelLine), color: color))
            let lines = noteLines(text, width: r.width - hpad * 2 - 22, font: metrics.labelFont, context: context)
            out.append(MUIMultilineText(id: MUIID(key + ".text"), text,
                                        frame: MUIRect(x: textX + 22, y: r.minY + pad, width: r.width - hpad * 2 - 22, height: Float(lines.count) * metrics.labelLine),
                                        font: metrics.labelFont, color: color, lineHeight: metrics.labelLine))

        case .button(_, let title, let role, let enabled, let action):
            rowButton(enabled: enabled, action: action)
            let color = role == .destructive ? NXNStyle.destructive : NXNStyle.accent
            out.append(MUIText(id: MUIID(key + ".title"), title, font: metrics.labelFont, in: r.insetBy(dx: hpad, dy: 0),
                               color: enabled ? color : color.opacity(0.35)))

        case .value(_, let title, let value):
            let valueWidth = min(context.measureText(value, metrics.labelFont), r.width * 0.6)
            label(title, dim: false, width: r.width - hpad * 2 - valueWidth - 10)
            out.append(MUIText(id: MUIID(key + ".value"), value, font: metrics.labelFont,
                               in: MUIRect(x: rightX - valueWidth, y: r.minY + pad, width: valueWidth, height: metrics.labelLine),
                               color: NXNStyle.secondary, alignment: .trailing, truncation: .middle))

        case .toggle(_, let title, let text, let isOn, let enabled, let action):
            rowButton(enabled: enabled, action: action)
            let t = metrics.toggle
            label(title, dim: !enabled, width: r.width - hpad * 2 - t.width - 10)
            note(text, x: textX, width: r.width - hpad * 2 - t.width - 10, font: metrics.noteFont,
                 color: NXNStyle.secondary.opacity(enabled ? 1 : 0.5))
            out.append(NXNSwitch(id: MUIID(key + ".switch"),
                                 frame: MUIRect(x: rightX - t.width, y: r.minY + pad + (metrics.labelLine - t.height) / 2, width: t.width, height: t.height),
                                 isOn: isOn, dim: !enabled))

        case .field(let fid, let title, let text, let value, let placeholder, let enabled, let onChange):
            label(title, dim: !enabled, width: r.width - hpad * 2)
            note(text, x: textX, width: r.width - hpad * 2, font: metrics.noteFont, color: NXNStyle.secondary)
            let fieldRect = MUIRect(x: textX, y: r.maxY - pad - fieldHeight, width: r.width - hpad * 2, height: fieldHeight)
            out.append(NXNTextField(id: MUIID("field." + fid), frame: fieldRect, text: value, placeholder: placeholder, font: metrics.labelFont,
                                    enabled: enabled, interactive: interactive, interaction: interaction, onChange: onChange))

        case .path(let pid, let title, let path, let missing, let actions):
            // Buttons from the right edge leftwards, then the path fills what is left after the label.
            var x = rightX
            for (n, action) in actions.enumerated().reversed() {
                let w = context.measureText(action.title, buttonFont) + 22
                x -= w
                out.append(NXNButton(id: MUIID("path.\(pid).\(n)"), frame: MUIRect(x: x, y: r.midY - buttonHeight / 2, width: w, height: buttonHeight),
                                     title: action.title, kind: .bordered, font: buttonFont, cornerRadius: 6,
                                     enabled: action.enabled, interactive: interactive, action: action.run))
                x -= 8
            }
            let labelWidth: Float = 96
            out.append(MUIText(id: MUIID(key + ".label"), title, font: metrics.labelFont,
                               in: MUIRect(x: textX, y: r.minY, width: labelWidth, height: r.height), color: NXNStyle.text))
            out.append(MUIText(id: MUIID(key + ".path"), path, font: metrics.labelFont,
                               in: MUIRect(x: textX + labelWidth, y: r.minY, width: max(x - textX - labelWidth - 4, 0), height: r.height),
                               color: missing ? Self.error : NXNStyle.secondary, alignment: .trailing, truncation: .middle))

        case .file(let fid, let name, let detail, let warning, let role, let roleWarning, let removable, let remove):
            let iconColor = warning ? Self.warning : NXNStyle.secondary
            out.append(MUIText(id: MUIID(key + ".icon"), warning ? "⚠" : "▤", font: .system(pointSize: metrics.label, weight: .semibold),
                               in: MUIRect(x: textX, y: r.minY + pad, width: 18, height: metrics.labelLine), color: iconColor))
            // Remove (×) at the right edge, the role before it
            // (NXNButton insets its title 10 pt a side, too much for a 20 pt button: the ✕ is drawn on its own.)
            let removeSize: Float = 20
            let removeRect = MUIRect(x: rightX - removeSize, y: r.minY + pad + (metrics.labelLine - removeSize) / 2, width: removeSize, height: removeSize)
            out.append(NXNButton(id: MUIID("file.\(fid).remove"), frame: removeRect, title: nil, kind: .plain, cornerRadius: removeSize / 2,
                                 enabled: removable, interactive: interactive, action: remove))
            out.append(MUIText(id: MUIID(key + ".removeGlyph"), "✕", font: .system(pointSize: 11, weight: .semibold),
                               centeredIn: removeRect, color: NXNStyle.secondary.opacity(removable ? 1 : 0.4)))
            let rw = roleWidth(role, context: context)
            if rw > 0 {
                out.append(MUIText(id: MUIID(key + ".role"), role, font: .system(pointSize: 11, weight: .semibold),
                                   in: MUIRect(x: rightX - removeSize - 8 - rw, y: r.minY + pad, width: rw, height: metrics.labelLine),
                                   color: roleWarning ? Self.warning : NXNStyle.accent, alignment: .trailing))
            }
            let nameX = textX + 22
            let nameWidth = rightX - removeSize - 8 - rw - 10 - nameX
            out.append(MUIText(id: MUIID(key + ".name"), name, font: metrics.labelFont,
                               in: MUIRect(x: nameX, y: r.minY + pad, width: nameWidth, height: metrics.labelLine),
                               color: NXNStyle.text, truncation: .middle))
            note(detail, x: nameX, width: fileDetailWidth(role, rowWidth: r.width, context: context),
                 font: warning ? metrics.noteFont : Self.mono, color: warning ? Self.warning : NXNStyle.secondary)

        case .status(let sid, let glyph, let glyphColor, let title, let details, let tag, let tagColor, let actions):
            out.append(MUIText(id: MUIID(key + ".glyph"), glyph, font: .system(pointSize: metrics.label, weight: .bold),
                               in: MUIRect(x: textX, y: r.minY + pad, width: 18, height: metrics.labelLine), color: glyphColor))
            // Buttons from the right edge leftwards (centred on the title line), the tag before them
            var x = rightX
            for (n, action) in actions.enumerated().reversed() {
                let w = context.measureText(action.title, buttonFont) + 22
                x -= w
                out.append(NXNButton(id: MUIID("status.\(sid).\(n)"), frame: MUIRect(x: x, y: r.minY + pad + (metrics.labelLine - buttonHeight) / 2, width: w, height: buttonHeight),
                                     title: action.title, kind: .bordered, font: buttonFont, cornerRadius: 6,
                                     enabled: action.enabled, interactive: interactive, action: action.run))
                x -= 8
            }
            let tw = roleWidth(tag, context: context)
            if tw > 0 {
                out.append(MUIText(id: MUIID(key + ".tag"), tag, font: .system(pointSize: 11, weight: .semibold),
                                   in: MUIRect(x: x - tw, y: r.minY + pad, width: tw, height: metrics.labelLine), color: tagColor, alignment: .trailing))
                x -= tw + 6
            }
            let titleX = textX + 22
            out.append(MUIText(id: MUIID(key + ".title"), title, font: metrics.labelFont,
                               in: MUIRect(x: titleX, y: r.minY + pad, width: max(x - titleX, 0), height: metrics.labelLine), color: NXNStyle.text))
            let width = statusDetailWidth(tag: tag, actions: actions, rowWidth: r.width, context: context)
            var y = r.minY + pad + metrics.labelLine + 2
            for (n, detail) in details.enumerated() {
                let font = detail.mono ? Self.mono : metrics.noteFont
                let lines = noteLines(detail.text, width: width, font: font, context: context)
                guard !lines.isEmpty else { continue }
                out.append(MUIMultilineText(id: MUIID(key + ".detail.\(n)"), detail.text,
                                            frame: MUIRect(x: titleX, y: y, width: width, height: Float(lines.count) * metrics.noteLine),
                                            font: font, color: detail.color, lineHeight: metrics.noteLine))
                y += Float(lines.count) * metrics.noteLine
            }

        case .progress(_, let text):
            let size = metrics.label + 2
            out.append(MUIActivityIndicator(id: MUIID(key + ".spinner"), frame: MUIRect(x: textX, y: r.midY - size / 2, width: size, height: size)))
            out.append(MUIText(id: MUIID(key + ".title"), text, font: metrics.labelFont,
                               in: MUIRect(x: textX + size + 8, y: r.minY, width: r.width - size - 36, height: r.height), color: NXNStyle.secondary))

        case .header, .footer:
            break
        }
        return out
    }
}

/// The on/off switch drawn in a row (the row takes the click). NXNative's NXNSwitch.
@MainActor
struct NXNSwitch: MUIWidget {
    let id: MUIID
    var frame: MUIRect
    var isOn: Bool
    var dim: Bool

    func emit(into list: inout MUIDrawList, context: MUIContext) {
        let position = context.animate(id, "on", to: isOn ? 1 : 0, curve: .spring(response: 0.25, damping: 0.85))
        let alpha: Float = dim ? 0.4 : 1
        let radius = frame.height / 2
        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: radius,
                                  color: MUIColor(r: 1, g: 1, b: 1, a: 0.18).mixed(with: NXNStyle.toggleOn, amount: position).opacity(alpha)))
        let inset: Float = 2, knob = frame.height - inset * 2
        let knobRect = MUIRect(x: frame.minX + inset + (frame.width - inset * 2 - knob) * position, y: frame.minY + inset, width: knob, height: knob)
        list.addPanel(MUIPanelCmd(rect: knobRect, cornerRadius: knob / 2, color: MUIColor.white.opacity(alpha)))
    }
}
