/*
 Snapshot.swift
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

import AppKit
import AVFoundation
import Metal
import RecorderKit
import SwiftUI

/// Headless CLI commands (`--version`, `--help`, `--self-test`, `--snapshot`).
/// Always runs against isolated temporary UserDefaults and synthetic sources so Adrien's real preferences are never touched.
enum RecorderCLI {
    /// Inspects `CommandLine.arguments` and runs CLI commands if present, exiting the process on completion.
    @MainActor
    static func handleIfRequested() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty else { return }

        if args.contains("--version") || args.contains("-v") {
            print(versionLine())
            exit(0)
        }
        if args.contains("--help") || args.contains("-h") {
            print(helpText())
            exit(0)
        }
        if args.contains("--self-test") {
            let ok = runSelfTest()
            exit(ok ? 0 : 1)
        }
        if let idx = args.firstIndex(of: "--snapshot") {
            let path = (idx + 1 < args.count && !args[idx + 1].hasPrefix("-")) ? args[idx + 1] : nil
            guard let path else {
                fputs("error: --snapshot requires an output PNG path\n", stderr)
                exit(2)
            }
            var viewName = "window"
            if let vIdx = args.firstIndex(of: "--view"), vIdx + 1 < args.count {
                viewName = args[vIdx + 1].lowercased()
            }
            let ok = runSnapshot(to: path, viewName: viewName)
            exit(ok ? 0 : 1)
        }
    }

    static let fallbackVersion = "0.9.5"

    static func versionLine() -> String {
        let isBundle = Bundle.main.bundleURL.pathExtension == "app"
        let version: String = {
            if isBundle,
               let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
               !v.isEmpty, !v.hasPrefix("@") {
                return "v\(v)"
            }
            return "v\(fallbackVersion)"
        }()
        let build: String? = isBundle
            ? (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap {
                (!$0.isEmpty && !$0.hasPrefix("@")) ? $0 : nil
            }
            : nil
        let date: String? = {
            if isBundle,
               let d = Bundle.main.object(forInfoDictionaryKey: "CFBundleBuildDate") as? String,
               !d.isEmpty, !d.hasPrefix("@") {
                return d
            }
            if let url = Bundle.main.executableURL,
               let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let mtime = attrs[.modificationDate] as? Date {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.dateFormat = "yyyy-MM-dd HH:mm"
                return df.string(from: mtime)
            }
            return nil
        }()
        var line = "\(SimpleRecorderApp.name) \(version)"
        if let build { line += " (\(build))" }
        if let date { line += " — \(date)" }
        return line
    }

    static func helpText() -> String {
        if AppLanguage.current.resolved == .en {
            return """
            SimpleRecorder — Native macOS Syphon, NDI & computer sound recorder (cie Adrien M)

            Usage:
              SimpleRecorder [options]

            Options:
              --version, -v                 Print version and exit
              --help, -h                    Show this help and exit
              --self-test                   Run end-to-end synthetic recording & UI self-test
              --snapshot <png>              Render window off-screen to PNG and exit
              --view <name>                 Target view for --snapshot (window, about, shortcuts, settings)
              --lang fr|en                  Override interface language for this run

            Environment:
              SIMPLE_OSC_PORT               UDP port for OSC control (default: 9230)
              SIMPLE_OSCQUERY_PORT          HTTP port for OSCQuery (default: 9231)
              SIMPLE_NDI_LIBRARY            Explicit path to libndi.dylib
            """
        }
        return """
        SimpleRecorder — Enregistreur natif macOS Syphon, NDI et son système (cie Adrien M)

        Usage :
          SimpleRecorder [options]

        Options :
          --version, -v                 Affiche la version et quitte
          --help, -h                    Affiche cette aide et quitte
          --self-test                   Exécute l’auto-test complet (encodage synthétique & rendu UI)
          --snapshot <png>              Rend la fenêtre hors écran en PNG et quitte
          --view <nom>                  Vue cible pour --snapshot (window, about, shortcuts, settings)
          --lang fr|en                  Force la langue de l’interface pour cette exécution

        Variables d’environnement :
          SIMPLE_OSC_PORT               Port UDP OSC (défaut : 9230)
          SIMPLE_OSCQUERY_PORT          Port HTTP OSCQuery (défaut : 9231)
          SIMPLE_NDI_LIBRARY            Chemin explicite vers libndi.dylib
        """
    }

    @MainActor
    private static func runSnapshot(to path: String, viewName: String) -> Bool {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fputs("error: Metal device unavailable\n", stderr)
            return false
        }
        let suite = "SimpleRecorder-snapshot-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return false }
        defer { defaults.removePersistentDomain(forName: suite) }

        let directory = SyntheticDirectory()
        let controller = RecorderController(device: device, directory: directory, defaults: defaults)
        controller.ndiAvailable = true
        controller.addSource(matching: "main view - eMotion")
        controller.addSource(matching: "STUDIO (Camera 1)")
        controller.output = "both"
        controller.layout = "focus"
        controller.sound = "STUDIO (Camera 1)"
        controller.name = "Répétition"
        let model = RecorderModel(controller: controller, ndiOffReason: "", defaults: defaults)
        model.savePreset(named: "Spectacle 60fps")

        // Deliver synthetic frames & sound so sources show online with resolution & audio indicator
        if let tex1 = makeTestTexture(device: device, width: 1280, height: 720, r: 40, g: 120, b: 150),
           let tex2 = makeTestTexture(device: device, width: 640, height: 360, r: 160, g: 110, b: 50) {
            directory.deliver(title: "main view - eMotion", texture: tex1)
            directory.deliver(title: "STUDIO (Camera 1)", texture: tex2)
            let silence = SourceSound.silence(ofFrameCount: 960, sampleRate: 48000)
            directory.deliverSound(title: "STUDIO (Camera 1)", sound: silence)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let rootView: AnyView
        let size: NSSize
        switch viewName {
        case "about":
            rootView = AnyView(AboutView(model: model, openHelp: {}, close: {}))
            size = NSSize(width: 650, height: 475)
        case "shortcuts":
            rootView = AnyView(ShortcutsView(version: model.version, close: {}))
            size = NSSize(width: 720, height: 330)
        case "settings", "preferences":
            rootView = AnyView(PreferencesView(model: model))
            size = NSSize(width: 480, height: 390)
        case "compact":
            rootView = AnyView(ContentView(model: model))
            size = NSSize(width: 1024, height: 680)
        default:
            rootView = AnyView(ContentView(model: model))
            size = NSSize(width: 1100, height: 680)
        }

        guard let pngData = renderOffscreen(rootView, size: size) else {
            fputs("error: failed to render snapshot\n", stderr)
            return false
        }
        let url = URL(fileURLWithPath: path)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try pngData.write(to: url)
            print("snapshot written to \(path) (\(pngData.count) bytes)")
            return true
        } catch {
            fputs("error: \(error.localizedDescription)\n", stderr)
            return false
        }
    }

    @MainActor
    private static func runSelfTest() -> Bool {
        func fail(_ message: String) -> Bool {
            fputs("SELF-TEST FAILED: \(message)\n", stderr)
            return false
        }

        // 1. Metal device
        guard let device = MTLCreateSystemDefaultDevice() else {
            return fail("Metal device unavailable")
        }

        // 2. FramePacer cadence check
        let pacer = FramePacer(framesPerSecond: 30.0)
        var kept = 0
        for i in 0..<60 {
            let t = 100.0 + Double(i) / 60.0
            if pacer.decisionForFrame(atTime: t).keep.boolValue { kept += 1 }
        }
        guard kept >= 29 && kept <= 31 else {
            return fail("FramePacer kept \(kept) frames for 1s @ 60->30fps")
        }

        // 3. Layout geometry check
        let layout = Layout(
            kind: .row,
            sourceSizes: [NSValue(size: NSSize(width: 1280, height: 720)), NSValue(size: NSSize(width: 640, height: 360))],
            gap: 10,
            fitting: .zero
        )
        guard layout.frames.count == 2, layout.size.width > 1280, layout.size.height == 720 else {
            return fail("Layout produced unexpected size \(layout.size)")
        }

        // 4. SoundTimeline & SourceSound soft-cut crossfade check
        let samples = [Float](repeating: 0.25, count: 960 * 2)
        guard let chunk = SourceSound(interleavedStereoSamples: samples, frameCount: 960, sampleRate: 48000),
              let trimmed = chunk.fromFrame(48, crossfadingFrames: 24),
              trimmed.frameCount == 912 else {
            return fail("SourceSound crossfade failed")
        }

        // 5. MovieRecorder synthetic H.264 write & AVURLAsset readback
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("SimpleRecorderSelfTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        do {
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        } catch {
            return fail("could not create temp dir: \(error.localizedDescription)")
        }
        let movieURL = tmpDir.appendingPathComponent("selftest.mov")
        let recorder = MovieRecorder(device: device)
        guard let tex = makeTestTexture(device: device, width: 320, height: 180, r: 90, g: 180, b: 220) else {
            return fail("could not allocate texture")
        }
        let settings = MovieRecorderSettings()
        settings.codec = .H264
        settings.width = 320
        settings.height = 180
        let t0 = CACurrentMediaTime()
        do {
            try recorder.startWriting(to: movieURL, settings: settings, startTime: t0)
        } catch {
            return fail("MovieRecorder startWriting failed: \(error.localizedDescription)")
        }
        for i in 0..<6 {
            recorder.append(tex, flipped: false, atTime: t0 + 0.05 + Double(i) / 30.0)
            usleep(25_000)
        }
        var finishError: NSError?
        var finished = false
        recorder.finish(atTime: t0 + 0.30) { err in
            finishError = err as NSError?
            finished = true
        }
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        guard finished, finishError == nil, recorder.framesWritten >= 4 else {
            return fail("MovieRecorder finish failed (finished=\(finished), err=\(String(describing: finishError)), frames=\(recorder.framesWritten))")
        }
        guard FileManager.default.fileExists(atPath: movieURL.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: movieURL.path),
              (attrs[.size] as? Int ?? 0) > 512 else {
            return fail("recorded movie file missing or empty")
        }

        // 6. RecorderController OSC validation (/record NaN & /folder "" refused)
        let suite = "SimpleRecorder-selftest-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return fail("UserDefaults suite failed") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let dir = SyntheticDirectory()
        let controller = RecorderController(device: device, directory: dir, defaults: defaults)
        controller.addSource(matching: "main view - eMotion")
        let initialFolder = controller.folder
        controller.handle(OSCMessage(address: "/record", arguments: [NSNumber(value: Double.nan)]))
        guard controller.state == "idle", controller.error.contains("/record") else {
            return fail("/record NaN was not refused")
        }
        controller.handle(OSCMessage(address: "/folder", arguments: [""]))
        guard controller.folder == initialFolder, controller.error.contains("/folder") else {
            return fail("/folder \"\" was not refused")
        }

        // 7. Offscreen UI render sanity
        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let model = RecorderModel(controller: controller, defaults: defaults)
        guard let png = renderOffscreen(AnyView(ContentView(model: model)), size: NSSize(width: 1100, height: 680)),
              png.count > 4096 else {
            return fail("offscreen UI snapshot failed")
        }

        print("SELF-TEST PASSED (frames=\(recorder.framesWritten), movie=\(movieURL.lastPathComponent), uiPng=\(png.count)B)")
        return true
    }

    @MainActor
    private static func renderOffscreen(_ view: AnyView, size: NSSize) -> Data? {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }

    private static func makeTestTexture(device: MTLDevice, width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = b
            bytes[i + 1] = g
            bytes[i + 2] = r
            bytes[i + 3] = 255
        }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        return texture
    }
}

private final class SyntheticFrameSource: NSObject, FrameSource {
    let title: String
    let flipped = false
    let kind: FrameSourceKind
    var frameHandler: ((MTLTexture) -> Void)?
    var soundHandler: ((SourceSound) -> Void)?
    var isAlive: Bool { true }
    private(set) var hasSound = false

    init(title: String, kind: FrameSourceKind) {
        self.title = title
        self.kind = kind
    }

    func stop() {}

    func deliver(_ texture: MTLTexture) {
        frameHandler?(texture)
    }

    func deliverSound(_ sound: SourceSound) {
        hasSound = true
        soundHandler?(sound)
    }
}

private final class SyntheticDirectory: NSObject, SourceDirectory {
    var changeHandler: (() -> Void)?
    private var live: [String: SyntheticFrameSource] = [:]

    func availableSources() -> [SourceDescription] {
        [
            SourceDescription(title: "main view - eMotion", detail: "eMotion", kind: .syphon),
            SourceDescription(title: "STUDIO (Camera 1)", detail: "STUDIO", kind: .NDI),
            SourceDescription(title: "depthMap - eMotion", detail: "eMotion", kind: .syphon),
        ]
    }

    func connectToSource(withTitle title: String, device: MTLDevice) -> (any FrameSource)? {
        guard let desc = availableSources().first(where: { $0.title == title }) else { return nil }
        let source = SyntheticFrameSource(title: desc.title, kind: desc.kind)
        live[title] = source
        return source
    }

    func deliver(title: String, texture: MTLTexture) {
        live[title]?.deliver(texture)
    }

    func deliverSound(title: String, sound: SourceSound) {
        live[title]?.deliverSound(sound)
    }
}
