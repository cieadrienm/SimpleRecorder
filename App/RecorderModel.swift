/*
 RecorderModel.swift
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
import AppKit
import Combine
import RecorderKit

/// What the window shows of the recorder, and what it can ask of it.
///
/// The recorder itself is `RecorderController`: this follows it (it says when something changed), so that
/// whatever changes the recorder — the window, an OSC message, the MCP tool — the window shows it.
@MainActor
final class RecorderModel: ObservableObject {
    /// One of the sources chosen for recording
    struct Place: Identifiable, Equatable {
        var id: String { title }
        var title: String
        var isOnline: Bool
        var width: Int
        var height: Int
        var fps: Double
        var file: String
        var frames: Int
        var dropped: Int
        /// "syphon" or "ndi"; empty while the place has never been connected
        var kind: String
        /// Whether its source is delivering sound now
        var hasSound = false
    }

    /// A source which can be chosen
    struct Source: Identifiable, Equatable {
        var id: String { title }
        var title: String
        var detail: String
        /// "syphon" or "ndi"
        var kind: String
    }

    /// A named snapshot of the recorder's sources, movie settings, assembled layout, and destination
    struct Preset: Codable, Equatable, Identifiable {
        var id: String { name }
        var name: String
        var sources: [String]
        var output: String
        var codec: String
        var fps: Double
        var bitrate: Double
        var sound: String
        var layout: String
        var width: Int
        var height: Int
        var gap: Int
        var folder: String
        var fileName: String
    }

    let controller: RecorderController
    /// Why NDI is off, for the status bar's tool tip (the library knows; the views do not touch it)
    let ndiOffReason: String
    /// Lightweight updater checking custom manifests or GitHub Releases
    let updater: SimpleUpdater

    @Published private(set) var state = "idle"
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var frames = 0
    @Published private(set) var dropped = 0
    @Published private(set) var places: [Place] = []
    /// The sources which are not chosen
    @Published private(set) var available: [Source] = []
    /// The recorder's last error, for a few seconds after it happened
    @Published private(set) var notice = ""
    /// Why the last recording ended, if it was not as asked: stays until the next one
    @Published private(set) var failure = ""
    @Published private(set) var codec = ""
    @Published private(set) var fps: Double = 0
    @Published private(set) var bitrate: Double = 0
    @Published private(set) var folder = ""
    @Published private(set) var name = ""
    /// What a recording writes: "separate", "assembled" or "both"
    @Published private(set) var output = "separate"
    /// How the sources are assembled: "row", "column", "grid" or "focus"
    @Published private(set) var layout = "row"
    @Published private(set) var gap = 0
    /// The size the assembled picture is fitted into, 0 for the size the sources need
    @Published private(set) var width = 0
    @Published private(set) var height = 0
    /// The size of the assembled picture, zero if there is no source
    @Published private(set) var pictureSize = CGSize.zero
    /// Where each source is in the assembled picture: from 0 to 1, from its top left
    @Published private(set) var titleRects: [CGRect] = []
    @Published private(set) var assembledFrames = 0
    @Published private(set) var assembledDropped = 0
    /// The title of the source whose sound the assembled movie takes, "computer" for the Mac's sound, empty for none
    @Published private(set) var sound = ""
    static let computerSound = RecorderComputerSound
    /// Seconds of sound left out of the take's movies, to the tenth
    @Published private(set) var soundLeftOut: Double = 0
    /// Whether NDI's library is loaded: without it NDI sources are not listed
    @Published private(set) var ndiAvailable = false
    @Published private(set) var oscPort = 0
    @Published private(set) var oscQueryPort = 0
    /// Whether the display is held back while recording, to leave the GPU to the movies
    @Published private(set) var performance = false
    /// Whether it is held back now: performance is on and a take is in progress
    @Published private(set) var displayIsLimited = false
    /// The app's version, as 0.9, or "dev" outside its bundle
    @Published private(set) var version = ""
    /// Bytes free on the disk of the folder, nil if it cannot be told
    @Published private(set) var freeSpace: Int64?
    /// The active interface language choice (`.system`, `.fr`, or `.en`)
    @Published private(set) var language: AppLanguage = AppLanguage.current
    /// The path of the last finished movie (the assembled movie if the take had one, otherwise the first source's movie)
    @Published private(set) var lastFile = ""
    /// Whether the left-hand sources sidebar (`SourcesSidebar`) is visible
    @Published private(set) var showSources = true
    /// Whether the right-hand settings sidebar (`InspectorView`) is visible
    @Published private(set) var showInspector = true
    /// Saved presets, persisted in UserDefaults
    @Published private(set) var presets: [Preset] = []
    /// Whether the inline preset naming field is open in the inspector
    @Published var isNamingPreset = false
    /// The name being typed for a new or updated preset
    @Published var presetNameDraft = ""
    /// The name of the last preset saved or applied, preferred when several presets match the current state
    private var lastSelectedPreset: String?

    static let showSourcesDefaultsKey = "RecorderShowSources"
    static let showInspectorDefaultsKey = "RecorderShowInspector"
    static let presetsDefaultsKey = "RecorderPresets"

    var isRecording: Bool { state != "idle" }
    /// Whether the last recorded movie can be opened now
    var canOpenLastFile: Bool { !isRecording && !lastFile.isEmpty }
    /// The movies a recording writes: one for each source, one for them all, or both
    var movieCount: Int {
        guard !places.isEmpty else { return 0 }
        switch output {
        case "assembled": return 1
        case "both": return places.count + 1
        default: return places.count
        }
    }
    /// Whether the title chosen for the assembled movie's sound is no place at all (its source was unticked).
    /// A place which has not connected yet, or a Syphon one, is a place; Computer is not a place.
    var soundIsMissing: Bool {
        !sound.isEmpty && sound != Self.computerSound && !places.contains { $0.title == sound }
    }
    /// The source titles the *Sound* picker offers after "None" and "Computer": the NDI places, those not heard from
    /// yet (sound may come), and the one chosen if it is a place of another kind. Not the missing one: the view adds
    /// that, dimmed.
    var soundChoices: [String] {
        places.filter { $0.kind == "ndi" || $0.kind.isEmpty || $0.title == sound }.map(\.title)
    }
    static var outputs: [(name: String, title: String)] {
        [
            ("separate", L("Séparés", "Separate")),
            ("assembled", L("Assemblé", "Assembled")),
            ("both", L("Les deux", "Both"))
        ]
    }
    static var layouts: [(name: String, title: String, symbol: String)] {
        [
            ("row", L("Côte à côte", "Side by side"), "rectangle.split.3x1"),
            ("column", L("Empilées", "Stacked"), "rectangle.split.1x2"),
            ("grid", L("Mosaïque", "Mosaic"), "rectangle.split.2x2"),
            ("focus", L("Une grande", "One large"), "rectangle.trailingthird.inset.filled")
        ]
    }
    /// The largest picture which can be composed and written, on a side
    static let largestSide: CGFloat = 16384
    /// Whether a recording would be refused for the size of its assembled picture. Separate movies do not care.
    var pictureIsTooLarge: Bool {
        output != "separate" && (pictureSize.width > Self.largestSide || pictureSize.height > Self.largestSide)
    }
    static let codecs: [(name: String, title: String)] = [("h264", "H.264"), ("hevc", "HEVC"), ("prores422", "ProRes 422"), ("prores4444", "ProRes 4444")]
    /// Whether the codec has a bitrate to choose
    var codecHasBitrate: Bool { codec == "h264" || codec == "hevc" }

    private let errorDisplayTime: TimeInterval
    private let defaults: UserDefaults?
    private let openFileHandler: (URL) -> Bool
    private var lastErrorCount: UInt = 0
    private var observer: NSObjectProtocol?
    private var languageObserver: NSObjectProtocol?
    private var updaterCancellable: AnyCancellable?
    private var lastSpaceCheck = Date.distantPast
    private var isCheckingSpace = false

    init(
        controller: RecorderController,
        errorDisplayTime: TimeInterval = 6,
        ndiOffReason: String = "",
        updater: SimpleUpdater? = nil,
        defaults: UserDefaults? = nil,
        openFile: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }
    ) {
        self.controller = controller
        self.ndiOffReason = ndiOffReason
        self.errorDisplayTime = errorDisplayTime
        self.updater = updater ?? SimpleUpdater(currentVersion: controller.version)
        self.defaults = defaults
        self.openFileHandler = openFile
        self.language = AppLanguage.current
        if let defaults, defaults.object(forKey: Self.showSourcesDefaultsKey) != nil {
            self.showSources = defaults.bool(forKey: Self.showSourcesDefaultsKey)
        } else {
            self.showSources = true
        }
        if let defaults, defaults.object(forKey: Self.showInspectorDefaultsKey) != nil {
            self.showInspector = defaults.bool(forKey: Self.showInspectorDefaultsKey)
        } else {
            self.showInspector = true
        }
        if let data = defaults?.data(forKey: Self.presetsDefaultsKey),
           let decoded = try? JSONDecoder().decode([Preset].self, from: data) {
            self.presets = decoded
        }
        lastErrorCount = controller.errorCount
        updaterCancellable = self.updater.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        observer = NotificationCenter.default.addObserver(forName: .RecorderControllerDidChange, object: controller, queue: nil) { [weak self] _ in
            // The controller is used on the main thread, and says so there
            MainActor.assumeIsolated { self?.sync() }
        }
        languageObserver = NotificationCenter.default.addObserver(forName: .AppLanguageDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.language = AppLanguage.current
                self.objectWillChange.send()
            }
        }
        sync()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
    }

    /// Published values are only set when they change: the controller speaks four times a second.
    private func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<RecorderModel, Value>, _ value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    private func sync() {
        set(\.state, controller.state)
        // To the tenth of a second: finer would redraw the window for nothing
        set(\.elapsed, (controller.elapsed * 10).rounded(.down) / 10)
        set(\.frames, Int(controller.frames))
        set(\.dropped, Int(controller.dropped))
        set(\.codec, controller.codec)
        set(\.fps, controller.fps)
        set(\.bitrate, controller.bitrate)
        set(\.folder, controller.folder)
        set(\.name, controller.name)
        set(\.output, controller.output)
        set(\.layout, controller.layout)
        set(\.gap, controller.gap)
        set(\.width, controller.width)
        set(\.height, controller.height)
        set(\.assembledFrames, Int(controller.assembledFrames))
        set(\.assembledDropped, Int(controller.assembledDropped))
        set(\.ndiAvailable, controller.ndiAvailable)
        set(\.oscPort, controller.oscPort)
        set(\.oscQueryPort, controller.oscQueryPort)
        set(\.failure, controller.recordingError)
        set(\.sound, controller.sound)
        set(\.soundLeftOut, (controller.soundLeftOut * 10).rounded() / 10)
        set(\.version, controller.version)
        set(\.performance, controller.performance)
        set(\.displayIsLimited, controller.displayIsLimited)

        let chosen = controller.places.map {
            Place(title: $0.title, isOnline: $0.isOnline, width: $0.width, height: $0.height, fps: ($0.fps * 10).rounded() / 10,
                  file: $0.file, frames: Int($0.frames), dropped: Int($0.dropped), kind: $0.kindName, hasSound: $0.hasSound)
        }
        set(\.places, chosen)
        if controller.state == "idle" {
            let candidate = !controller.file.isEmpty ? controller.file : (chosen.first(where: { !$0.file.isEmpty })?.file ?? "")
            if !candidate.isEmpty {
                set(\.lastFile, candidate)
            }
        }
        let picture = controller.assembledLayout
        let size = chosen.isEmpty ? CGSize.zero : picture.size
        set(\.pictureSize, size)
        set(\.titleRects, chosen.isEmpty ? [] : picture.frames.map {
            let rect = $0.rectValue
            return CGRect(x: rect.minX / size.width, y: rect.minY / size.height, width: rect.width / size.width, height: rect.height / size.height)
        })
        let titles = Set(chosen.map(\.title))
        set(\.available, controller.availableSources.filter { !titles.contains($0.title) }.map { Source(title: $0.title, detail: $0.detail, kind: Self.kindName($0.kind)) })

        showError(controller.error)
        checkSpace()
    }

    private static func kindName(_ kind: FrameSourceKind) -> String {
        kind == .NDI ? "ndi" : "syphon"
    }

    /// A new error is shown for a while; why a recording ended is `failure`, which stays.
    private func showError(_ error: String) {
        let count = controller.errorCount
        if error.isEmpty {
            // A recording has started: what was wrong before no longer is
            if !notice.isEmpty { notice = "" }
            return
        }
        guard count != lastErrorCount else { return }
        lastErrorCount = count
        notice = error
        DispatchQueue.main.asyncAfter(deadline: .now() + errorDisplayTime) { [weak self] in
            // Unless another error has taken its place
            guard let self, self.lastErrorCount == count else { return }
            self.notice = ""
        }
    }

    private func checkSpace() {
        guard !isCheckingSpace, Date().timeIntervalSince(lastSpaceCheck) > 2 else { return }
        lastSpaceCheck = Date()
        let path = folder
        guard !path.isEmpty else { return }
        isCheckingSpace = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            let capacity = values?.volumeAvailableCapacityForImportantUsage
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCheckingSpace = false
                if self.folder == path {
                    self.set(\.freeSpace, capacity)
                }
            }
        }
    }

    // MARK: What the window asks

    func toggleRecording() { controller.toggle() }

    func tick(_ title: String) { controller.addSource(matching: title) }

    /// place: from 1
    func untick(place: Int) { controller.removeSource(atPlace: UInt(place)) }

    func move(from: Int, to: Int) { controller.moveSource(fromPlace: UInt(from), toPlace: UInt(to)) }

    func setCodec(_ codec: String) { controller.codec = codec }
    func setFPS(_ fps: Double) { controller.fps = fps }
    func setBitrate(_ bitrate: Double) { controller.bitrate = bitrate }
    func setFolder(_ folder: String) { controller.folder = folder }
    func setName(_ name: String) { controller.name = name }
    func setOutput(_ output: String) { controller.output = output }
    func setLayout(_ layout: String) { controller.layout = layout }
    func setGap(_ gap: Int) { controller.gap = gap }
    /// The title of the source whose sound the assembled movie takes, empty for none
    func setSound(_ title: String) { controller.sound = title }
    /// Applies at once, during a take too
    func setPerformance(_ on: Bool) { controller.performance = on }
    /// 0 and 0 for the size the sources need
    func setSize(width: Int, height: Int) {
        controller.width = width
        controller.height = height
    }
    /// Sets the interface language and refreshes the window
    func setLanguage(_ language: AppLanguage) {
        AppLanguage.current = language
        if self.language != language {
            self.language = language
        }
        objectWillChange.send()
    }

    /// Opens the last recorded movie with Finder's default application
    @discardableResult
    func openLastFile() -> Bool {
        guard canOpenLastFile else { return false }
        let url = URL(fileURLWithPath: lastFile)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        return openFileHandler(url)
    }

    /// Shows or hides the left-hand sources sidebar (`SourcesSidebar`)
    func setShowSources(_ show: Bool) {
        if showSources != show {
            showSources = show
        }
        defaults?.set(show, forKey: Self.showSourcesDefaultsKey)
    }

    func toggleSources() {
        setShowSources(!showSources)
    }

    /// Shows or hides the right-hand settings sidebar (`InspectorView`)
    func setShowInspector(_ show: Bool) {
        if showInspector != show {
            showInspector = show
        }
        defaults?.set(show, forKey: Self.showInspectorDefaultsKey)
    }

    func toggleInspector() {
        setShowInspector(!showInspector)
    }

    // MARK: Presets

    /// Snapshot of the current settings under `name`
    func currentPreset(named name: String) -> Preset {
        Preset(
            name: name,
            sources: places.map(\.title),
            output: output,
            codec: codec,
            fps: fps,
            bitrate: bitrate,
            sound: sound,
            layout: layout,
            width: width,
            height: height,
            gap: gap,
            folder: folder,
            fileName: self.name
        )
    }

    /// Whether `preset` has the exact settings currently in use
    func matchesCurrentSettings(_ preset: Preset) -> Bool {
        let current = currentPreset(named: preset.name)
        return current == preset
    }

    /// The name of the preset whose settings match what is currently in use, or nil if modified
    var activePreset: String? {
        if let last = lastSelectedPreset,
           let preset = presets.first(where: { $0.name == last }),
           matchesCurrentSettings(preset) {
            return preset.name
        }
        return presets.first(where: { matchesCurrentSettings($0) })?.name
    }

    /// Opens the inline field to name and save a preset, showing the inspector if it was hidden
    func beginNamingPreset() {
        if !showInspector {
            setShowInspector(true)
        }
        presetNameDraft = activePreset ?? lastSelectedPreset ?? ""
        isNamingPreset = true
    }

    /// Saves the current settings under `rawName` (updating an existing preset of that name, or appending a new one)
    @discardableResult
    func savePreset(named rawName: String) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let preset = currentPreset(named: trimmed)
        if let index = presets.firstIndex(where: { $0.name == trimmed }) {
            presets[index] = preset
        } else {
            presets.append(preset)
        }
        persistPresets()
        lastSelectedPreset = trimmed
        isNamingPreset = false
        presetNameDraft = ""
        return true
    }

    /// Applies the saved preset with `name`. Does nothing while recording.
    @discardableResult
    func applyPreset(named name: String) -> Bool {
        guard !isRecording, let preset = presets.first(where: { $0.name == name }) else { return false }
        controller.setSourceTitles(preset.sources)
        controller.output = preset.output
        controller.codec = preset.codec
        controller.fps = preset.fps
        controller.bitrate = preset.bitrate
        controller.restoreSound(preset.sound)
        controller.layout = preset.layout
        controller.width = preset.width
        controller.height = preset.height
        controller.gap = preset.gap
        controller.folder = preset.folder
        controller.name = preset.fileName
        lastSelectedPreset = preset.name
        isNamingPreset = false
        sync()
        return true
    }

    /// Deletes the preset with `name`
    @discardableResult
    func deletePreset(named name: String) -> Bool {
        guard let index = presets.firstIndex(where: { $0.name == name }) else { return false }
        presets.remove(at: index)
        if lastSelectedPreset == name {
            lastSelectedPreset = nil
        }
        persistPresets()
        return true
    }

    private func persistPresets() {
        guard let defaults, let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: Self.presetsDefaultsKey)
    }
}
