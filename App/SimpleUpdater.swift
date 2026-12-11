/*
 SimpleUpdater.swift
 Simple

 Copyright 2026 Adrien Mondot.
 All rights reserved.

 Redistribution and use in source and binary forms, with or without
 modification, are permitted provided that the following conditions are met:

 * Redistributions of source code must retain the above copyright
 notice, this list of conditions and the following disclaimer.

 * Redistributions in binary form must reproduce the above copyright
 notice, this list of conditions and the following disclaimer in the
 documentation and/or other materials provided with the distribution.

 THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
 ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDERS BE LIABLE FOR ANY
 DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
 LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
 ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
 SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

import Foundation
import CryptoKit
import AppKit
import SwiftUI

/// Lightweight, zero-dependency updater for SimpleRecorder.
///
/// Checks either a custom JSON manifest URL (`SIMPLE_UPDATE_URL`, `UserDefaults`, or `Info.plist`)
/// or the GitHub Releases API (`cieadrienm/SimpleRecorder`), verifies SHA-256 and code signing,
/// and replaces the application bundle in place.
@MainActor
final class SimpleUpdater: ObservableObject {
    nonisolated static let defaultRepo = "cieadrienm/SimpleRecorder"
    nonisolated static let defaultBundleID = "net.cieadrienm.simplerecorder"
    nonisolated static let updateURLDefaultsKey = "net.cieadrienm.simplerecorder.updateURL"
    nonisolated static let autoCheckDefaultsKey = "net.cieadrienm.simplerecorder.autoCheckUpdates"
    nonisolated static let lastCheckDefaultsKey = "net.cieadrienm.simplerecorder.lastUpdateCheck"
    nonisolated static let infoPlistUpdateURLKey = "SimpleUpdateURL"
    nonisolated static let autoCheckInterval: TimeInterval = 24 * 60 * 60

    struct ReleaseInfo: Equatable, Codable, Sendable {
        var version: String
        var build: Int?
        var downloadURL: URL
        var sha256: String
        var notesFR: String
        var notesEN: String
        var htmlURL: URL?

        init(
            version: String,
            build: Int? = nil,
            downloadURL: URL,
            sha256: String = "",
            notesFR: String = "",
            notesEN: String = "",
            htmlURL: URL? = nil
        ) {
            self.version = version
            self.build = build
            self.downloadURL = downloadURL
            self.sha256 = sha256
            self.notesFR = notesFR
            self.notesEN = notesEN
            self.htmlURL = htmlURL
        }

        var localizedNotes: String {
            let preferred = L(notesFR, notesEN).trimmingCharacters(in: .whitespacesAndNewlines)
            if !preferred.isEmpty { return preferred }
            let fallback = (!notesFR.isEmpty ? notesFR : notesEN).trimmingCharacters(in: .whitespacesAndNewlines)
            return fallback
        }
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case updateAvailable(ReleaseInfo)
        case downloading(Double)
        case installing
        case failed(String)
    }

    typealias DataLoader = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    typealias InstallerHandler = @MainActor (URL, URL) throws -> Void

    @Published private(set) var state: State = .idle
    @Published var isUpdateSheetPresented: Bool = false
    @Published var autoCheckOnLaunch: Bool {
        didSet {
            defaults.set(autoCheckOnLaunch, forKey: Self.autoCheckDefaultsKey)
        }
    }

    let repo: String
    let bundleIdentifier: String
    let currentVersion: String
    let currentBuild: Int?
    let currentAppURL: URL

    private let defaults: UserDefaults
    private let environment: [String: String]
    private let infoDictionary: [String: Any]
    private let dataLoader: DataLoader
    private let installerHandler: InstallerHandler?
    private let terminateApp: @MainActor () -> Void

    init(
        repo: String = SimpleUpdater.defaultRepo,
        bundleIdentifier: String = SimpleUpdater.defaultBundleID,
        currentVersion: String? = nil,
        currentBuild: Int? = nil,
        currentAppURL: URL = Bundle.main.bundleURL,
        defaults: UserDefaults = .standard,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary,
        dataLoader: DataLoader? = nil,
        installerHandler: InstallerHandler? = nil,
        terminateApp: (@MainActor () -> Void)? = nil
    ) {
        self.repo = repo
        self.bundleIdentifier = bundleIdentifier
        self.defaults = defaults
        self.environment = environment
        let info = infoDictionary ?? [:]
        self.infoDictionary = info
        self.currentAppURL = currentAppURL

        if let currentVersion, !currentVersion.isEmpty, currentVersion != "dev" {
            self.currentVersion = Self.normalizeVersion(currentVersion)
        } else if let plistVersion = info["CFBundleShortVersionString"] as? String,
                  !plistVersion.isEmpty, !plistVersion.hasPrefix("@") {
            self.currentVersion = Self.normalizeVersion(plistVersion)
        } else {
            self.currentVersion = "0.9.5"
        }

        if let currentBuild {
            self.currentBuild = currentBuild
        } else if let plistBuild = info["CFBundleVersion"] as? String,
                  let parsed = Int(plistBuild.trimmingCharacters(in: .whitespacesAndNewlines)) {
            self.currentBuild = parsed
        } else {
            self.currentBuild = nil
        }

        if defaults.object(forKey: Self.autoCheckDefaultsKey) == nil {
            self.autoCheckOnLaunch = true
        } else {
            self.autoCheckOnLaunch = defaults.bool(forKey: Self.autoCheckDefaultsKey)
        }

        self.dataLoader = dataLoader ?? { request in
            try await URLSession.shared.data(for: request)
        }
        self.installerHandler = installerHandler
        self.terminateApp = terminateApp ?? {
            NSApp.terminate(nil)
        }
    }

    // MARK: - Configuration & Throttling

    /// Whether the process is running inside XCTest or a headless non-app environment.
    nonisolated static var isRunningTestsOrHeadless: Bool {
        let env = ProcessInfo.processInfo.environment
        if NSClassFromString("XCTestCase") != nil { return true }
        if env["XCTestConfigurationFilePath"] != nil { return true }
        if env["SIMPLE_DISABLE_UPDATE_CHECK"] == "1" { return true }
        let args = CommandLine.arguments
        if args.contains("--self-test") || args.contains("--snapshot") || args.contains("--version") || args.contains("--help") {
            return true
        }
        if Bundle.main.bundleURL.pathExtension != "app" { return true }
        return false
    }

    /// Custom manifest URL if configured via `SIMPLE_UPDATE_URL`, `UserDefaults`, or `Info.plist`.
    var customManifestURL: URL? {
        if let envURL = environment["SIMPLE_UPDATE_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envURL.isEmpty, let url = URL(string: envURL), url.scheme != nil {
            return url
        }
        if let defaultsURL = defaults.string(forKey: Self.updateURLDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !defaultsURL.isEmpty, let url = URL(string: defaultsURL), url.scheme != nil {
            return url
        }
        if let plistURL = (infoDictionary[Self.infoPlistUpdateURLKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !plistURL.isEmpty, !plistURL.hasPrefix("@"), let url = URL(string: plistURL), url.scheme != nil {
            return url
        }
        return nil
    }

    /// The GitHub Releases latest endpoint for `repo`.
    var githubLatestReleaseURL: URL {
        URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    }

    /// Returns whether an automatic launch check should run at `now`.
    func shouldAutoCheck(now: Date = Date(), isTestEnvironment: Bool = SimpleUpdater.isRunningTestsOrHeadless) -> Bool {
        if isTestEnvironment { return false }
        guard autoCheckOnLaunch else { return false }
        if let lastTimestamp = defaults.object(forKey: Self.lastCheckDefaultsKey) as? Double {
            let elapsed = now.timeIntervalSince1970 - lastTimestamp
            if elapsed >= 0 && elapsed < Self.autoCheckInterval {
                return false
            }
        }
        return true
    }

    /// Performs the throttled launch check if due.
    func performLaunchCheckIfNeeded(now: Date = Date(), isTestEnvironment: Bool = SimpleUpdater.isRunningTestsOrHeadless) {
        guard shouldAutoCheck(now: now, isTestEnvironment: isTestEnvironment) else { return }
        checkForUpdates(silent: true, now: now)
    }

    /// Opens the update sheet and starts a manual update check.
    func presentUpdateSheetAndCheck() {
        isUpdateSheetPresented = true
        checkForUpdates(silent: false)
    }

    // MARK: - Checking for Updates

    func checkForUpdates(silent: Bool = false, now: Date = Date()) {
        switch state {
        case .checking, .downloading, .installing:
            return
        default:
            break
        }

        if !silent {
            state = .checking
        }

        Task { @MainActor in
            await performCheck(silent: silent, now: now)
        }
    }

    func performCheck(silent: Bool = false, now: Date = Date()) async {
        if !silent {
            state = .checking
        }
        defaults.set(now.timeIntervalSince1970, forKey: Self.lastCheckDefaultsKey)

        let targetURL = customManifestURL ?? githubLatestReleaseURL
        var request = URLRequest(url: targetURL)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json, application/json", forHTTPHeaderField: "Accept")
        request.setValue("SimpleRecorder/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await dataLoader(request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw UpdaterError.httpStatus(http.statusCode)
            }
            let release = try Self.parseRelease(from: data, bundleIdentifier: bundleIdentifier)
            if Self.isNewerVersion(
                release.version,
                candidateBuild: release.build,
                than: currentVersion,
                currentBuild: currentBuild
            ) {
                state = .updateAvailable(release)
            } else {
                state = silent ? .idle : .upToDate(currentVersion)
            }
        } catch {
            if silent {
                if case .checking = state {
                    state = .idle
                }
            } else {
                state = .failed(Self.describeError(error))
            }
        }
    }

    // MARK: - Downloading & Installing

    func downloadAndInstall(_ release: ReleaseInfo) {
        switch state {
        case .downloading, .installing:
            return
        default:
            break
        }

        Task { @MainActor in
            await performDownloadAndInstall(release)
        }
    }

    func performDownloadAndInstall(_ release: ReleaseInfo) async {
        state = .downloading(0.05)

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("SimpleUpdater-\(UUID().uuidString)", isDirectory: true)

        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let zipURL = tempDir.appendingPathComponent("update.zip")

            var request = URLRequest(url: release.downloadURL)
            request.timeoutInterval = 120
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("SimpleRecorder/\(currentVersion)", forHTTPHeaderField: "User-Agent")

            state = .downloading(0.25)
            let (zipData, response) = try await dataLoader(request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw UpdaterError.httpStatus(http.statusCode)
            }
            state = .downloading(0.85)

            let expectedHash = release.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let currentAppURL = self.currentAppURL
            state = .downloading(1.0)
            state = .installing

            let extractDir = tempDir.appendingPathComponent("extracted", isDirectory: true)
            let newAppURL: URL = try await Task.detached(priority: .userInitiated) {
                if !expectedHash.isEmpty {
                    let actualHash = Self.sha256Hex(of: zipData)
                    guard actualHash == expectedHash else {
                        throw UpdaterError.checksumMismatch(expected: expectedHash, actual: actualHash)
                    }
                }
                try zipData.write(to: zipURL, options: .atomic)
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
                try Self.extractZip(at: zipURL, to: extractDir)
                guard let appURL = Self.findAppBundle(in: extractDir) else {
                    throw UpdaterError.appBundleNotFound
                }
                try Self.verifyCodeSignature(of: appURL, matchingCurrentApp: currentAppURL)
                return appURL
            }.value

            let destinationURL = Self.resolveDestinationAppURL(from: currentAppURL)
            if let installerHandler {
                try installerHandler(newAppURL, destinationURL)
            } else {
                try Self.spawnDetachedReplacement(newAppURL: newAppURL, destinationURL: destinationURL, tempDir: tempDir)
            }
            terminateApp()
        } catch {
            try? fm.removeItem(at: tempDir)
            state = .failed(Self.describeError(error))
        }
    }

    // MARK: - Parsing & Version Comparison

    enum UpdaterError: Error, Equatable {
        case httpStatus(Int)
        case invalidManifest
        case noZipAsset
        case checksumMismatch(expected: String, actual: String)
        case extractionFailed(String)
        case appBundleNotFound
        case invalidCodeSignature(String)
        case teamIdentifierMismatch(expected: String, actual: String?)
        case installerLaunchFailed(String)
    }

    static func describeError(_ error: Error) -> String {
        if let updaterError = error as? UpdaterError {
            switch updaterError {
            case .httpStatus(let code):
                return L("Serveur de mise à jour indisponible (HTTP \(code)).", "Update server returned HTTP \(code).")
            case .invalidManifest:
                return L("Format de manifeste de mise à jour invalide.", "Invalid update manifest format.")
            case .noZipAsset:
                return L(" aucune archive .zip trouvée dans la publication.", "No .zip archive found in release.")
                    .trimmingCharacters(in: .whitespaces)
            case .checksumMismatch:
                return L("La somme de contrôle SHA-256 ne correspond pas.", "SHA-256 checksum verification failed.")
            case .extractionFailed(let detail):
                return L("Échec de la décompression : \(detail)", "Archive extraction failed: \(detail)")
            case .appBundleNotFound:
                return L("Aucune application (.app) trouvée dans l’archive.", "No application (.app) found in the archive.")
            case .invalidCodeSignature:
                return L("La signature de code de la mise à jour est invalide.", "The downloaded update has an invalid code signature.")
            case .teamIdentifierMismatch(let expected, let actual):
                return L(
                    "Identifiant d’équipe de signature différent (attendu : \(expected), reçu : \(actual ?? "aucun")).",
                    "Code signing TeamIdentifier mismatch (expected \(expected), got \(actual ?? "none"))."
                )
            case .installerLaunchFailed(let detail):
                return L("Impossible de lancer l’installateur : \(detail)", "Failed to launch installer: \(detail)")
            }
        }
        return error.localizedDescription
    }

    static func normalizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    /// Compares two semantic version strings (including SemVer 2.0 pre-release precedence and optional build numbers).
    static func isNewerVersion(
        _ candidate: String,
        candidateBuild: Int? = nil,
        than current: String,
        currentBuild: Int? = nil
    ) -> Bool {
        let cand = parseSemVer(candidate)
        let curr = parseSemVer(current)
        let count = max(cand.core.count, curr.core.count)
        for i in 0..<count {
            let a = i < cand.core.count ? cand.core[i] : 0
            let b = i < curr.core.count ? curr.core[i] : 0
            if a != b {
                return a > b
            }
        }
        switch (cand.prerelease.isEmpty, curr.prerelease.isEmpty) {
        case (true, false): return true
        case (false, true): return false
        case (false, false):
            let pCount = max(cand.prerelease.count, curr.prerelease.count)
            for i in 0..<pCount {
                if i >= cand.prerelease.count { return false }
                if i >= curr.prerelease.count { return true }
                let a = cand.prerelease[i]
                let b = curr.prerelease[i]
                if a == b { continue }
                switch (Int(a), Int(b)) {
                case let (ai?, bi?): return ai > bi
                case (.some, .none): return false
                case (.none, .some): return true
                case (.none, .none): return a > b
                }
            }
        case (true, true):
            break
        }
        if let candidateBuild, let currentBuild {
            return candidateBuild > currentBuild
        }
        return false
    }

    private static func parseSemVer(_ version: String) -> (core: [Int], prerelease: [String]) {
        let normalized = normalizeVersion(version)
        let noBuild = normalized.split(separator: "+", maxSplits: 1).first.map(String.init) ?? normalized
        let parts = noBuild.split(separator: "-", maxSplits: 1)
        let coreStr = parts.first.map(String.init) ?? noBuild
        let core = coreStr.split(separator: ".").map { part in
            let digits = part.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
        let pre = parts.count > 1 ? parts[1].split(separator: ".").map(String.init) : []
        return (core, pre)
    }

    /// Parses either a custom manifest (multi-app dictionary or single object) or a GitHub Releases API response.
    static func parseRelease(from data: Data, bundleIdentifier: String = defaultBundleID) throws -> ReleaseInfo {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdaterError.invalidManifest
        }

        // 1. GitHub Releases API format (`tag_name` + `assets`)
        if root["tag_name"] != nil || root["assets"] != nil {
            return try parseGitHubReleaseDictionary(root)
        }

        // 2. Multi-app manifest keyed by bundle ID
        if let appDict = root[bundleIdentifier] as? [String: Any] {
            return try parseManifestEntry(appDict)
        }
        if let legacyDict = root["net.am-cb.simple-recorder"] as? [String: Any] {
            return try parseManifestEntry(legacyDict)
        }

        // 3. Single-object manifest
        return try parseManifestEntry(root)
    }

    private static func parseManifestEntry(_ dict: [String: Any]) throws -> ReleaseInfo {
        guard let rawVersion = (dict["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawVersion.isEmpty else {
            throw UpdaterError.invalidManifest
        }
        let urlString = (dict["url"] as? String) ?? (dict["download_url"] as? String)
        guard let rawURL = urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawURL.isEmpty,
              let downloadURL = URL(string: rawURL) else {
            throw UpdaterError.invalidManifest
        }

        let build: Int?
        if let intBuild = dict["build"] as? Int {
            build = intBuild
        } else if let strBuild = dict["build"] as? String, let parsed = Int(strBuild) {
            build = parsed
        } else {
            build = nil
        }

        let sha256 = (dict["sha256"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let genericNotes = (dict["notes"] as? String) ?? ""
        let notesFR = (dict["notes_fr"] as? String) ?? genericNotes
        let notesEN = (dict["notes_en"] as? String) ?? genericNotes
        let htmlURL = (dict["html_url"] as? String).flatMap(URL.init(string:))

        return ReleaseInfo(
            version: normalizeVersion(rawVersion),
            build: build,
            downloadURL: downloadURL,
            sha256: sha256,
            notesFR: notesFR,
            notesEN: notesEN,
            htmlURL: htmlURL
        )
    }

    private static func parseGitHubReleaseDictionary(_ dict: [String: Any]) throws -> ReleaseInfo {
        guard let tagName = (dict["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tagName.isEmpty else {
            throw UpdaterError.invalidManifest
        }
        let version = normalizeVersion(tagName)
        guard !version.isEmpty else {
            throw UpdaterError.invalidManifest
        }
        let assets = (dict["assets"] as? [[String: Any]]) ?? []
        let zipAsset = assets.first { asset in
            if let name = (asset["name"] as? String)?.lowercased(), name.hasSuffix(".zip") {
                return true
            }
            if let url = (asset["browser_download_url"] as? String)?.lowercased(), url.hasSuffix(".zip") {
                return true
            }
            return false
        }
        guard let zipAsset,
              let urlString = zipAsset["browser_download_url"] as? String,
              let downloadURL = URL(string: urlString) else {
            throw UpdaterError.noZipAsset
        }

        let body = (dict["body"] as? String) ?? ""
        let htmlURL = (dict["html_url"] as? String).flatMap(URL.init(string:))
        return ReleaseInfo(
            version: version,
            build: nil,
            downloadURL: downloadURL,
            sha256: "",
            notesFR: body,
            notesEN: body,
            htmlURL: htmlURL
        )
    }

    // MARK: - Crypto, Archive & Code Signing Helpers

    nonisolated static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func extractZip(at zipURL: URL, to destinationDir: URL) throws {
        let result = try runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/ditto"),
            arguments: ["-x", "-k", zipURL.path, destinationDir.path]
        )
        guard result.exitCode == 0 else {
            throw UpdaterError.extractionFailed(result.stderr.isEmpty ? "exit \(result.exitCode)" : result.stderr)
        }
    }

    nonisolated static func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]),
           let direct = items.first(where: { $0.pathExtension.lowercased() == "app" }) {
            return direct
        }
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return nil
        }
        for case let fileURL as URL in enumerator {
            if fileURL.pathExtension.lowercased() == "app" {
                return fileURL
            }
        }
        return nil
    }

    nonisolated static func verifyCodeSignature(of newAppURL: URL, matchingCurrentApp currentAppURL: URL) throws {
        let verifyResult = try runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/codesign"),
            arguments: ["--verify", "--deep", "--strict", newAppURL.path]
        )
        guard verifyResult.exitCode == 0 else {
            throw UpdaterError.invalidCodeSignature(verifyResult.stderr)
        }

        if currentAppURL.pathExtension.lowercased() == "app",
           FileManager.default.fileExists(atPath: currentAppURL.path),
           let currentTeam = teamIdentifier(forAppAt: currentAppURL) {
            let newTeam = teamIdentifier(forAppAt: newAppURL)
            guard newTeam == currentTeam else {
                throw UpdaterError.teamIdentifierMismatch(expected: currentTeam, actual: newTeam)
            }
        }
    }

    nonisolated static func teamIdentifier(forAppAt appURL: URL) -> String? {
        guard let result = try? runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/codesign"),
            arguments: ["-dv", appURL.path]
        ) else {
            return nil
        }
        let combined = result.stderr + "\n" + result.stdout
        for line in combined.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("TeamIdentifier=") {
                let value = String(line.dropFirst("TeamIdentifier=".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty && value != "not set" {
                    return value
                }
                return nil
            }
        }
        return nil
    }

    static func resolveDestinationAppURL(from currentAppURL: URL) -> URL {
        if currentAppURL.pathExtension.lowercased() == "app" {
            return currentAppURL
        }
        return URL(fileURLWithPath: "/Applications/SimpleRecorder.app")
    }

    nonisolated static func makeSwapScript() -> String {
        """
        set -eu
        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 50 ]; do
            sleep 0.2
            i=$((i + 1))
        done
        STAGED="${DEST}.new"
        BACKUP="${DEST}.bak"
        rm -rf "$STAGED" "$BACKUP"
        /usr/bin/ditto "$NEW_APP" "$STAGED"
        /usr/bin/xattr -dr com.apple.quarantine "$STAGED" 2>/dev/null || true
        if [ -e "$DEST" ]; then
            mv "$DEST" "$BACKUP"
        fi
        if mv "$STAGED" "$DEST"; then
            rm -rf "$BACKUP" 2>/dev/null || true
        else
            if [ -e "$BACKUP" ]; then mv "$BACKUP" "$DEST" 2>/dev/null || true; fi
            rm -rf "$STAGED" "$TEMP_DIR" 2>/dev/null || true
            exit 1
        fi
        /usr/bin/open "$DEST"
        rm -rf "$TEMP_DIR" 2>/dev/null || true
        """
    }

    static func spawnDetachedReplacement(newAppURL: URL, destinationURL: URL, tempDir: URL? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", makeSwapScript()]
        var env = ProcessInfo.processInfo.environment
        env["PID"] = "\(ProcessInfo.processInfo.processIdentifier)"
        env["DEST"] = destinationURL.path
        env["NEW_APP"] = newAppURL.path
        env["TEMP_DIR"] = tempDir?.path ?? ""
        process.environment = env
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw UpdaterError.installerLaunchFailed(error.localizedDescription)
        }
    }

    private struct ProcessResult {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private nonisolated static func runProcess(executableURL: URL, arguments: [String]) throws -> ProcessResult {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        // Drain both pipes concurrently before waitUntilExit() to prevent >64 KB pipe buffer deadlocks.
        let group = DispatchGroup()
        var outData = Data()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        return ProcessResult(
            exitCode: process.terminationStatus,
            stdout: String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            stderr: String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
    }
}

// MARK: - Update Sheet View

struct UpdateSheetView: View {
    @ObservedObject var updater: SimpleUpdater
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                SimpleRecorderIconView(size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Mise à jour de SimpleRecorder", "SimpleRecorder Update"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(L("Version actuelle : v\(updater.currentVersion)", "Current version: v\(updater.currentVersion)"))
                        .font(Theme.mono(11))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textDim)
                }
                Spacer()
            }

            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)

            contentView

            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)

            HStack {
                Toggle(
                    L("Rechercher automatiquement au lancement", "Check automatically on launch"),
                    isOn: $updater.autoCheckOnLaunch
                )
                .font(.system(size: 11))
                .foregroundStyle(Theme.textDim)

                Spacer()

                actionButtons
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var contentView: some View {
        switch updater.state {
        case .idle, .checking:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(L("Recherche de mises à jour…", "Checking for updates…"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.text)
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)

        case .upToDate(let version):
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.online)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("SimpleRecorder est à jour.", "SimpleRecorder is up to date."))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(L("SimpleRecorder est à jour (v\(version)).", "SimpleRecorder is up to date (v\(version))."))
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textDim)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)

        case .updateAvailable(let release):
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.accent)
                    Text(L("Nouvelle version disponible : v\(release.version)", "New version available: v\(release.version)"))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                }

                if !release.localizedNotes.isEmpty {
                    ScrollView {
                        Text(release.localizedNotes)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(height: 120)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.background))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
                }
            }

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Téléchargement de la mise à jour…", "Downloading update…"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
                ProgressView(value: max(0.05, min(1.0, progress)))
                    .progressViewStyle(.linear)
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)

        case .installing:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(L("Vérification et installation…", "Verifying and installing…"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)

        case .failed(let message):
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.record)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("La vérification a échoué", "Update check failed"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch updater.state {
        case .updateAvailable(let release):
            Button(L("Plus tard", "Later")) {
                close()
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(L("Reporter la mise à jour", "Postpone update"))
            Button(L("Installer et relancer", "Install and Relaunch")) {
                updater.downloadAndInstall(release)
            }
            .keyboardShortcut(.defaultAction)
            .accessibilityLabel(L("Télécharger et installer la mise à jour", "Download and install update"))

        case .failed:
            Button(L("Réessayer", "Retry")) {
                updater.checkForUpdates(silent: false)
            }
            .accessibilityLabel(L("Vérifier à nouveau les mises à jour", "Check for updates again"))
            Button(L("Fermer", "Close")) {
                close()
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(L("Fermer la fenêtre de mise à jour", "Close update window"))

        case .downloading, .installing:
            Button(L("Fermer", "Close")) {
                close()
            }
            .disabled(true)
            .accessibilityLabel(L("Fermer la fenêtre de mise à jour", "Close update window"))

        default:
            Button(L("Rechercher à nouveau", "Check Again")) {
                updater.checkForUpdates(silent: false)
            }
            .disabled(updater.state == .checking)
            .accessibilityLabel(L("Rechercher des mises à jour", "Check for updates"))
            Button("OK") {
                close()
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(L("Fermer la fenêtre de mise à jour", "Close update window"))
        }
    }
}
