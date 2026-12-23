//
//  NUPHostView.swift
//  NUPTool
//
//  MetalUI's AppKit host, as NXNative's Mac launcher uses it (NXNMacHostView in
//  NXNative/GameUI/mac/NXNMacLauncher.swift): slider drags, typing into a text
//  field, ← / → on a focused slider, a click outside a modal. It fills the
//  app's window; `attach` connects it to the page it draws (AppScreen).
//
//  MUIHostView draws on demand: the scene is built inside withObservationTracking,
//  so a change to any @Observable state it read (NupJob, Preferences, Toolchain)
//  draws the next frame by itself.
//

import AppKit
import MetalKit
import MetalUI

/// What the host's root page supplies: its scene, and what Escape and dropped files do.
@MainActor
protocol MetalUIPage: AnyObject {
    var interaction: NXNInteraction { get }
    var modal: NXNModalPresenter { get }
    func scene(_ context: MUIContext) -> MUIScene
    /// Escape: closes a modal or stops editing.
    func cancel()
    /// Files dropped on the window; true if taken.
    func drop(_ urls: [URL]) -> Bool
}

extension MetalUIPage {
    func cancel() {
        if modal.isPresented { modal.cancel() }
        else if interaction.editing != nil { interaction.endEditing() }
    }

    func drop(_ urls: [URL]) -> Bool { false }
}

@MainActor
final class NUPHostView: MUIHostView {
    var screenCancel: () -> Void = {}
    var modal: NXNModalPresenter?
    var interaction: NXNInteraction?

    /// Draws `page` and sends it Escape, modal clicks, text input and dropped files.
    func attach(_ page: any MetalUIPage) {
        modal = page.modal
        interaction = page.interaction
        screenCancel = { [weak self] in page.cancel(); self?.needsDisplay = true }
        focus.onCancel = { [weak self] in page.cancel(); self?.needsDisplay = true }
        page.interaction.onEditingChange = { [weak self] _ in self?.needsDisplay = true }
        page.modal.onChange = { [weak self] in self?.needsDisplay = true }
        onFileDrop = { urls, _ in page.drop(urls) }
        scene = { context in page.scene(context) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = layoutPoint(fromWindow: event.locationInWindow)
        if let modal, modal.isOutside(point) { modal.cancel(); needsDisplay = true; return }
        if let interaction, let drag = interaction.drag(at: point, slack: 6) {
            interaction.endEditing()
            interaction.activeDrag = drag
            drag.update(interaction.fraction(of: point, in: drag))
            needsDisplay = true
            return
        }
        if interaction?.editing != nil { interaction?.endEditing() }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if let interaction, let drag = interaction.activeDrag {
            drag.update(interaction.fraction(of: layoutPoint(fromWindow: event.locationInWindow), in: drag))
            needsDisplay = true
            return
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if interaction?.activeDrag != nil { interaction?.activeDrag = nil; needsDisplay = true; return }
        super.mouseUp(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if let interaction, interaction.editing != nil {
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v" {
                if let text = NSPasteboard.general.string(forType: .string) { interaction.insert(text) }
            } else {
                switch event.specialKey {
                case .delete?, .backspace?: interaction.deleteBackward()
                case .carriageReturn?, .enter?, .tab?: interaction.endEditing()
                default:
                    if event.charactersIgnoringModifiers == "\u{1b}" { interaction.endEditing() }
                    else if let chars = event.characters, !chars.isEmpty, chars.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7f }) { interaction.insert(chars) }
                }
            }
            needsDisplay = true
            return
        }
        switch event.specialKey {
        case .leftArrow? where interaction?.step(focus.focusedID, by: -1) == true: needsDisplay = true; return
        case .rightArrow? where interaction?.step(focus.focusedID, by: 1) == true: needsDisplay = true; return
        default: break
        }
        if event.charactersIgnoringModifiers == "\u{1b}" { screenCancel(); needsDisplay = true; return }
        super.keyDown(with: event)
    }

    // ⌘V while a field is edited; any other ⌘ key goes to the menus
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if interaction?.editing != nil, event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v" {
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
