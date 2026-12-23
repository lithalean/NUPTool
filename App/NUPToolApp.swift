//
//  NUPToolApp.swift
//  NUPTool
//
//  Game dumps → .nup containers: Switch NSP / XCI (base + update + DLC), and,
//  experimentally, approved Xbox 360 titles.
//
//  An AppKit app with no SwiftUI: one window whose whole content is a MetalUI
//  host (NUPHostView) drawing AppScreen, and the menu bar built here.
//

import AppKit
import Metal

@main
@MainActor
final class NUPToolApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let preferences = Preferences()
    private let toolchain = Toolchain()
    private let nup = NupJob()
    private var screen: AppScreen?
    private var window: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = NUPToolApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()

        let screen = AppScreen(preferences: preferences, toolchain: toolchain, nup: nup)
        self.screen = screen
        guard let host = NUPHostView(device: MTLCreateSystemDefaultDevice()) else {
            let alert = NSAlert()
            alert.messageText = "NUPTool needs Metal"
            alert.informativeText = "This Mac has no Metal device, which NUPTool draws its window with."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        host.attach(screen)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentMinSize = NSSize(width: 760, height: 520)
        window.title = screen.selection.windowTitle
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = host
        window.center()
        window.setFrameAutosaveName("NUPToolMain")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(host)
        self.window = window
        screen.onSelect = { [weak window] item in window?.title = item.windowTitle }

        NSApp.activate()
        Task { await toolchain.run(preferences) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: Menu

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu(title: "NUPTool")
        app.addItem(withTitle: "About NUPTool", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide NUPTool", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit NUPTool", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu(app))

        let file = NSMenu(title: "File")
        file.addItem(item("Open Game Folder…", #selector(openGameFolder), "o"))
        file.addItem(.separator())
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(submenu(file))

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu(edit))

        let view = NSMenu(title: "View")
        for (n, page) in SidebarItem.allCases.enumerated() {
            let pageItem = item(page.title, #selector(showPage(_:)), "\(n + 1)")
            pageItem.tag = n
            view.addItem(pageItem)
        }
        main.addItem(submenu(view))

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        main.addItem(submenu(windowMenu))
        NSApp.windowsMenu = windowMenu

        return main
    }

    private func submenu(_ menu: NSMenu) -> NSMenuItem {
        let holder = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        return holder
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func openGameFolder() {
        guard let screen, !nup.state.isBusy else { return }
        screen.select(.nup)
        screen.nupScreen.chooseFolder()
    }

    @objc private func showPage(_ sender: NSMenuItem) {
        guard SidebarItem.allCases.indices.contains(sender.tag) else { return }
        screen?.select(SidebarItem.allCases[sender.tag])
    }
}
