//
//  NupScreen.swift
//  NUPTool
//
//  Switch → NUP: base game + update + DLC NSPs → one .nup file, drawn with
//  MetalUI in NXNative's look. The game's files and the container's settings in
//  cards, the progress and log below them while a job runs, and a bottom bar
//  with the outcome and Create NUP / Cancel / Show in Finder. A game folder (or
//  one of its files) or a prod.keys dropped on the window is opened / used.
//

import AppKit
import MetalUI

@MainActor
final class NupScreen: NUPPage {
    let nup: NupJob
    let preferences: Preferences
    let toolchain: Toolchain
    let interaction: NXNInteraction

    private let metrics = NXNMetrics.desktop
    private let log = LogPanel(id: "nup.log")

    init(nup: NupJob, preferences: Preferences, toolchain: Toolchain, interaction: NXNInteraction) {
        self.nup = nup
        self.preferences = preferences
        self.toolchain = toolchain
        self.interaction = interaction
    }

    // MARK: Actions

    private var nupMissing: Bool { toolchain.checks.contains { $0.id == "nup" && $0.status != .ok } }
    private var keysMissing: Bool { !FileManager.default.isReadableFile(atPath: preferences.prodKeysPath) }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Game Folder"
        panel.message = "Choose the folder holding the game's .nsp, and its Update and DLC folders if it has them."
        panel.prompt = "Open"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    private func open(_ folder: URL) {
        interaction.endEditing()
        Task { await nup.open(folder, preferences: preferences) }
    }

    private func chooseKeys() {
        guard let url = FilePicker.chooseFile(title: "Choose prod.keys") else { return }
        useKeys(url)
    }

    private func useKeys(_ url: URL) {
        preferences.prodKeysPath = url.path(percentEncoded: false)
        Task { await toolchain.run(preferences) }
        if let folder = nup.folder { open(folder) }
    }

    /// A prod.keys is used; a folder is opened; a game file opens the folder it is in.
    func drop(_ urls: [URL]) -> Bool {
        guard !nup.state.isBusy, let url = urls.first else { return false }
        if url.pathExtension.lowercased() == "keys" { useKeys(url); return true }
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        if isFolder { open(url); return true }
        let ext = url.pathExtension.lowercased()
        guard NupJob.packageExtensions.contains(ext) || NupJob.compressedExtensions.contains(ext) else { return false }
        open(url.deletingLastPathComponent())
        return true
    }

    // MARK: Page

    func widgets(in rect: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget] {
        var widgets: [any MUIWidget] = []
        let bar: Float = 52
        let body = MUIRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - bar)
        let list = NUPList(interaction: interaction, interactive: interactive)
        let showsLog = !nup.log.isEmpty
        // With a log, the cards take the top part and the log the rest.
        let listHeight = showsLog ? max(min(body.height * 0.5, 440), 160) : body.height
        let listRect = MUIRect(x: body.minX, y: body.minY, width: body.width, height: listHeight)
        let items = self.items()
        widgets.append(MUIScrollView(id: "nup.list", frame: listRect) { origin in
            list.content(items, origin: origin, width: listRect.width, context: context)
        })

        if showsLog {
            let logArea = MUIRect(x: body.minX + metrics.inset, y: listRect.maxY + 4, width: body.width - metrics.inset * 2,
                                  height: body.maxY - listRect.maxY - 4 - 14)
            widgets += progressAndLog(in: logArea, interactive: interactive, context: context)
        }

        widgets.append(NXNFill(id: "nup.bar.line", frame: MUIRect(x: rect.minX, y: body.maxY, width: rect.width, height: context.pixel), color: NXNStyle.separator))
        widgets += bottomBar(MUIRect(x: rect.minX, y: body.maxY, width: rect.width, height: bar), interactive: interactive, context: context)
        return widgets
    }

    // MARK: Cards

    private func items() -> [NUPItem] {
        let busy = nup.state.isBusy
        var out: [NUPItem] = []

        // What stops a NUP being made, above everything
        if keysMissing {
            out.append(.notice(id: "keys", text: "prod.keys is required for NSP / XCI files. Put your console's prod.keys in "
                               + "\(Preferences.keysFolderURL.path(percentEncoded: false)) or choose it below.", color: NUPList.error))
        }
        if nupMissing {
            out.append(.notice(id: "nup", text: "The nup packer is not installed. Install it in Setup.", color: NUPList.warning))
        }

        out.append(.header(nup.state == .scanning ? "Game · reading…" : "Game"))
        out.append(.path(id: "folder", label: "Game folder", path: nup.folder?.path(percentEncoded: false) ?? "None — choose one or drop it here",
                         missing: false, actions: [.init(title: "Choose Folder…", enabled: !busy) { [weak self] in self?.chooseFolder() }]))
        out.append(.path(id: "keys", label: "prod.keys", path: keysMissing ? "Required — not found" : preferences.prodKeysPath,
                         missing: keysMissing, actions: [.init(title: "Choose…", enabled: !busy) { [weak self] in self?.chooseKeys() }]))
        for file in nup.files {
            let (role, roleWarning) = role(of: file)
            let detail: String
            if let error = file.error { detail = error }
            else if file.contents.isEmpty { detail = "Reading…" }
            else { detail = file.contents.map { "\(Self.label($0.type)) \($0.titleID.uppercased()) v\($0.version)" }.joined(separator: ", ") }
            let fileID = file.id
            out.append(.file(id: file.name, name: file.name, detail: detail, warning: file.error != nil,
                             role: role, roleWarning: roleWarning, removable: !busy) { [weak self] in
                guard let self, let current = nup.files.first(where: { $0.id == fileID }) else { return }
                nup.remove(current)
            })
        }
        if nup.state == .scanning { out.append(.progress(id: "scanning", text: "Reading the files' contents…")) }
        out += summary()

        out.append(.header("Container"))
        out.append(.field(id: "name", label: "Name", note: "", text: nup.name, placeholder: "From the game's control data",
                          enabled: !busy) { [weak self] in self?.nup.name = $0 })
        var saveActions: [NUPItem.Action] = []
        if !nup.outputFolder.isEmpty {
            saveActions.append(.init(title: "Reset", enabled: !busy) { [weak self] in self?.nup.outputFolder = "" })
        }
        saveActions.append(.init(title: "Choose…", enabled: !busy) { [weak self] in
            if let url = FilePicker.chooseFolder(title: "Save the NUP To") { self?.nup.outputFolder = url.path(percentEncoded: false) }
        })
        out.append(.path(id: "output", label: "Save to", path: nup.outputURL?.path(percentEncoded: false) ?? "—", missing: false, actions: saveActions))
        out.append(.toggle(id: "keep", label: "Keep the extracted files",
                           note: "The decrypted dump folder stays beside the NUP; it is as big as the game.",
                           isOn: nup.keepExtracted, enabled: !busy) { [weak self] in self?.nup.keepExtracted.toggle() })
        return out
    }

    /// Under the files: what the NUP will hold, and what is left out.
    private func summary() -> [NUPItem] {
        guard !nup.files.isEmpty else { return [] }
        var out: [NUPItem] = []
        if nup.base == nil && nup.update == nil {
            if nup.state != .scanning { out.append(.footer("No base game or update found yet.", color: NUPList.warning)) }
        } else {
            let parts = [
                nup.base.map { "base v\($0.content.version)" },
                nup.update.map { "update v\($0.content.version)" },
                nup.dlcs.isEmpty ? nil : "\(nup.dlcs.count) DLC",
            ].compactMap { $0 }
            out.append(.footer("The NUP will hold: " + parts.joined(separator: ", ") + "."))
            if nup.base == nil {
                out.append(.footer("Without the base game, the update must be complete to be played as the whole game.", color: NUPList.warning))
            }
        }
        if !nup.skippedUpdates.isEmpty {
            out.append(.footer("Older updates are left out: " + nup.skippedUpdates.map { "v\($0.version)" }.joined(separator: ", ") + "."))
        }
        out.append(.footer("Extraction needs free space about the size of the game; the finished NUP is compressed."))
        return out
    }

    private func role(of file: NupJob.SourceFile) -> (String, Bool) {
        var roles: [String] = []
        if nup.base?.file.id == file.id { roles.append("Base game") }
        if nup.update?.file.id == file.id { roles.append("Update") }
        if nup.dlcs.contains(where: { $0.file.id == file.id }) { roles.append("DLC") }
        // "Not used" is a warning (a file that adds nothing to the NUP), not a role.
        if roles.isEmpty && !file.contents.isEmpty { return ("Not used", true) }
        return (roles.joined(separator: " + "), false)
    }

    private static func label(_ type: String) -> String {
        switch type {
        case "Application": "Base"
        case "Patch": "Update"
        case "AddOnContent": "DLC"
        default: type
        }
    }

    // MARK: Progress and log

    private var logLines: [LogPanel.Line] {
        nup.log.map { LogPanel.Line(text: $0.text, color: Self.color($0.kind), bold: $0.kind == .stage) }
    }

    private func progressAndLog(in area: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget] {
        var out: [any MUIWidget] = []
        var y = area.minY
        let lines = logLines
        // Copy Log on the right of the first line
        let copyFont = MUIFont.system(pointSize: 12)
        let copyWidth = context.measureText("Copy Log", copyFont) + 22
        out.append(NXNButton(id: "nup.log.copy", frame: MUIRect(x: area.maxX - copyWidth, y: y, width: copyWidth, height: 22), title: "Copy Log",
                             kind: .bordered, font: copyFont, cornerRadius: 6, interactive: interactive) { LogPanel.copy(lines) })
        let textWidth = area.width - copyWidth - 12
        if nup.state.isBusy && nup.state != .scanning {
            let stage = "Step \(nup.stageIndex) of \(nup.stageCount): \(nup.stageName)"
            out.append(MUIText(id: "nup.progress.stage", stage, font: .system(pointSize: 13, weight: .semibold),
                               in: MUIRect(x: area.minX + 2, y: y, width: textWidth - 90, height: 22), color: NXNStyle.text))
            if let start = nup.startDate {
                out.append(MUIText(id: "nup.progress.time", LogLine.duration(Date.now.timeIntervalSince(start)),
                                   font: .system(pointSize: 12, monospacedDigits: true),
                                   in: MUIRect(x: area.minX + textWidth - 86, y: y, width: 86, height: 22), color: NXNStyle.secondary, alignment: .trailing))
            }
            out.append(MUIProgressBar(id: "nup.progress.bar", frame: MUIRect(x: area.minX + 2, y: y + 30, width: area.width - 4, height: 6),
                                      value: nup.fraction.map(Float.init), fillColor: NXNStyle.accent))
            y += 46
            context.requestRedraw()   // the elapsed time and the bar's animation
        } else {
            out.append(MUIText(id: "nup.log.title", "LOG", font: metrics.headerFont,
                               in: MUIRect(x: area.minX + 2, y: y, width: textWidth, height: 22), color: NXNStyle.secondary))
            y += 30
        }
        out += log.widgets(lines, in: MUIRect(x: area.minX, y: y, width: area.width, height: max(area.maxY - y, 40)), context: context)
        return out
    }

    private static func color(_ kind: LogLine.Kind) -> MUIColor {
        switch kind {
        case .info: NXNStyle.text
        case .error: NUPList.error
        case .stage: NXNStyle.accent
        case .success: NUPList.success
        case .warning: NUPList.warning
        }
    }

    // MARK: Bottom bar

    private func bottomBar(_ r: MUIRect, interactive: Bool, context: MUIContext) -> [any MUIWidget] {
        var out: [any MUIWidget] = []
        let h: Float = 28, y = r.midY - h / 2
        let font = MUIFont.system(pointSize: 13, weight: .semibold)

        // The button on the right
        let title: String
        var role = NXNRole.primary
        var kind = NXNButton.Kind.prominent
        var enabled = true
        let action: () -> Void
        switch nup.state {
        case .succeeded(let url):
            // The .nup is the hand-off: NXNative (or any NUP reader) builds the playable game from it.
            title = "Show in Finder"
            action = { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        case .running, .cancelling:
            title = "Cancel"
            role = .cancel
            kind = .bordered
            enabled = nup.state != .cancelling
            action = { [weak self] in self?.nup.cancel() }
        default:
            title = "Create NUP"
            enabled = nup.canStart && !nupMissing && !keysMissing
            action = { [weak self] in
                guard let self else { return }
                interaction.endEditing()
                Task { await self.nup.start(preferences: self.preferences) }
            }
        }
        let width = context.measureText(title, font) + 32
        let button = MUIRect(x: r.maxX - 20 - width, y: y, width: width, height: h)
        out.append(NXNButton(id: "nup.bar.action", frame: button, title: title, kind: kind, role: role, font: font,
                             cornerRadius: 7, enabled: enabled, interactive: interactive, action: action))

        // The outcome on the left
        let status: (String, MUIColor)?
        switch nup.state {
        case .failed(let message): status = ("✕  " + message, NUPList.error)
        case .cancelled: status = ("Cancelled", NUPList.warning)
        case .succeeded(let url): status = ("✓  Wrote \(url.lastPathComponent)", NUPList.success)
        default: status = nil
        }
        if let (text, color) = status {
            let width = button.minX - r.minX - 20 - 16
            let lines = Array(MUITextLayout.wrap(text, font: metrics.labelFont, maxWidth: width, maxLines: 2, context: context))
            let height = Float(lines.count) * metrics.labelLine
            out.append(MUIMultilineText(id: "nup.bar.status", text, frame: MUIRect(x: r.minX + 20, y: r.midY - height / 2, width: width, height: height),
                                        font: metrics.labelFont, color: color, lineHeight: metrics.labelLine, maxLines: 2))
        }
        return out
    }
}
