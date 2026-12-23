//
//  NupJob.swift
//  NUPTool
//
//  NSPs → one .nup container. nxnative's extractor (dm/tools/nx_extract_bin/nx_extract)
//  decrypts the base game, its newest update and the DLC into the dump layout
//  `nup pack` reads (base/, updates/<version>/, dlc/<title ID>/0/), then the
//  nup reference packer writes the container.
//

import Foundation
import Observation

@Observable
final class NupJob {
    /// One content meta in a package, as `nx_extract --contents` lists it.
    struct Content: Hashable {
        let type: String        // Application, Patch, AddOnContent, …
        let titleID: String     // 16 hex digits, lower case
        let version: Int
    }

    struct SourceFile: Identifiable {
        let url: URL
        var contents: [Content] = []
        var error: String?

        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    enum State: Equatable {
        case idle
        case scanning
        case running
        case cancelling
        case succeeded(URL)
        case failed(String)
        case cancelled

        var isBusy: Bool { self == .scanning || self == .running || self == .cancelling }
    }

    /// The game folder chosen in step 1.
    private(set) var folder: URL?
    private(set) var files: [SourceFile] = []
    private(set) var state: State = .idle
    private(set) var log: [LogLine] = []
    private(set) var stageName = ""
    private(set) var stageIndex = 0
    private(set) var stageCount = 0
    private(set) var fraction: Double?
    private(set) var startDate: Date?
    private(set) var endDate: Date?

    var name = ""                 // the title stored in the NUP; filled from the game's control data
    var keepExtracted = false
    var outputFolder = ""         // empty = beside the base game

    private var running: RunningProcess?
    private var cancelRequested = false

    static let packageExtensions: Set<String> = ["nsp", "xci"]
    static let compressedExtensions: Set<String> = ["nsz", "xcz"]

    // MARK: - What the files hold

    var base: (file: SourceFile, content: Content)? {
        for file in files {
            if let content = file.contents.first(where: { $0.type == "Application" }) { return (file, content) }
        }
        return nil
    }

    /// The newest update of the base game (its title ID + 0x800).
    var update: (file: SourceFile, content: Content)? {
        let patchID = base.flatMap { UInt64($0.content.titleID, radix: 16) }.map { String(format: "%016llx", $0 | 0x800) }
        return files
            .flatMap { file in file.contents.filter { $0.type == "Patch" && (patchID == nil || $0.titleID == patchID) }.map { (file, $0) } }
            .max { $0.1.version < $1.1.version }
    }

    /// Updates that are in the files but not packed (only the newest one is).
    var skippedUpdates: [Content] {
        guard let update else { return [] }
        return files.flatMap(\.contents).filter { $0.type == "Patch" && $0 != update.content }
    }

    var dlcs: [(file: SourceFile, content: Content)] {
        var seen = Set<String>()
        return files.flatMap { file in file.contents.filter { $0.type == "AddOnContent" }.map { (file, $0) } }
            .filter { seen.insert($0.1.titleID).inserted }
            .sorted { $0.1.titleID < $1.1.titleID }
    }

    var canStart: Bool {
        !state.isBusy && (base != nil || update != nil) && files.allSatisfy { $0.error == nil }
    }

    /// The container's path: `<name>.nup` beside the base game (a game kept as <game>/Update/… lands in <game>/).
    var outputURL: URL? {
        guard let anchor = base ?? update else { return nil }
        let folder = outputFolder.isEmpty
            ? anchor.file.url.deletingLastPathComponent()
            : URL(filePath: outputFolder, directoryHint: .isDirectory)
        let fallback = anchor.file.url.deletingPathExtension().lastPathComponent
        let title = Self.fileSafe(name.isEmpty ? fallback : name)
        return folder.appending(path: "\(title.isEmpty ? fallback : title).nup")
    }

    private var workURL: URL? {
        guard let out = outputURL else { return nil }
        let titleID = (base ?? update)?.content.titleID.uppercased() ?? "game"
        return out.deletingLastPathComponent().appending(path: "\(titleID)_nup_work", directoryHint: .isDirectory)
    }

    // MARK: - Files

    /// Opens a game folder, replacing the game shown:
    ///
    ///     <game>/            the base game's .nsp (or .xci)
    ///     <game>/Update/     its updates (optional)
    ///     <game>/DLC/        its add-on content (optional)
    ///
    /// The Update and DLC folders are matched case-insensitively ("Updates", "dlc" too).
    func open(_ folder: URL, preferences: Preferences) async {
        guard !state.isBusy else { return }
        self.folder = folder
        name = ""
        log = []
        state = .idle

        let fm = FileManager.default
        func packages(in directory: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                .filter { Self.isPackage($0) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        }
        let subfolders = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        let extra = ["update", "updates", "dlc"].flatMap { wanted in
            subfolders.filter { $0.lastPathComponent.lowercased() == wanted }
        }

        files = (packages(in: folder) + extra.flatMap(packages(in:))).map { SourceFile(url: $0) }
        if files.isEmpty {
            state = .failed("No .nsp or .xci in \(folder.lastPathComponent) or its Update and DLC folders.")
            return
        }
        await scan(preferences: preferences)
    }

    /// Leaves a file out of the NUP (an older update, a DLC not wanted).
    func remove(_ file: SourceFile) {
        guard !state.isBusy else { return }
        files.removeAll { $0.id == file.id }
        if case .succeeded = state { state = .idle }
    }

    private static func isPackage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return packageExtensions.contains(ext) || compressedExtensions.contains(ext)
    }

    /// prod.keys is required for every NSP / XCI. A chosen file that is gone falls back to keys/prod.keys
    /// (or ~/.switch); false when there is none to read.
    private static func ensureKeys(_ preferences: Preferences) -> Bool {
        let fm = FileManager.default
        if !fm.isReadableFile(atPath: preferences.prodKeysPath), let detected = Preferences.detectedKeys() {
            preferences.prodKeysPath = detected
        }
        return fm.isReadableFile(atPath: preferences.prodKeysPath)
    }

    private static var missingKeysMessage: String {
        "prod.keys is required for NSP / XCI files. Put your console's prod.keys in "
            + "\(Preferences.keysFolderURL.path(percentEncoded: false)) or choose it in Setup."
    }

    /// Reads every file's content metas (only the meta NCAs, so it is quick).
    private func scan(preferences: Preferences) async {
        preferences.clearQuarantine()
        guard let tool = preferences.nxExtractURL else {
            state = .failed("nx_extract was not found (Setup › nx_extract).")
            return
        }
        guard Self.ensureKeys(preferences) else {
            state = .failed(Self.missingKeysMessage)
            return
        }
        for index in files.indices {
            files[index].contents = []
            files[index].error = Self.compressedExtensions.contains(files[index].url.pathExtension.lowercased())
                ? "NSZ / XCZ files are not supported here yet: decompress them to NSP / XCI first (nsz -D)."
                : nil
        }
        let readable = files.filter { $0.error == nil }
        guard !readable.isEmpty else { state = .idle; return }

        state = .scanning
        let result = await Shell.run(tool.path(percentEncoded: false),
                                     [preferences.prodKeysPath, "--contents"] + readable.map { $0.url.path(percentEncoded: false) },
                                     environment: preferences.processEnvironment())
        // "package <i> <name>", then "content <type> <title ID> <version>" lines, or "[RED] <name>: <why>".
        var current: Int?
        for line in result.output.split(separator: "\n").map(String.init) {
            if line.hasPrefix("package ") {
                let parts = line.split(separator: " ", maxSplits: 2)
                if parts.count >= 2, let i = Int(parts[1]), i < readable.count {
                    current = files.firstIndex { $0.id == readable[i].id }
                }
            } else if line.hasPrefix("content "), let current {
                let parts = line.split(separator: " ")
                if parts.count >= 4, let version = Int(parts[3]) {
                    files[current].contents.append(Content(type: String(parts[1]), titleID: String(parts[2]).lowercased(), version: version))
                }
            } else if line.hasPrefix("[RED] ") {
                let message = String(line.dropFirst(6))
                if let current, files[current].contents.isEmpty {
                    files[current].error = message
                } else {
                    // Missing keys stop the listing before any package is named.
                    for index in files.indices where files[index].error == nil && files[index].contents.isEmpty {
                        files[index].error = message
                    }
                }
            }
        }
        if !result.succeeded && files.allSatisfy({ $0.contents.isEmpty && $0.error == nil }) {
            for index in files.indices where files[index].error == nil {
                files[index].error = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        state = .idle
    }

    // MARK: - Making the container

    func start(preferences: Preferences) async {
        guard canStart, let tool = preferences.nxExtractURL?.path(percentEncoded: false),
              let output = outputURL, let work = workURL else { return }
        guard Self.ensureKeys(preferences) else {
            state = .failed(Self.missingKeysMessage)
            return
        }
        let keys = preferences.prodKeysPath
        let python = preferences.pythonPath
        let env = preferences.processEnvironment()
        let fm = FileManager.default

        guard !fm.fileExists(atPath: output.path(percentEncoded: false)) else {
            state = .failed("\(output.lastPathComponent) already exists. Move it away or delete it first.")
            return
        }
        // The last stage runs `nup pack` through Python: check both before extracting for minutes. (An empty
        // Python path otherwise fails only there, as "Permission denied".)
        guard fm.isExecutableFile(atPath: python) else {
            state = .failed("Python is not set up on this Mac. Open Setup and install what it lists (Python, then the nup packer).")
            return
        }
        // nup comes from this project's Tools/nup through PYTHONPATH (so no -I here).
        guard await Shell.run(python, ["-c", "import nup.cli"], environment: env).succeeded else {
            state = .failed("The nup packer (Tools/nup) cannot load with \(python). Open Setup and install what the nup packer row lists.")
            return
        }
        preferences.clearQuarantine()

        log = []
        cancelRequested = false
        startDate = .now
        endDate = nil
        state = .running
        let dump = work.appending(path: "dump", directoryHint: .isDirectory)
        let meta = work.appending(path: "meta", directoryHint: .isDirectory)
        stageCount = (base != nil ? 1 : 0) + (update != nil ? 1 : 0) + dlcs.count + 1
        stageIndex = 0

        do {
            // A previous attempt's half-written dump is not reused.
            if fm.fileExists(atPath: dump.path(percentEncoded: false)) { try fm.removeItem(at: dump) }
            try fm.createDirectory(at: dump, withIntermediateDirectories: true)
            try fm.createDirectory(at: meta, withIntermediateDirectories: true)

            var control: [String: String] = [:]   // "name", "display version" from nx_extract
            var icon: URL?
            var haveBase = false

            if let base {
                let out = dump.appending(path: "base", directoryHint: .isDirectory)
                let (code, info) = try await extract("Extracting the base game (v\(base.content.version))", tool,
                                                     [keys, base.file.url.path(percentEncoded: false), "-", out.path(percentEncoded: false)], env)
                if code == 4, update != nil {
                    // A sparse base program can be read only through its update: the update is then the whole game.
                    append("The base game can be read only with its update; the NUP will hold the update as the whole game.", .warning)
                    try? fm.removeItem(at: out)
                } else if code != 0 {
                    throw NupError("nx_extract stopped on the base game (exit code \(code)).")
                } else {
                    haveBase = true
                    control.merge(info) { _, new in new }
                    icon = try stashControl(from: out, to: meta.appending(path: "base"))
                    try normalizeCase(out)
                }
            }

            if let update {
                let version = update.content.version
                let out = dump.appending(path: "updates/\(version)", directoryHint: .isDirectory)
                let baseFile = (base?.file.url ?? update.file.url).path(percentEncoded: false)
                var args = [keys, baseFile, update.file.url.path(percentEncoded: false), out.path(percentEncoded: false)]
                // Files the update did not change become APFS clones of the base's: no new space.
                let baseRomFS = dump.appending(path: "base/romfs", directoryHint: .isDirectory)
                if haveBase && fm.fileExists(atPath: baseRomFS.path(percentEncoded: false)) { args.append(baseRomFS.path(percentEncoded: false)) }
                let (code, info) = try await extract("Extracting update v\(version)", tool, args, env)
                guard code == 0 else { throw NupError("nx_extract stopped on the update (exit code \(code)).") }
                if !haveBase { control.merge(info) { _, new in new } }
                let updateIcon = try stashControl(from: out, to: meta.appending(path: "update"))
                if icon == nil { icon = updateIcon }
                try normalizeCase(out)
            }

            for (file, content) in dlcs {
                let out = dump.appending(path: "dlc/\(content.titleID)/0/romfs", directoryHint: .isDirectory)
                let (code, _) = try await extract("Extracting DLC \(content.titleID.uppercased())", tool,
                                                  [keys, "--aoc", file.url.path(percentEncoded: false), out.path(percentEncoded: false), content.titleID], env)
                guard code == 0 else { throw NupError("nx_extract stopped on DLC \(content.titleID.uppercased()) (exit code \(code)).") }
            }

            if name.isEmpty, let gameName = control["name"], !gameName.isEmpty { name = gameName }
            // The name may have changed the file name; the check above was for the old one.
            guard let finalOutput = outputURL, !fm.fileExists(atPath: finalOutput.path(percentEncoded: false)) else {
                throw NupError("\(outputURL?.lastPathComponent ?? "The NUP") already exists. Move it away or delete it first.")
            }

            // Each package's control data (NACP) goes into its meta block: nxnative names the app, gives it its icon and
            // display version from it, and names a game it has no profile for after it (not after its title ID).
            var nacpArgs: [String] = []
            let baseNacp = meta.appending(path: "base/control.nacp")
            if haveBase, fm.fileExists(atPath: baseNacp.path(percentEncoded: false)) {
                nacpArgs += ["--nacp", "base=\(baseNacp.path(percentEncoded: false))"]
            }
            let updateNacp = meta.appending(path: "update/control.nacp")
            if let update, fm.fileExists(atPath: updateNacp.path(percentEncoded: false)) {
                nacpArgs += ["--nacp", "update:\(update.content.version)=\(updateNacp.path(percentEncoded: false))"]
            }
            let helper = try Self.installPackHelper()
            var packArgs = [helper.path(percentEncoded: false)] + nacpArgs + ["--", dump.path(percentEncoded: false), finalOutput.path(percentEncoded: false)]
            if !name.isEmpty { packArgs += ["--name", name] }
            if let icon { packArgs += ["--icon", icon.path(percentEncoded: false)] }
            if haveBase, let display = control["display version"], !display.isEmpty { packArgs += ["--display-version", display] }
            let code = try await runStage("Packing \(finalOutput.lastPathComponent)", python, packArgs, env) { line in
                // "pack: 1234/5678 files (21%)"
                guard line.hasPrefix("pack: "), let slash = line.firstIndex(of: "/"),
                      let done = Double(line[line.index(line.startIndex, offsetBy: 6)..<slash].trimmingCharacters(in: .whitespaces)),
                      let space = line[slash...].firstIndex(of: " "),
                      let total = Double(line[line.index(after: slash)..<space]), total > 0 else { return false }
                self.fraction = done / total
                return true
            }
            guard code == 0 else {
                try? fm.removeItem(at: finalOutput)
                throw NupError("nup pack stopped (exit code \(code)).")
            }

            if !keepExtracted { try? fm.removeItem(at: work) }
            endDate = .now
            fraction = 1
            append("Wrote \(finalOutput.path(percentEncoded: false))", .success)
            state = .succeeded(finalOutput)
        } catch is CancellationError {
            endDate = .now
            append("Cancelled. The partial files are in \(work.path(percentEncoded: false)).", .warning)
            state = .cancelled
        } catch {
            endDate = .now
            let message = (error as? NupError)?.message ?? error.localizedDescription
            append(message, .error)
            state = .failed(message)
        }
        running = nil
    }

    /// `nup pack` has no option for the NACP record (SPEC §5, type 0x0002). This wrapper runs it with each
    /// package's NACP added through the packer's own meta block writer, so the record is numbered exactly
    /// as the packer numbers its other records (nxnative reads both numberings).
    private static let packHelper = #"""
    #!/usr/bin/env python3
    # Written by the NUPTool app: `nup pack` with each package's control data (its NACP) in its meta block.
    # Usage: nup_pack_nacp.py [--nacp base=PATH] [--nacp update:VERSION=PATH] ... -- <nup pack arguments>
    import sys
    from nup import cli, format as F, meta as M

    NACP_SIZE = 0x4000

    def main():
        args = sys.argv[1:]
        split = args.index('--')
        nacps, opts = {}, args[:split]
        for flag, value in zip(opts[::2], opts[1::2]):
            if flag != '--nacp': sys.exit(f'unknown option {flag}')
            key, _, path = value.partition('=')
            with open(path, 'rb') as f: data = f.read()
            if len(data) != NACP_SIZE: sys.exit(f'{path}: {len(data)} bytes, not a NACP (0x4000 bytes)')
            nacps[key] = data
        write_block = M.meta_block
        def meta_block(pkg, dump_label, app_extra=b''):
            key = 'base' if pkg.kind == F.KIND_BASE else f'update:{pkg.version}' if pkg.kind == F.KIND_UPDATE else None
            data = nacps.get(key)
            if data: app_extra = F._tlv_s.pack(F.TLV_NACP, 0, len(data)) + data + app_extra
            return write_block(pkg, dump_label, app_extra)
        M.meta_block = meta_block
        return cli.main(['pack'] + args[split + 1:])

    sys.exit(main())
    """#

    private static func installPackHelper() throws -> URL {
        let folder = URL.applicationSupportDirectory.appending(path: "NUPTool", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "nup_pack_nacp.py")
        try packHelper.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func cancel() {
        guard state == .running else { return }
        cancelRequested = true
        state = .cancelling
        running?.terminate()
    }

    // MARK: - Steps

    /// Runs nx_extract and collects the control data it prints ("name …", "display version …").
    private func extract(_ title: String, _ tool: String, _ args: [String], _ env: [String: String]) async throws -> (Int32, [String: String]) {
        var info: [String: String] = [:]
        let code = try await runStage(title, tool, args, env) { line in
            for key in ["display version", "name"] where line.hasPrefix(key + " ") {
                info[key] = String(line.dropFirst(key.count + 1))
            }
            return false
        }
        return (code, info)
    }

    /// One stage: a process whose lines go to the log unless `handle` takes them (progress counters).
    private func runStage(_ title: String, _ executable: String, _ args: [String], _ env: [String: String],
                          handle: (String) -> Bool) async throws -> Int32 {
        if cancelRequested { throw CancellationError() }
        stageIndex += 1
        stageName = title
        fraction = nil
        append("[\(stageIndex)/\(stageCount)] \(title)", .stage)
        let process = try Shell.stream(executable, args, environment: env)
        running = process
        for await line in process.lines {
            if handle(line) { continue }
            if line.hasPrefix("[RED] ") {
                append(String(line.dropFirst(6)), .error)
            } else {
                append(line, .info)
            }
        }
        let code = await process.wait()
        running = nil
        if cancelRequested { throw CancellationError() }
        return code
    }

    /// nx_extract writes control.nacp and icon.jpg beside ExeFS/ and RomFS/; nup pack wants only exefs/ and romfs/ there.
    private func stashControl(from folder: URL, to destination: URL) throws -> URL? {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        var icon: URL?
        for name in ["control.nacp", "icon.jpg"] {
            let source = folder.appending(path: name)
            guard fm.fileExists(atPath: source.path(percentEncoded: false)) else { continue }
            let target = destination.appending(path: name)
            try? fm.removeItem(at: target)
            try fm.moveItem(at: source, to: target)
            if name == "icon.jpg" { icon = target }
        }
        return icon
    }

    /// ExeFS/ → exefs/, RomFS/ → romfs/: the names nup's discovery looks for. Two moves, as APFS is case-insensitive.
    private func normalizeCase(_ folder: URL) throws {
        let fm = FileManager.default
        for (from, to) in [("ExeFS", "exefs"), ("RomFS", "romfs")] {
            let source = folder.appending(path: from)
            guard (try? fm.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))?.contains(from) == true else { continue }
            let temp = folder.appending(path: "\(to).renaming")
            try fm.moveItem(at: source, to: temp)
            try fm.moveItem(at: temp, to: folder.appending(path: to))
        }
    }

    private func append(_ text: String, _ kind: LogLine.Kind) {
        log.append(LogLine(text: text, kind: kind))
        if log.count > 5000 { log.removeFirst(log.count - 5000) }
    }

    /// "The Legend of Zelda: Breath of the Wild" → "The Legend of Zelda Breath of the Wild".
    private static func fileSafe(_ name: String) -> String {
        var cleaned = name.replacingOccurrences(of: ":", with: "")
        cleaned = String(cleaned.map { "/\\".contains($0) ? "-" : $0 })
        while cleaned.contains("  ") { cleaned = cleaned.replacingOccurrences(of: "  ", with: " ") }
        return cleaned.trimmingCharacters(in: .whitespaces)
    }
}

private struct NupError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
