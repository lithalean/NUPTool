//
//  NXNWidgets.swift
//  NXNative GameUI — copied unchanged into NUPTool (keep in step with NXNative/GameUI/Shared/NXNWidgets.swift)
//
//  The front end's look and the few controls MetalUI does not have: a button
//  that can sit under a modal without taking focus, a slider driven by drags,
//  a one-line text field, and the modal layer (dialogs and option pickers).
//  Everything is drawn by MetalUI in the host's single Metal view.
//

import Foundation
import MetalUI

// MARK: - Style

/// Colors and type for the front end. `touch` sizes suit fingers (iPhone, iPad);
/// `desktop` sizes suit a pointer (the Mac's settings window); `tv` suits a room
/// and the Siri Remote (Apple TV: large type, the focused control lifts and turns
/// white, a row's note shown beside the list instead of under each row).
struct NXNMetrics {
    var label: Float
    var note: Float
    var header: Float
    var rowPadding: Float
    var rowMinHeight: Float
    var toggle: MUISize
    var cardRadius: Float
    var inset: Float
    var sliderHeight: Float
    var tv = false

    static let tv = NXNMetrics(label: 29, note: 23, header: 22, rowPadding: 20, rowMinHeight: 78,
                               toggle: MUISize(width: 72, height: 42), cardRadius: 14, inset: 0, sliderHeight: 52, tv: true)
    static let touch = NXNMetrics(label: 16, note: 13, header: 13, rowPadding: 12, rowMinHeight: 48,
                                  toggle: MUISize(width: 51, height: 31), cardRadius: 12, inset: 16, sliderHeight: 34)
    static let desktop = NXNMetrics(label: 13, note: 11, header: 11, rowPadding: 8, rowMinHeight: 32,
                                    toggle: MUISize(width: 34, height: 20), cardRadius: 8, inset: 14, sliderHeight: 26)

    var labelFont: MUIFont { .system(pointSize: label) }
    var noteFont: MUIFont { .system(pointSize: note) }
    var headerFont: MUIFont { .system(pointSize: header, weight: .semibold) }
    var labelLine: Float { (label * 1.3).rounded() }
    var noteLine: Float { (note * 1.35).rounded() }
}

enum NXNStyle {
    static let background = MUIColor(r: 0.055, g: 0.058, b: 0.066)
    static let card = MUIColor(r: 1, g: 1, b: 1, a: 0.065)
    static let separator = MUIColor(r: 1, g: 1, b: 1, a: 0.08)
    static let text = MUIColor(r: 0.95, g: 0.95, b: 0.96)
    static let secondary = MUIColor(r: 0.92, g: 0.92, b: 0.96, a: 0.55)
    static let accent = MUIColor(r: 0.22, g: 0.52, b: 1.0)
    static let destructive = MUIColor(r: 1.0, g: 0.36, b: 0.33)
    static let focusRing = MUIColor(r: 0.35, g: 0.62, b: 1.0, a: 0.95)
    static let scrim = MUIColor(r: 0, g: 0, b: 0, a: 0.55)
    static let modal = MUIColor(r: 0.11, g: 0.115, b: 0.13)
    static let toggleOn = MUIColor(r: 0.2, g: 0.78, b: 0.35)
    /// Apple TV: a focused control is white with dark text.
    static let focused = MUIColor(r: 1, g: 1, b: 1, a: 0.96)
    static let focusedText = MUIColor(r: 0.07, g: 0.07, b: 0.09)
}

enum NXNRole {
    case normal, primary, cancel, destructive
}

// MARK: - Interaction

/// What the host needs beyond MetalUI's focus engine: the sliders under a
/// finger or pointer (drags), the sliders a d-pad or arrow key steps, and the
/// text field being edited. The scene fills it while it is emitted; the host
/// reads it when input arrives.
@MainActor
final class NXNInteraction {
    struct Drag {
        let id: MUIID
        let rect: MUIRect
        /// Called with the position along the track, 0...1.
        let update: (Float) -> Void
    }

    struct Editing {
        let id: MUIID
        var text: String
        let onChange: (String) -> Void
    }

    private(set) var drags: [Drag] = []
    private(set) var steppers: [MUIID: (Int) -> Void] = [:]
    /// The slider a finger or the mouse holds.
    var activeDrag: Drag?
    private(set) var editing: Editing?
    /// The host shows / hides the keyboard (iOS) or takes key events (Mac).
    var onEditingChange: ((Bool) -> Void)?

    func beginFrame() {
        drags.removeAll(keepingCapacity: true)
        steppers.removeAll(keepingCapacity: true)
    }

    func addDrag(_ drag: Drag) { drags.append(drag) }
    func addStepper(_ id: MUIID, _ step: @escaping (Int) -> Void) { steppers[id] = step }

    /// The slider whose track (with some slack for a finger) holds `point`.
    func drag(at point: MUIPoint, slack: Float) -> Drag? {
        drags.last { $0.rect.insetBy(dx: -slack, dy: -slack).contains(point) }
    }

    func fraction(of point: MUIPoint, in drag: Drag) -> Float {
        guard drag.rect.width > 0 else { return 0 }
        return min(max((point.x - drag.rect.minX) / drag.rect.width, 0), 1)
    }

    /// A left / right move on a focused slider steps it instead of moving focus.
    func step(_ focused: MUIID?, by delta: Int) -> Bool {
        guard let focused, let step = steppers[focused] else { return false }
        step(delta)
        return true
    }

    func beginEditing(id: MUIID, text: String, onChange: @escaping (String) -> Void) {
        editing = Editing(id: id, text: text, onChange: onChange)
        onEditingChange?(true)
    }

    func endEditing() {
        guard editing != nil else { return }
        editing = nil
        onEditingChange?(false)
    }

    func isEditing(_ id: MUIID) -> Bool { editing?.id == id }

    func insert(_ text: String) {
        guard var e = editing else { return }
        e.text += text.replacingOccurrences(of: "\n", with: "")
        editing = e
        e.onChange(e.text)
    }

    func deleteBackward() {
        guard var e = editing, !e.text.isEmpty else { return }
        e.text.removeLast()
        editing = e
        e.onChange(e.text)
    }
}

// MARK: - Fill

/// A plain rounded rectangle (cards, scrims, separators).
@MainActor
struct NXNFill: MUIWidget {
    let id: MUIID
    var frame: MUIRect
    var color: MUIColor
    var cornerRadius: Float = 0
    var borderWidth: Float = 0
    var borderColor: MUIColor = .clear

    func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: cornerRadius, color: color,
                                  borderWidth: borderWidth, borderColor: borderColor))
    }
}

// MARK: - Button

/// A button or a tappable row. Unlike MUIButton it can be drawn without
/// registering (`interactive: false`) so a modal on top keeps the focus.
@MainActor
struct NXNButton: MUIWidget {
    enum Kind { case row, prominent, bordered, plain }

    let id: MUIID
    var frame: MUIRect
    var title: String?
    var kind: Kind = .bordered
    var role: NXNRole = .normal
    var font: MUIFont = .system(pointSize: 15, weight: .semibold)
    var cornerRadius: Float = 10
    var enabled = true
    var interactive = true
    /// Apple TV's focus: the focused button lifts (grows, a shadow) and turns white, its title dark; unfocused it is a
    /// translucent plate (a row: nothing). The remote always shows where the focus is.
    var tvFocus = false
    var action: () -> Void

    func emit(into list: inout MUIDrawList, context: MUIContext) {
        let focus = context.focus
        let live = enabled && interactive
        if live { focus.register(id: id, frame: frame, onActivate: action) }
        if tvFocus { emitTV(into: &list, context: context, live: live); return }
        let hover = context.animate(id, "hover", to: live && focus.isHovered(id) ? 1 : 0, curve: .easeOut(duration: 0.12))
        let pressed = live && focus.isPressed(id)

        var fill: MUIColor
        var foreground = role == .destructive ? NXNStyle.destructive : role == .primary && kind != .prominent ? NXNStyle.accent : NXNStyle.text
        switch kind {
        case .prominent:
            fill = (role == .destructive ? NXNStyle.destructive : NXNStyle.accent).mixed(with: .white, amount: hover * 0.12)
            foreground = .white
        case .bordered:
            fill = MUIColor(r: 1, g: 1, b: 1, a: 0.1 + hover * 0.06)
        case .row, .plain:
            fill = MUIColor(r: 1, g: 1, b: 1, a: hover * 0.06)
        }
        if pressed { fill = fill.mixed(with: .white, amount: 0.15).opacity(max(fill.a, 0.14)) }
        if !enabled { foreground = foreground.opacity(0.35); if kind == .prominent { fill = fill.opacity(0.45) } }

        if fill.a > 0.001 {
            list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: cornerRadius, color: fill))
        }
        if live && focus.focusVisible && focus.isFocused(id) {
            list.addPanel(MUIPanelCmd(rect: frame.insetBy(dx: -2, dy: -2), cornerRadius: cornerRadius + 2,
                                      color: .clear, borderWidth: 2, borderColor: NXNStyle.focusRing))
        }
        if let title, !title.isEmpty {
            MUIText(id: MUIID(id.raw + ".title"), title, font: font,
                    in: frame.insetBy(dx: 10, dy: 0), color: foreground, alignment: kind == .row ? .leading : .center)
                .emit(into: &list, context: context)
        }
    }
}

extension NXNButton {
    /// The Apple TV look (tvFocus).
    fileprivate func emitTV(into list: inout MUIDrawList, context: MUIContext, live: Bool) {
        let on = context.animate(id, "tvfocus", to: live && context.focus.isFocused(id) ? 1 : 0, curve: .spring(response: 0.28, damping: 0.82))
        let lift = frame.insetBy(dx: -min(frame.width * 0.03, 18) * on, dy: -frame.height * 0.07 * on)
        let rest: MUIColor = kind == .row || kind == .plain ? .clear
            : kind == .prominent ? MUIColor(r: 1, g: 1, b: 1, a: 0.22) : MUIColor(r: 1, g: 1, b: 1, a: 0.12)
        var fill = rest.mixed(with: NXNStyle.focused, amount: on)
        if !enabled { fill = fill.opacity(0.5) }
        if on > 0.01 {   // the lift's shadow
            list.addPanel(MUIPanelCmd(rect: MUIRect(x: lift.minX + 4, y: lift.minY + 10 * on, width: lift.width - 8, height: lift.height), cornerRadius: cornerRadius + 4,
                                      color: MUIColor(r: 0, g: 0, b: 0, a: 0.35 * on)))
        }
        if fill.a > 0.001 { list.addPanel(MUIPanelCmd(rect: lift, cornerRadius: cornerRadius * (1 + 0.08 * on), color: fill)) }
        if let title, !title.isEmpty {
            var color = role == .destructive ? NXNStyle.destructive : NXNStyle.text
            color = color.mixed(with: NXNStyle.focusedText, amount: on)
            if !enabled { color = color.opacity(0.4) }
            let size = font.pointSize * (1 + 0.04 * on)
            MUIText(id: MUIID(id.raw + ".title"), title, font: .system(pointSize: size, weight: .semibold),
                    in: lift.insetBy(dx: 20, dy: 0), color: color, alignment: kind == .row ? .leading : .center)
                .emit(into: &list, context: context)
        }
    }
}

// MARK: - Slider

/// A horizontal slider. Dragging anywhere on its track sets it (the host routes
/// the drag through NXNInteraction); a focused slider steps with ← / →.
@MainActor
struct NXNSlider: MUIWidget {
    let id: MUIID
    var frame: MUIRect
    /// 0...1 along the track.
    var fraction: Float
    var enabled = true
    var interactive = true
    let interaction: NXNInteraction
    var set: (Float) -> Void
    var step: (Int) -> Void

    func emit(into list: inout MUIDrawList, context: MUIContext) {
        let live = enabled && interactive
        let knob = min(frame.height, 24)
        let track = MUIRect(x: frame.minX + knob / 2, y: frame.midY - 2, width: max(frame.width - knob, 1), height: 4)
        if live {
            context.focus.register(id: id, frame: frame)
            interaction.addDrag(.init(id: id, rect: track, update: set))
            interaction.addStepper(id, step)
        }
        let alpha: Float = enabled ? 1 : 0.4
        let shown = context.animate(id, "value", to: fraction, curve: .spring(response: 0.18, damping: 1))
        list.addPanel(MUIPanelCmd(rect: track, cornerRadius: 2, color: MUIColor(r: 1, g: 1, b: 1, a: 0.16 * alpha)))
        list.addPanel(MUIPanelCmd(rect: MUIRect(x: track.minX, y: track.minY, width: track.width * shown, height: track.height),
                                  cornerRadius: 2, color: NXNStyle.accent.opacity(alpha)))
        let knobRect = MUIRect(center: MUIPoint(x: track.minX + track.width * shown, y: track.midY),
                               size: MUISize(width: knob, height: knob))
        list.addPanel(MUIPanelCmd(rect: knobRect, cornerRadius: knob / 2, color: MUIColor(r: 0.97, g: 0.97, b: 0.98, a: alpha),
                                  borderWidth: 0.5, borderColor: MUIColor(r: 0, g: 0, b: 0, a: 0.25)))
        if live && context.focus.focusVisible && context.focus.isFocused(id) {
            list.addPanel(MUIPanelCmd(rect: knobRect.insetBy(dx: -3, dy: -3), cornerRadius: knob / 2 + 3,
                                      color: .clear, borderWidth: 2, borderColor: NXNStyle.focusRing))
        }
    }
}

// MARK: - Text field

/// One line of text the player types. Activating it starts editing (the host
/// brings up the keyboard); the text and caret are drawn here.
@MainActor
struct NXNTextField: MUIWidget {
    let id: MUIID
    var frame: MUIRect
    var text: String
    var placeholder: String
    var font: MUIFont
    var enabled = true
    var interactive = true
    let interaction: NXNInteraction
    var onChange: (String) -> Void

    func emit(into list: inout MUIDrawList, context: MUIContext) {
        let editing = interaction.isEditing(id)
        let shown = editing ? (interaction.editing?.text ?? text) : text
        if enabled && interactive {
            let interaction = interaction, id = id, onChange = onChange
            context.focus.register(id: id, frame: frame) {
                if interaction.isEditing(id) { interaction.endEditing() }
                else { interaction.beginEditing(id: id, text: shown, onChange: onChange) }
            }
        }
        list.addPanel(MUIPanelCmd(rect: frame, cornerRadius: 8, color: MUIColor(r: 0, g: 0, b: 0, a: 0.25),
                                  borderWidth: editing ? 1.5 : 1, borderColor: editing ? NXNStyle.accent : NXNStyle.separator))
        let inner = frame.insetBy(dx: 10, dy: 0)
        if shown.isEmpty && !editing {
            MUIText(id: MUIID(id.raw + ".placeholder"), placeholder, font: font, in: inner, color: NXNStyle.secondary.opacity(0.7))
                .emit(into: &list, context: context)
        } else {
            // Long text keeps its end (where the caret is) in view
            let width = context.measureText(shown, font)
            let x = width > inner.width ? inner.maxX - width : inner.minX
            list.pushClip(inner)
            MUIText(id: MUIID(id.raw + ".text"), shown, font: font, position: MUIPoint(x: x, y: inner.midY),
                    color: enabled ? NXNStyle.text : NXNStyle.secondary, hAlign: .leading, vAlign: .center)
                .emit(into: &list, context: context)
            list.popClip()
            if editing {
                let on = Int(context.time * 2) % 2 == 0
                if on {
                    let caretX = min(x + width + 1, inner.maxX)
                    list.addPanel(MUIPanelCmd(rect: MUIRect(x: caretX, y: inner.midY - font.pointSize * 0.62, width: 2,
                                                            height: font.pointSize * 1.24), cornerRadius: 1, color: NXNStyle.accent))
                }
                context.requestRedraw()   // the caret blinks
            }
        }
    }
}

// MARK: - Modal

/// A question or a pick over the screen: a dialog (title, message, buttons) or
/// an option list (one row per option, the current one ticked).
struct NXNModal {
    struct Button {
        var title: String
        var role: NXNRole = .normal
        var action: () -> Void
    }

    struct Option {
        var value: String
        var label: String
    }

    var title: String
    var message: String = ""
    var options: [Option] = []
    var selected: String?
    var choose: ((String) -> Void)?
    var buttons: [Button] = []
    /// What a tap outside, Escape or B does; nil = just close.
    var cancel: (() -> Void)?
}

/// Shows one modal at a time and draws it last, over the screen.
@MainActor
final class NXNModalPresenter {
    private(set) var current: NXNModal?
    /// The card's frame as last drawn: a touch or click outside it cancels.
    private(set) var cardRect: MUIRect?
    var onChange: () -> Void = {}
    /// false: the modal fills a window of its own (the Mac's prompts without the settings window).
    var showsScrim = true

    var isPresented: Bool { current != nil }

    /// Apple TV: the focus goes to the modal (its ticked option, else its first button) on the frame after it appears.
    private var focusPending = false

    func present(_ modal: NXNModal) {
        current = modal
        cardRect = nil
        focusPending = true
        onChange()
    }

    func dismiss() {
        current = nil
        cardRect = nil
        onChange()
    }

    /// Escape, B, or a tap outside the card.
    func cancel() {
        guard let m = current else { return }
        dismiss()
        m.cancel?()
    }

    /// Whether a touch or click at `point` falls outside the card (and so cancels it).
    func isOutside(_ point: MUIPoint) -> Bool {
        guard current != nil, let cardRect else { return false }
        return !cardRect.contains(point)
    }

    func widgets(context: MUIContext, metrics: NXNMetrics) -> [any MUIWidget] {
        guard let m = current else { return [] }
        let view = context.bounds
        let tv = metrics.tv
        let width = min(view.width - 32, tv ? 900 : metrics.label > 14 ? 440 : 380)
        let pad: Float = tv ? 40 : metrics.label > 14 ? 22 : 18
        let inner = width - pad * 2
        let titleFont = MUIFont.system(pointSize: metrics.label + 3, weight: .bold)
        let messageFont = metrics.noteFont
        let buttonHeight: Float = tv ? 80 : metrics.label > 14 ? 46 : 30
        let titleLines = MUITextLayout.wrap(m.title, font: titleFont, maxWidth: inner, context: context)
        let messageLines = m.message.isEmpty ? [] : MUITextLayout.wrap(m.message, font: messageFont, maxWidth: inner, context: context)
        let titleLine = (titleFont.pointSize * 1.3).rounded()
        let optionHeight: Float = tv ? 76 : metrics.label > 14 ? 46 : 28

        var height = pad + Float(titleLines.count) * titleLine
        if !messageLines.isEmpty { height += 8 + Float(messageLines.count) * metrics.noteLine }
        let listMax = view.height * 0.55
        let listHeight = m.options.isEmpty ? 0 : min(Float(m.options.count) * optionHeight, listMax)
        if listHeight > 0 { height += 14 + listHeight }
        if !m.buttons.isEmpty { height += 18 + Float(m.buttons.count) * buttonHeight + Float(m.buttons.count - 1) * 8 }
        height += pad
        height = min(height, view.height - 24)

        let card = MUIRect(x: (view.width - width) / 2, y: (view.height - height) / 2, width: width, height: height)
        cardRect = card

        var out: [any MUIWidget] = []
        if showsScrim { out.append(NXNFill(id: "modal.scrim", frame: view, color: NXNStyle.scrim)) }
        out.append(NXNFill(id: "modal.card", frame: card, color: NXNStyle.modal, cornerRadius: tv ? 28 : 16,
                           borderWidth: 1, borderColor: NXNStyle.separator))
        var y = card.minY + pad
        out.append(MUIMultilineText(id: "modal.title", m.title, frame: MUIRect(x: card.minX + pad, y: y, width: inner, height: Float(titleLines.count) * titleLine),
                                    font: titleFont, color: NXNStyle.text, lineHeight: titleLine, hAlign: .center))
        y += Float(titleLines.count) * titleLine
        if !messageLines.isEmpty {
            y += 8
            out.append(MUIMultilineText(id: "modal.message", m.message, frame: MUIRect(x: card.minX + pad, y: y, width: inner, height: Float(messageLines.count) * metrics.noteLine),
                                        font: messageFont, color: NXNStyle.secondary, lineHeight: metrics.noteLine, hAlign: .center))
            y += Float(messageLines.count) * metrics.noteLine
        }
        if listHeight > 0 {
            y += 14
            let frame = MUIRect(x: card.minX + 8, y: y, width: width - 16, height: listHeight)
            let options = m.options, selected = m.selected, choose = m.choose
            let labelFont = metrics.labelFont
            if tv && focusPending, let i = options.firstIndex(where: { $0.value == selected }) {   // the current choice in view and focused
                context.scroll.scroll("modal.options", to: max(0, Float(i) * optionHeight - listHeight / 2 + optionHeight / 2))
                context.focus.focus(MUIID("modal.option.\(i)"))
                focusPending = false
            }
            out.append(MUIScrollView(id: "modal.options", frame: frame) { [weak self] origin in
                var rows: [any MUIWidget] = []
                for (i, o) in options.enumerated() {
                    let r = MUIRect(x: origin.x, y: origin.y + Float(i) * optionHeight, width: frame.width, height: optionHeight)
                    let oid = MUIID("modal.option.\(i)")
                    rows.append(NXNButton(id: oid, frame: r, title: nil, kind: .row, cornerRadius: tv ? 14 : 8, tvFocus: tv) {
                        self?.dismiss()
                        choose?(o.value)
                    })
                    let lit = tv && context.focus.isFocused(oid)   // Apple TV: dark text on the white focused row
                    let tick: Float = tv ? 56 : 36
                    rows.append(MUIText(id: MUIID("modal.option.\(i).label"), o.label, font: labelFont,
                                        in: MUIRect(x: r.minX + tick, y: r.minY, width: r.width - tick - 12, height: r.height),
                                        color: lit ? NXNStyle.focusedText : NXNStyle.text))
                    if o.value == selected {
                        rows.append(MUIText(id: MUIID("modal.option.\(i).tick"), "✓", font: .system(pointSize: labelFont.pointSize, weight: .bold),
                                            in: MUIRect(x: r.minX + (tv ? 18 : 12), y: r.minY, width: tv ? 30 : 20, height: r.height),
                                            color: lit ? NXNStyle.focusedText : NXNStyle.accent))
                    }
                }
                return (rows, Float(options.count) * optionHeight)
            })
            y += listHeight
        }
        if !m.buttons.isEmpty {
            y += 18
            if tv && focusPending { context.focus.focus(MUIID("modal.button.0")); focusPending = false }
            for (i, b) in m.buttons.enumerated() {
                let r = MUIRect(x: card.minX + pad, y: y, width: inner, height: buttonHeight)
                out.append(NXNButton(id: MUIID("modal.button.\(i)"), frame: r, title: b.title,
                                     kind: b.role == .primary ? .prominent : .bordered, role: b.role,
                                     font: .system(pointSize: metrics.label, weight: b.role == .primary ? .semibold : .regular),
                                     cornerRadius: tv ? buttonHeight / 2 : 10, tvFocus: tv) { [weak self] in
                    self?.dismiss()
                    b.action()
                })
                y += buttonHeight + 8
            }
        }
        return out
    }
}
