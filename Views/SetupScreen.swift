//
//  SetupScreen.swift
//  NUPTool
//
//  What making a NUP needs, what is missing, buttons that install it, and where
//  each tool is (Locations). An install's output is shown below the cards while
//  it runs, and until it is hidden.
//

import AppKit
import MetalUI

@MainActor
final class SetupScreen: NUPPage {
    let preferences: Preferences
    let toolchain: Toolchain
    let interaction: NXNInteraction

    private let metrics = NXNMetrics.desktop
    private let log = LogPanel(id: "setup.log")

    init(preferences: Preferences, toolchain: Toolchain, interaction: NXNInteraction) {
        self.preferences = preferences
        self.toolchain = toolchain
        self.interaction = interaction
    }

    private func recheck() { Task { await toolchain.run(preferences) } }

    /// A dropped prod.keys is used.
    func drop(_ urls: [URL]) -> Bool {
        guard let url = urls.first, url.pathExtension.lowercased() == "keys" else { return false }
        preferences.prodKeysPath = url.path(percentEncoded: false)
        recheck()
        return true
    }

    // MARK: Page

    func widgets(in rect: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget] {
        var widgets: [any MUIWidget] = []
        let list = NUPList(interaction: interaction, interactive: interactive)
        let showsLog = !toolchain.installLog.isEmpty
        let listHeight = showsLog ? max(min(rect.height * 0.55, 480), 160) : rect.height
        let listRect = MUIRect(x: rect.minX, y: rect.minY, width: rect.width, height: listHeight)
        let items = self.items()
        widgets.append(MUIScrollView(id: "setup.list", frame: listRect) { origin in
            list.content(items, origin: origin, width: listRect.width, context: context)
        })
        if showsLog {
            let area = MUIRect(x: rect.minX + metrics.inset, y: listRect.maxY + 4, width: rect.width - metrics.inset * 2,
                               height: rect.maxY - listRect.maxY - 4 - 14)
            widgets += installLog(in: area, interactive: interactive, context: context)
        }
        return widgets
    }

    private func items() -> [NUPItem] {
        let busy = toolchain.isChecking || toolchain.isInstalling
        var out: [NUPItem] = [.header(toolchain.isChecking ? "Requirements · checking…" : "Requirements")]
        if toolchain.checks.isEmpty { out.append(.progress(id: "checking", text: "Checking…")) }
        for check in toolchain.checks {
            var details = [NUPItem.Detail(text: check.detail)]
            if let fix = check.fix, check.status != .ok { details.append(.init(text: fix, mono: true)) }
            if let manual = check.manual { details.append(.init(text: manual, color: NUPList.warning)) }
            let (glyph, color): (String, MUIColor) = switch check.status {
            case .ok: ("✓", NUPList.success)
            case .warning: ("⚠", NUPList.warning)
            case .missing: ("✕", NUPList.error)
            }
            var actions: [NUPItem.Action] = []
            if check.fix != nil, check.status != .ok {
                actions.append(.init(title: "Install", enabled: !toolchain.isInstalling) { [weak self] in
                    guard let self else { return }
                    Task { await self.toolchain.install(check, preferences: self.preferences) }
                })
            }
            out.append(.status(id: check.id, glyph: glyph, glyphColor: color, title: check.title, details: details,
                               tag: "", tagColor: color, actions: actions))
        }
        out.append(.button(id: "recheck", title: "Check Again", role: .primary, enabled: !busy) { [weak self] in self?.recheck() })
        if toolchain.isReady {
            out.append(.footer("✓  Everything making a NUP needs is here.", color: NUPList.success))
        }

        out.append(.header("Locations"))
        let keysMissing = !FileManager.default.isReadableFile(atPath: preferences.prodKeysPath)
        out.append(.path(id: "keys", label: "prod.keys", path: keysMissing ? "Required — not found" : preferences.prodKeysPath,
                         missing: keysMissing, actions: [.init(title: "Choose…") { [weak self] in
            guard let self, let url = FilePicker.chooseFile(title: "Choose prod.keys") else { return }
            preferences.prodKeysPath = url.path(percentEncoded: false)
            recheck()
        }]))
        out.append(.path(id: "python", label: "Python", path: preferences.pythonPath.isEmpty ? "Not found" : preferences.pythonPath,
                         missing: preferences.pythonPath.isEmpty, actions: [.init(title: "Choose…") { [weak self] in
            guard let self, let url = FilePicker.chooseExecutable(title: "Choose Python 3.10 or Newer") else { return }
            preferences.pythonPath = url.path(percentEncoded: false)
            recheck()
        }]))
        var extractorActions: [NUPItem.Action] = []
        if !preferences.nxExtractPath.isEmpty {
            extractorActions.append(.init(title: "Use Built-In") { [weak self] in
                self?.preferences.nxExtractPath = ""
                self?.recheck()
            })
        }
        extractorActions.append(.init(title: "Choose…") { [weak self] in
            guard let self, let url = FilePicker.chooseExecutable(title: "Choose nx_extract") else { return }
            preferences.nxExtractPath = url.path(percentEncoded: false)
            recheck()
        })
        out.append(.path(id: "extractor", label: "nx_extract",
                         path: preferences.nxExtractPath.isEmpty ? "Built in (Tools/nx_extract_bin)" : preferences.nxExtractPath,
                         missing: false, actions: extractorActions))
        out.append(.footer("prod.keys is required for NSP / XCI files and comes from your own console. By default it's read from the project's "
                           + "keys folder (git-ignored); NUPTool only reads it where it is and never copies or bundles it. You can also drop it here."))
        return out
    }

    private func installLog(in area: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget] {
        var out: [any MUIWidget] = []
        let lines = toolchain.installLog.split(separator: "\n", omittingEmptySubsequences: false).map { text -> LogPanel.Line in
            let s = String(text)
            if s.hasPrefix("$ ") { return LogPanel.Line(text: s, color: NXNStyle.accent, bold: true) }
            if s.hasPrefix("Failed with exit code") { return LogPanel.Line(text: s, color: NUPList.error, bold: true) }
            if s == "Done." { return LogPanel.Line(text: s, color: NUPList.success, bold: true) }
            return LogPanel.Line(text: s)
        }
        let font = MUIFont.system(pointSize: 12)
        var x = area.maxX
        // Hide (once it has finished), then Copy, from the right
        if !toolchain.isInstalling {
            let w = context.measureText("Hide", font) + 22
            x -= w
            out.append(NXNButton(id: "setup.log.hide", frame: MUIRect(x: x, y: area.minY, width: w, height: 22), title: "Hide",
                                 kind: .bordered, font: font, cornerRadius: 6, interactive: interactive) { [weak self] in self?.toolchain.dismissInstallLog() })
            x -= 8
        }
        let copyWidth = context.measureText("Copy", font) + 22
        x -= copyWidth
        out.append(NXNButton(id: "setup.log.copy", frame: MUIRect(x: x, y: area.minY, width: copyWidth, height: 22), title: "Copy",
                             kind: .bordered, font: font, cornerRadius: 6, interactive: interactive) { LogPanel.copy(lines) })
        var titleX = area.minX + 2
        if toolchain.isInstalling {
            out.append(MUIActivityIndicator(id: "setup.log.spinner", frame: MUIRect(x: titleX, y: area.minY + 4, width: 14, height: 14)))
            titleX += 22
        }
        out.append(MUIText(id: "setup.log.title", "INSTALLING \(toolchain.installTitle.uppercased())", font: metrics.headerFont,
                           in: MUIRect(x: titleX, y: area.minY, width: x - titleX - 8, height: 22), color: NXNStyle.secondary))
        let y = area.minY + 30
        out += log.widgets(lines, in: MUIRect(x: area.minX, y: y, width: area.width, height: max(area.maxY - y, 40)), context: context)
        return out
    }
}
