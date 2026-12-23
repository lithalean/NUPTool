//
//  Toolchain.swift
//  NUPTool
//
//  Checks what making a NUP needs (the extractor, prod.keys, Python and the
//  nup packer's zstandard) and runs the commands that install what is missing.
//

import Foundation
import Observation

@Observable
final class Toolchain {
    enum Status { case ok, missing, warning }

    struct Check: Identifiable {
        let id: String
        let title: String
        let status: Status
        let detail: String
        /// A shell command that fixes it, when one can run without sudo.
        var fix: String?
        /// What to do by hand when no command can.
        var manual: String?
    }

    private(set) var checks: [Check] = []
    private(set) var isChecking = false
    private(set) var lastChecked: Date?

    // Install runner state
    private(set) var isInstalling = false
    private(set) var installLog = ""
    private(set) var installTitle = ""

    var isReady: Bool { !checks.isEmpty && checks.allSatisfy { $0.status != .missing } }
    var missingCount: Int { checks.filter { $0.status == .missing }.count }

    static let pipPackages = ["zstandard>=0.22"]

    func run(_ preferences: Preferences) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false; lastChecked = .now }

        // Prefer this app's venv once it exists: Homebrew's bare Python cannot hold the packages (PEP 668).
        let venvPython = Preferences.venvURL.appending(path: "bin/python3").path(percentEncoded: false)
        let current = preferences.pythonPath
        if !FileManager.default.isExecutableFile(atPath: current)
            || (current.hasPrefix("/opt/homebrew/bin/") && FileManager.default.isExecutableFile(atPath: venvPython)) {
            preferences.pythonPath = Preferences.detectedPython() ?? current
        }

        var results: [Check] = [extractorCheck(preferences), keysCheck(preferences)]
        let python = await pythonCheck(preferences)
        results.append(python)
        if python.status == .ok {
            results.append(await nupCheck(preferences))
        }
        checks = results
    }

    private func extractorCheck(_ preferences: Preferences) -> Check {
        guard let tool = preferences.nxExtractURL else {
            let expected = preferences.nxExtractPath.isEmpty
                ? Preferences.bundledExtractorURL.path(percentEncoded: false) : preferences.nxExtractPath
            return Check(id: "extractor", title: "nx_extract", status: .missing,
                         detail: "Not found at \(expected).",
                         manual: "Choose nx_extract under Locations (nxnative's dm/tools/nx_extract_bin/nx_extract).")
        }
        preferences.clearQuarantine()
        let path = tool.path(percentEncoded: false)
        if getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) >= 0 {
            return Check(id: "extractor", title: "nx_extract", status: .missing,
                         detail: "macOS blocks it: the file was downloaded with a browser and is quarantined.",
                         fix: "xattr -d com.apple.quarantine \(Shell.quote(path))")
        }
        return Check(id: "extractor", title: "nx_extract", status: .ok, detail: path)
    }

    /// prod.keys is required: every NSP / XCI is read through it.
    private func keysCheck(_ preferences: Preferences) -> Check {
        // Keys not set, or moved away: pick up keys/prod.keys (or ~/.switch) if it is there now.
        if !FileManager.default.isReadableFile(atPath: preferences.prodKeysPath), let detected = Preferences.detectedKeys() {
            preferences.prodKeysPath = detected
        }
        let path = preferences.prodKeysPath
        let keysFolder = Preferences.keysFolderURL.path(percentEncoded: false)
        if path.isEmpty {
            return Check(id: "keys", title: "prod.keys", status: .missing, detail: "Not set. NSP / XCI files can't be read without it.",
                         manual: "Put your console's prod.keys in \(keysFolder), or choose it under Locations. It is only read, never copied.")
        }
        if !FileManager.default.isReadableFile(atPath: path) {
            return Check(id: "keys", title: "prod.keys", status: .missing, detail: "\(path) is not there any more.",
                         manual: "Choose your console's prod.keys under Locations.")
        }
        return Check(id: "keys", title: "prod.keys", status: .ok, detail: path)
    }

    /// The `nup` packer. Its source is this project's Tools/nup (on PYTHONPATH); the venv only needs `zstandard`.
    private func nupCheck(_ preferences: Preferences) async -> Check {
        let python = preferences.pythonPath
        let result = await Shell.run(python, ["-c", "import nup.cli; print(nup.__version__)"], environment: preferences.processEnvironment())
        if result.succeeded {
            return Check(id: "nup", title: "nup packer", status: .ok,
                         detail: "nup \(result.output.trimmingCharacters(in: .whitespacesAndNewlines)) (Tools/nup)")
        }
        let source = Preferences.nupURL.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: source + "/nup/cli.py") else {
            return Check(id: "nup", title: "nup packer", status: .missing,
                         detail: "Tools/nup is missing from the NUPTool project (\(source)).")
        }
        return Check(id: "nup", title: "nup packer", status: .missing,
                     detail: "Its zstandard package is not installed.",
                     fix: "\(Shell.quote(python)) -m pip install " + Self.pipPackages.map(Shell.quote).joined(separator: " "))
    }

    private func pythonCheck(_ preferences: Preferences) async -> Check {
        let python = preferences.pythonPath
        let brew = preferences.findTool("brew")
        let venv = Preferences.venvURL.path(percentEncoded: false)
        let venvPython = Preferences.venvURL.appending(path: "bin/python3").path(percentEncoded: false)
        let pipInstall = "\(Shell.quote(venvPython)) -m pip install " + Self.pipPackages.map(Shell.quote).joined(separator: " ")
        let brewFix = brew.map { "\(Shell.quote($0)) install python@3.13 && /opt/homebrew/bin/python3.13 -m venv \(Shell.quote(venv)) && \(pipInstall)" }

        guard !python.isEmpty, FileManager.default.isExecutableFile(atPath: python) else {
            let base = ["/opt/homebrew/bin/python3.13", "/opt/homebrew/bin/python3.14", "/opt/homebrew/bin/python3.12"]
                .first { FileManager.default.isExecutableFile(atPath: $0) }
            let fix = base.map { "\(Shell.quote($0)) -m venv \(Shell.quote(venv)) && \(pipInstall)" } ?? brewFix
            return Check(id: "python", title: "Python 3.10+", status: .missing,
                         detail: "No Python 3.10 or newer was found.", fix: fix,
                         manual: fix == nil ? "Install Homebrew from https://brew.sh, then Python 3.13." : nil)
        }

        let result = await Shell.run(python, ["-I", "-c", "import sys; print('%d.%d.%d' % sys.version_info[:3])"],
                                     environment: preferences.processEnvironment())
        let version = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let numbers = version.split(separator: ".").compactMap { Int($0) }
        guard result.succeeded, numbers.count >= 2 else {
            return Check(id: "python", title: "Python 3.10+", status: .missing, detail: "\(python) did not run: \(result.output)")
        }
        guard (numbers[0], numbers[1]) >= (3, 10) else {
            return Check(id: "python", title: "Python 3.10+", status: .missing,
                         detail: "\(python) is Python \(version); the nup packer needs 3.10 or newer.",
                         fix: brewFix, manual: "Then choose \(venvPython) as Python below.")
        }
        return Check(id: "python", title: "Python 3.10+", status: .ok, detail: "\(python) · \(version)")
    }

    /// Runs a fix command in a login shell and shows its output.
    func install(_ check: Check, preferences: Preferences) async {
        guard var command = check.fix, !isInstalling else { return }
        // Homebrew's own Python refuses pip installs (PEP 668): put zstandard in a venv instead.
        let python = preferences.pythonPath
        if check.id == "nup", python.hasPrefix("/opt/homebrew/") || python.hasPrefix("/usr/local/") {
            let venv = Preferences.venvURL.path(percentEncoded: false)
            let venvPython = Preferences.venvURL.appending(path: "bin/python3").path(percentEncoded: false)
            command = "\(Shell.quote(python)) -m venv \(Shell.quote(venv)) && \(Shell.quote(venvPython)) -m pip install "
                + Self.pipPackages.map(Shell.quote).joined(separator: " ")
        }
        isInstalling = true
        installTitle = check.title
        installLog = "$ \(command)\n"
        let result = await Shell.run("/bin/zsh", ["-l", "-c", command], environment: preferences.processEnvironment())
        installLog += result.output
        installLog += result.succeeded ? "\nDone.\n" : "\nFailed with exit code \(result.status).\n"
        isInstalling = false
        // A new venv's Python is the one the packer should use.
        if result.succeeded, let detected = Preferences.detectedPython(), detected != preferences.pythonPath,
           detected.hasPrefix(Preferences.venvURL.path(percentEncoded: false)) {
            preferences.pythonPath = detected
        }
        await run(preferences)
    }

    func dismissInstallLog() {
        guard !isInstalling else { return }
        installLog = ""
        installTitle = ""
    }
}
