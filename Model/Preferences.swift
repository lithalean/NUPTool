//
//  Preferences.swift
//  NUPTool
//
//  Where the extractor, the Python that runs the nup packer and the player's
//  prod.keys live (by default keys/prod.keys in this project). Kept in this
//  app's own user defaults.
//

import Foundation
import Observation

@Observable
final class Preferences {
    private enum Keys {
        static let python = "pythonPath"
        static let keys = "prodKeysPath"
        static let extractor = "nxExtractPath"
    }

    private let defaults = UserDefaults.standard

    /// The Python 3.10+ interpreter that runs the nup packer (it only needs `zstandard`).
    var pythonPath: String { didSet { defaults.set(pythonPath, forKey: Keys.python) } }
    /// The player's `prod.keys`. Chosen by the player; never bundled or copied.
    var prodKeysPath: String { didSet { defaults.set(prodKeysPath, forKey: Keys.keys) } }
    /// A chosen nx_extract; empty = the copy in this project's Tools/nx_extract_bin.
    var nxExtractPath: String { didSet { defaults.set(nxExtractPath, forKey: Keys.extractor) } }

    init() {
        // A saved Python that is empty or gone is looked for again.
        let savedPython = defaults.string(forKey: Keys.python).flatMap { FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil }
        pythonPath = savedPython ?? Self.detectedPython() ?? ""
        // Likewise a saved prod.keys that is empty or gone: the project's keys/ folder is looked at again.
        let savedKeys = defaults.string(forKey: Keys.keys).flatMap { FileManager.default.isReadableFile(atPath: $0) ? $0 : nil }
        prodKeysPath = savedKeys ?? Self.detectedKeys() ?? ""
        nxExtractPath = defaults.string(forKey: Keys.extractor) ?? ""
    }

    /// nxnative's NSP / XCI extractor (a native universal executable).
    var nxExtractURL: URL? {
        let tool = nxExtractPath.isEmpty ? Self.bundledExtractorURL : URL(filePath: nxExtractPath)
        guard FileManager.default.isExecutableFile(atPath: tool.path(percentEncoded: false)) else { return nil }
        return tool
    }

    /// A copy that came through a browser, AirDrop or a zip carries the quarantine flag, and macOS refuses to
    /// launch it ("Apple could not verify …") or kills it at launch (exit 137). Cleared before each job.
    func clearQuarantine() {
        guard let tool = nxExtractURL else { return }
        removexattr(tool.path(percentEncoded: false), "com.apple.quarantine", 0)
    }

    // MARK: - Detection

    /// This project's own folder (holding NUPTool.xcodeproj and Tools/): the nearest folder above this source
    /// file that holds the project, wherever the sources are moved inside it.
    static let projectURL: URL = {
        var folder = URL(filePath: #filePath).deletingLastPathComponent()
        while folder.pathComponents.count > 1 {
            if FileManager.default.fileExists(atPath: folder.appending(path: "NUPTool.xcodeproj").path(percentEncoded: false)) { return folder }
            folder.deleteLastPathComponent()
        }
        return URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }()

    /// The extractor kept in this project (copied from nxnative's dm/tools/nx_extract_bin).
    static var bundledExtractorURL: URL { projectURL.appending(path: "Tools/nx_extract_bin/nx_extract") }

    /// The `nup` packer (pure Python, MIT, github.com/a55uka/nup 0.1.0) kept in this project: put on PYTHONPATH,
    /// never installed, so only its `zstandard` dependency is needed in the venv.
    static var nupURL: URL { projectURL.appending(path: "Tools/nup", directoryHint: .isDirectory) }

    /// The project's own keys folder (git-ignored; the player puts their console's prod.keys in it).
    static var keysFolderURL: URL { projectURL.appending(path: "keys", directoryHint: .isDirectory) }

    /// prod.keys in the usual places: this project's keys/ folder, or ~/.switch (where Switch tools look).
    /// Anywhere else: Setup › prod.keys. Only prod.keys is needed: nx_extract reads title keys from the
    /// tickets inside each NSP, so a title.keys beside it is not used.
    static func detectedKeys() -> String? {
        [keysFolderURL.appending(path: "prod.keys"), URL.homeDirectory.appending(path: ".switch/prod.keys")]
            .map { $0.path(percentEncoded: false) }
            .first { FileManager.default.isReadableFile(atPath: $0) }
    }

    /// The venv this app suggests for `zstandard` (Homebrew's Python refuses a global `pip install`).
    static var venvURL: URL {
        URL.applicationSupportDirectory.appending(path: "NUPTool/venv", directoryHint: .isDirectory)
    }

    static var pythonCandidates: [String] {
        [
            venvURL.appending(path: "bin/python3").path(percentEncoded: false),
            // NXNative's venv already holds zstandard on a Mac that has both apps.
            URL.applicationSupportDirectory.appending(path: "NXNative/venv/bin/python3").path(percentEncoded: false),
            "/opt/homebrew/bin/python3.14",
            "/opt/homebrew/bin/python3.13",
            "/opt/homebrew/bin/python3.12",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
        ]
    }

    static func detectedPython() -> String? {
        pythonCandidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: - Child process environment

    /// A GUI app starts with a minimal PATH.
    var searchPath: [String] {
        var dirs: [String] = []
        if !pythonPath.isEmpty {
            dirs.append(URL(filePath: pythonPath).deletingLastPathComponent().path(percentEncoded: false))
        }
        dirs += ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        return dirs.filter { seen.insert($0).inserted }
    }

    func processEnvironment(extra: [String: String] = [:]) -> [String: String] {
        // Xcode runs this app with DYLD_* variables (previews insert a library); the tools it starts must not load them.
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("DYLD_") && !$0.key.hasPrefix("__XPC_DYLD_") }
        env["PATH"] = searchPath.joined(separator: ":")
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONPATH"] = Self.nupURL.path(percentEncoded: false)
        env.merge(extra) { _, new in new }
        return env
    }

    /// The first executable named `name` on the child processes' PATH.
    func findTool(_ name: String) -> String? {
        searchPath
            .map { URL(filePath: $0).appending(path: name).path(percentEncoded: false) }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
