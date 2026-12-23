//
//  AppScreen.swift
//  NUPTool
//
//  The whole window, drawn with MetalUI: the sidebar (Switch → NUP first, the
//  experimental Xbox 360 page, then Setup) and the selected page beside it. One
//  text-editing state and one modal layer serve every page.
//

import Foundation
import MetalUI
import Observation

/// One page of the window: what it draws in the area beside the sidebar.
@MainActor
protocol NUPPage: AnyObject {
    func widgets(in rect: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget]
    /// Files dropped on the window while the page is shown; true if taken.
    func drop(_ urls: [URL]) -> Bool
}

extension NUPPage {
    func drop(_ urls: [URL]) -> Bool { false }
}

enum SidebarItem: CaseIterable {
    case nup, x360, setup

    var title: String {
        switch self {
        case .nup: "Switch → NUP"
        case .x360: "Xbox 360 → NUP"
        case .setup: "Setup"
        }
    }

    /// The window's title while the page is shown.
    var windowTitle: String {
        self == .x360 ? "Xbox 360 → NUP (Experimental)" : title
    }
}

@Observable
@MainActor
final class AppScreen: MetalUIPage {
    @ObservationIgnored let interaction = NXNInteraction()
    @ObservationIgnored let modal = NXNModalPresenter()
    @ObservationIgnored let nupScreen: NupScreen
    @ObservationIgnored let x360Screen: X360Screen
    @ObservationIgnored let setupScreen: SetupScreen
    @ObservationIgnored private let nup: NupJob
    @ObservationIgnored private let toolchain: Toolchain
    /// The window follows the page (its title).
    @ObservationIgnored var onSelect: (SidebarItem) -> Void = { _ in }

    private(set) var selection: SidebarItem = .nup

    static let sidebarWidth: Float = 200
    private static let sidebarBackground = MUIColor(r: 0.08, g: 0.083, b: 0.095)
    private static let sections: [(title: String?, items: [SidebarItem])] = [
        ("Make", [.nup]),
        ("Experimental", [.x360]),
        (nil, [.setup]),
    ]

    init(preferences: Preferences, toolchain: Toolchain, nup: NupJob) {
        self.nup = nup
        self.toolchain = toolchain
        nupScreen = NupScreen(nup: nup, preferences: preferences, toolchain: toolchain, interaction: interaction)
        x360Screen = X360Screen(interaction: interaction)
        setupScreen = SetupScreen(preferences: preferences, toolchain: toolchain, interaction: interaction)
    }

    func select(_ item: SidebarItem) {
        guard item != selection else { return }
        interaction.endEditing()
        if modal.isPresented { modal.dismiss() }
        selection = item
        onSelect(item)
    }

    private var page: any NUPPage {
        switch selection {
        case .nup: nupScreen
        case .x360: x360Screen
        case .setup: setupScreen
        }
    }

    /// The shown page takes the drop first; a game folder or file dropped elsewhere goes to Switch → NUP.
    func drop(_ urls: [URL]) -> Bool {
        if page.drop(urls) { return true }
        guard selection != .nup, nupScreen.drop(urls) else { return false }
        select(.nup)
        return true
    }

    // MARK: Scene

    func scene(_ context: MUIContext) -> MUIScene {
        interaction.beginFrame()
        let bounds = context.bounds
        let interactive = !modal.isPresented
        var widgets: [any MUIWidget] = [NXNFill(id: "background", frame: bounds, color: NXNStyle.background)]

        let side = MUIRect(x: 0, y: 0, width: Self.sidebarWidth, height: bounds.height)
        widgets += sidebar(side, interactive: interactive, context: context)
        widgets.append(NXNFill(id: "sidebar.line", frame: MUIRect(x: side.maxX, y: 0, width: context.pixel, height: bounds.height), color: NXNStyle.separator))

        let content = MUIRect(x: side.maxX + context.pixel, y: 0, width: max(bounds.width - side.maxX - context.pixel, 0), height: bounds.height)
        widgets.append(MUIClip(id: "page", rect: content, children: page.widgets(in: content, interactive: interactive, context: context)))

        if modal.isPresented {   // its own layer: drawn over every row's text
            widgets.append(MUILayer(id: "modal", children: modal.widgets(context: context, metrics: .desktop)))
        }
        return MUIScene(widgets: widgets)
    }

    private func sidebar(_ r: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget] {
        var out: [any MUIWidget] = [NXNFill(id: "sidebar.back", frame: r, color: Self.sidebarBackground)]
        let rowHeight: Float = 28
        let x = r.minX + 10, width = r.width - 20
        var y = r.minY + 14
        for (n, section) in Self.sections.enumerated() {
            if let title = section.title {
                out.append(MUIText(id: MUIID("sidebar.section.\(n)"), title.uppercased(), font: .system(pointSize: 11, weight: .semibold),
                                   in: MUIRect(x: x + 10, y: y, width: width - 10, height: 18), color: NXNStyle.secondary))
                y += 22
            } else {
                y += 8
            }
            for item in section.items {
                let row = MUIRect(x: x, y: y, width: width, height: rowHeight)
                let selected = item == selection
                if selected {
                    out.append(NXNFill(id: MUIID("sidebar.selected"), frame: row, color: NXNStyle.accent.opacity(0.35), cornerRadius: 6))
                }
                out.append(NXNButton(id: MUIID("sidebar.\(item)"), frame: row, title: nil, kind: .row, cornerRadius: 6,
                                     interactive: interactive) { [weak self] in self?.select(item) })
                out.append(MUIText(id: MUIID("sidebar.\(item).title"), item.title, font: .system(pointSize: 13, weight: selected ? .semibold : .regular),
                                   in: MUIRect(x: row.minX + 10, y: row.minY, width: row.width - 44, height: row.height), color: NXNStyle.text))
                out += badge(for: item, in: row, context: context)
                y += rowHeight + 2
            }
            y += 10
        }
        return out
    }

    /// A job running (a dot on Switch → NUP), or requirements missing (their count on Setup).
    private func badge(for item: SidebarItem, in row: MUIRect, context: MUIContext) -> [any MUIWidget] {
        switch item {
        case .nup where nup.state.isBusy:
            return [MUIActivityIndicator(id: "sidebar.nup.busy", frame: MUIRect(x: row.maxX - 22, y: row.midY - 7, width: 14, height: 14))]
        case .setup where toolchain.missingCount > 0:
            let text = "\(toolchain.missingCount)"
            let font = MUIFont.system(pointSize: 11, weight: .bold)
            let w = max(context.measureText(text, font) + 10, 18)
            let pill = MUIRect(x: row.maxX - 8 - w, y: row.midY - 9, width: w, height: 18)
            return [NXNFill(id: "sidebar.setup.badge", frame: pill, color: NXNStyle.destructive, cornerRadius: 9),
                    MUIText(id: "sidebar.setup.badge.text", text, font: font, centeredIn: pill, color: .white)]
        default:
            return []
        }
    }
}
