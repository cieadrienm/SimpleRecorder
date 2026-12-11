import XCTest
import CryptoKit
@testable import SimpleRecorder

@MainActor
final class SimpleUpdaterTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "updater-test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
    }

    func testSemanticVersionComparison() {
        XCTAssertTrue(SimpleUpdater.isNewerVersion("1.1.0", than: "1.0.0"))
        XCTAssertTrue(SimpleUpdater.isNewerVersion("v1.0.1", than: "1.0.0"))
        XCTAssertTrue(SimpleUpdater.isNewerVersion("0.10.0", than: "0.9.1"))
        XCTAssertFalse(SimpleUpdater.isNewerVersion("0.9.1", than: "0.9.1"))
        XCTAssertFalse(SimpleUpdater.isNewerVersion("0.9.0", than: "0.9.1"))
        XCTAssertFalse(SimpleUpdater.isNewerVersion("1.0", than: "1.0.0"))

        // Build comparison when versions match
        XCTAssertTrue(SimpleUpdater.isNewerVersion("0.9.1", candidateBuild: 12, than: "0.9.1", currentBuild: 10))
        XCTAssertFalse(SimpleUpdater.isNewerVersion("0.9.1", candidateBuild: 10, than: "0.9.1", currentBuild: 10))
        XCTAssertFalse(SimpleUpdater.isNewerVersion("0.9.1", candidateBuild: 9, than: "0.9.1", currentBuild: 10))

        // SemVer 2.0 pre-release precedence (G83)
        XCTAssertTrue(SimpleUpdater.isNewerVersion("1.0.0", than: "1.0.0-beta.1"))
        XCTAssertFalse(SimpleUpdater.isNewerVersion("1.0.0-beta.1", than: "1.0.0"))
        XCTAssertTrue(SimpleUpdater.isNewerVersion("1.0.0-beta.2", than: "1.0.0-beta.1"))
        XCTAssertTrue(SimpleUpdater.isNewerVersion("1.0.0-rc.1", than: "1.0.0-beta.9"))
        XCTAssertFalse(SimpleUpdater.isNewerVersion("1.0.0-beta.1", than: "1.0.0-beta.2"))
    }

    func testParseMultiAppAndSingleManifestAndGitHubRelease() throws {
        let multiJSON = """
        {
          "net.cieadrienm.simplerecorder": {
            "version": "1.2.0",
            "build": 42,
            "url": "https://example.com/SimpleRecorder-1.2.0.zip",
            "sha256": "abc123",
            "notes_fr": "Nouveautés FR",
            "notes_en": "What's new EN"
          }
        }
        """.data(using: .utf8)!

        let multi = try SimpleUpdater.parseRelease(from: multiJSON)
        XCTAssertEqual(multi.version, "1.2.0")
        XCTAssertEqual(multi.build, 42)
        XCTAssertEqual(multi.downloadURL.absoluteString, "https://example.com/SimpleRecorder-1.2.0.zip")
        XCTAssertEqual(multi.sha256, "abc123")
        XCTAssertEqual(multi.notesFR, "Nouveautés FR")
        XCTAssertEqual(multi.notesEN, "What's new EN")

        let singleJSON = """
        {
          "version": "v1.3.0",
          "url": "https://example.com/SimpleRecorder-1.3.0.zip",
          "sha256": "def456",
          "notes": "Unified notes"
        }
        """.data(using: .utf8)!

        let single = try SimpleUpdater.parseRelease(from: singleJSON)
        XCTAssertEqual(single.version, "1.3.0")
        XCTAssertEqual(single.sha256, "def456")
        XCTAssertEqual(single.notesFR, "Unified notes")
        XCTAssertEqual(single.notesEN, "Unified notes")

        let githubJSON = """
        {
          "tag_name": "v1.4.0",
          "body": "GitHub release notes",
          "html_url": "https://github.com/cieadrienm/SimpleRecorder/releases/tag/v1.4.0",
          "assets": [
            {
              "name": "checksums.txt",
              "browser_download_url": "https://github.com/cieadrienm/SimpleRecorder/releases/download/v1.4.0/checksums.txt"
            },
            {
              "name": "SimpleRecorder-1.4.0.zip",
              "browser_download_url": "https://github.com/cieadrienm/SimpleRecorder/releases/download/v1.4.0/SimpleRecorder-1.4.0.zip"
            }
          ]
        }
        """.data(using: .utf8)!

        let gh = try SimpleUpdater.parseRelease(from: githubJSON)
        XCTAssertEqual(gh.version, "1.4.0")
        XCTAssertEqual(gh.downloadURL.absoluteString, "https://github.com/cieadrienm/SimpleRecorder/releases/download/v1.4.0/SimpleRecorder-1.4.0.zip")
        XCTAssertEqual(gh.notesFR, "GitHub release notes")
        XCTAssertEqual(gh.htmlURL?.absoluteString, "https://github.com/cieadrienm/SimpleRecorder/releases/tag/v1.4.0")
    }

    func testCustomManifestURLPriorityAndAutoCheckThrottling() {
        defaults.set("https://defaults.example.com/manifest.json", forKey: SimpleUpdater.updateURLDefaultsKey)
        let fromEnv = SimpleUpdater(
            defaults: defaults,
            environment: ["SIMPLE_UPDATE_URL": "https://env.example.com/manifest.json"],
            infoDictionary: [SimpleUpdater.infoPlistUpdateURLKey: "https://plist.example.com/manifest.json"]
        )
        XCTAssertEqual(fromEnv.customManifestURL?.absoluteString, "https://env.example.com/manifest.json")

        let fromDefaults = SimpleUpdater(
            defaults: defaults,
            environment: [:],
            infoDictionary: [SimpleUpdater.infoPlistUpdateURLKey: "https://plist.example.com/manifest.json"]
        )
        XCTAssertEqual(fromDefaults.customManifestURL?.absoluteString, "https://defaults.example.com/manifest.json")

        defaults.removeObject(forKey: SimpleUpdater.updateURLDefaultsKey)
        let fromPlist = SimpleUpdater(
            defaults: defaults,
            environment: [:],
            infoDictionary: [SimpleUpdater.infoPlistUpdateURLKey: "https://plist.example.com/manifest.json"]
        )
        XCTAssertEqual(fromPlist.customManifestURL?.absoluteString, "https://plist.example.com/manifest.json")

        let fallback = SimpleUpdater(defaults: defaults, environment: [:], infoDictionary: [:])
        XCTAssertNil(fallback.customManifestURL)
        XCTAssertEqual(fallback.githubLatestReleaseURL.absoluteString, "https://api.github.com/repos/cieadrienm/SimpleRecorder/releases/latest")

        // Auto-check persistence and 24-hour throttling
        XCTAssertTrue(fallback.autoCheckOnLaunch)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(fallback.shouldAutoCheck(now: t0, isTestEnvironment: true), "Skipped in test environment")
        XCTAssertTrue(fallback.shouldAutoCheck(now: t0, isTestEnvironment: false))

        defaults.set(t0.timeIntervalSince1970, forKey: SimpleUpdater.lastCheckDefaultsKey)
        XCTAssertFalse(fallback.shouldAutoCheck(now: t0.addingTimeInterval(3600), isTestEnvironment: false))
        XCTAssertTrue(fallback.shouldAutoCheck(now: t0.addingTimeInterval(24 * 3600 + 1), isTestEnvironment: false))

        fallback.autoCheckOnLaunch = false
        XCTAssertFalse(defaults.bool(forKey: SimpleUpdater.autoCheckDefaultsKey))
        XCTAssertFalse(fallback.shouldAutoCheck(now: t0.addingTimeInterval(48 * 3600), isTestEnvironment: false))
    }

    func testCheckForUpdatesTransitionsState() async {
        let manifest = """
        {
          "net.cieadrienm.simplerecorder": {
            "version": "2.0.0",
            "build": 99,
            "url": "https://example.com/SimpleRecorder-2.0.0.zip",
            "sha256": "",
            "notes_fr": "Version 2",
            "notes_en": "Version 2"
          }
        }
        """.data(using: .utf8)!

        let updater = SimpleUpdater(
            currentVersion: "0.9.1",
            currentBuild: 10,
            defaults: defaults,
            environment: ["SIMPLE_UPDATE_URL": "https://example.com/manifest.json"],
            dataLoader: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (manifest, response)
            }
        )

        await updater.performCheck(silent: false)
        guard case .updateAvailable(let info) = updater.state else {
            return XCTFail("Expected updateAvailable, got \(updater.state)")
        }
        XCTAssertEqual(info.version, "2.0.0")
        XCTAssertEqual(info.build, 99)

        let upToDateUpdater = SimpleUpdater(
            currentVersion: "2.0.0",
            currentBuild: 100,
            defaults: defaults,
            environment: ["SIMPLE_UPDATE_URL": "https://example.com/manifest.json"],
            dataLoader: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (manifest, response)
            }
        )
        await upToDateUpdater.performCheck(silent: false)
        XCTAssertEqual(upToDateUpdater.state, .upToDate("2.0.0"))
    }

    func testDownloadVerifyAndInstallSignedAppArchive() async throws {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("UpdaterArchiveTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        // Build a minimal valid ad-hoc signed .app bundle
        let appDir = workDir.appendingPathComponent("SimpleRecorder.app", isDirectory: true)
        let macOSDir = appDir.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)

        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>CFBundleExecutable</key>
            <string>SimpleRecorder</string>
            <key>CFBundleIdentifier</key>
            <string>net.cieadrienm.simplerecorder</string>
            <key>CFBundleName</key>
            <string>SimpleRecorder</string>
            <key>CFBundlePackageType</key>
            <string>APPL</string>
            <key>CFBundleShortVersionString</key>
            <string>1.5.0</string>
            <key>CFBundleVersion</key>
            <string>50</string>
        </dict>
        </plist>
        """
        try plist.write(to: appDir.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)

        let binURL = macOSDir.appendingPathComponent("SimpleRecorder")
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: binURL)

        let signProc = Process()
        signProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        signProc.arguments = ["--force", "--sign", "-", appDir.path]
        try signProc.run()
        signProc.waitUntilExit()
        XCTAssertEqual(signProc.terminationStatus, 0)

        let zipURL = workDir.appendingPathComponent("SimpleRecorder-1.5.0.zip")
        let dittoProc = Process()
        dittoProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        dittoProc.arguments = ["-c", "-k", "--keepParent", appDir.path, zipURL.path]
        try dittoProc.run()
        dittoProc.waitUntilExit()
        XCTAssertEqual(dittoProc.terminationStatus, 0)

        let zipData = try Data(contentsOf: zipURL)
        let zipHash = SimpleUpdater.sha256Hex(of: zipData)

        var installedNewApp: URL?
        var installedDestApp: URL?
        var didTerminate = false

        let currentApp = workDir.appendingPathComponent("Installed/SimpleRecorder.app")
        let updater = SimpleUpdater(
            currentVersion: "0.9.1",
            currentAppURL: currentApp,
            defaults: defaults,
            dataLoader: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (zipData, response)
            },
            installerHandler: { newApp, destApp in
                installedNewApp = newApp
                installedDestApp = destApp
            },
            terminateApp: {
                didTerminate = true
            }
        )

        // 1. Wrong SHA-256 must fail
        let badRelease = SimpleUpdater.ReleaseInfo(
            version: "1.5.0",
            build: 50,
            downloadURL: URL(string: "https://example.com/SimpleRecorder-1.5.0.zip")!,
            sha256: "0000000000000000000000000000000000000000000000000000000000000000"
        )
        await updater.performDownloadAndInstall(badRelease)
        guard case .failed = updater.state else {
            return XCTFail("Expected checksum failure, got \(updater.state)")
        }
        XCTAssertFalse(didTerminate)

        // 2. Matching SHA-256 succeeds and invokes installer + terminate
        let goodRelease = SimpleUpdater.ReleaseInfo(
            version: "1.5.0",
            build: 50,
            downloadURL: URL(string: "https://example.com/SimpleRecorder-1.5.0.zip")!,
            sha256: zipHash
        )
        await updater.performDownloadAndInstall(goodRelease)
        XCTAssertTrue(didTerminate)
        XCTAssertEqual(installedDestApp?.path, currentApp.path)
        XCTAssertEqual(installedNewApp?.lastPathComponent, "SimpleRecorder.app")
    }

    func testAtomicSwapScriptUsesBackupRollback() {
        let script = SimpleUpdater.makeSwapScript()
        XCTAssertTrue(script.contains("STAGED="))
        XCTAssertTrue(script.contains("BACKUP="))
        XCTAssertTrue(script.contains("mv \"$DEST\" \"$BACKUP\""))
        XCTAssertTrue(script.contains("mv \"$BACKUP\" \"$DEST\""))
        XCTAssertFalse(script.contains("rm -rf \"$DEST\""))
    }
}
