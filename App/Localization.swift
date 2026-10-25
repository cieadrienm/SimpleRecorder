/*
 Localization.swift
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

extension Notification.Name {
    static let AppLanguageDidChange = Notification.Name("SimpleRecorderLanguageDidChange")
}

/// The language of the interface: the system's (French or English), French, or English.
enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case fr
    case en

    static let defaultsKey = "net.cieadrienm.simplerecorder.language"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return L("Système", "System")
        case .fr: return "Français"
        case .en: return "English"
        }
    }

    /// Either `.fr` or `.en`, resolving `.system` against `Locale.preferredLanguages`.
    var resolved: AppLanguage {
        resolve(preferredLanguages: Locale.preferredLanguages)
    }

    func resolve(preferredLanguages: [String]) -> AppLanguage {
        switch self {
        case .fr, .en:
            return self
        case .system:
            for code in preferredLanguages {
                let lower = code.lowercased()
                if lower.hasPrefix("fr") { return .fr }
                if lower.hasPrefix("en") { return .en }
            }
            return .fr
        }
    }

    static func parse(_ value: String?) -> AppLanguage? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else { return nil }
        if trimmed == "system" || trimmed == "auto" { return .system }
        if trimmed == "fr" || trimmed.hasPrefix("fr-") || trimmed.hasPrefix("fr_") || trimmed == "french" || trimmed == "francais" || trimmed == "français" {
            return .fr
        }
        if trimmed == "en" || trimmed.hasPrefix("en-") || trimmed.hasPrefix("en_") || trimmed == "english" {
            return .en
        }
        return nil
    }

    /// Detects the initial language from `--lang`, `SIMPLE_LANG`, or `UserDefaults`.
    static func detect(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> AppLanguage {
        for (index, arg) in arguments.enumerated() {
            if arg == "--lang" || arg == "-AppleLanguage", index + 1 < arguments.count,
               let parsed = parse(arguments[index + 1]) {
                return parsed
            }
            if arg.hasPrefix("--lang="),
               let parsed = parse(String(arg.dropFirst("--lang=".count))) {
                return parsed
            }
        }
        if let env = environment["SIMPLE_LANG"], let parsed = parse(env) {
            return parsed
        }
        if let stored = defaults.string(forKey: defaultsKey), let parsed = parse(stored) {
            return parsed
        }
        return .system
    }

    private static let lock = NSLock()
    private static var cached: AppLanguage = {
        let initial = detect()
        applyAppleLanguages(initial, to: .standard)
        return initial
    }()

    static var current: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return cached
        }
        set {
            set(newValue, defaults: .standard)
        }
    }

    static func set(_ newValue: AppLanguage, defaults: UserDefaults = .standard, persist: Bool = true) {
        lock.lock()
        let changed = cached != newValue
        cached = newValue
        lock.unlock()

        if persist {
            defaults.set(newValue.rawValue, forKey: defaultsKey)
            applyAppleLanguages(newValue, to: defaults)
        }
        if changed {
            if Thread.isMainThread {
                NotificationCenter.default.post(name: .AppLanguageDidChange, object: newValue)
            } else {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .AppLanguageDidChange, object: newValue)
                }
            }
        }
    }

    private static func applyAppleLanguages(_ language: AppLanguage, to defaults: UserDefaults) {
        switch language {
        case .fr:
            defaults.set(["fr", "en"], forKey: "AppleLanguages")
        case .en:
            defaults.set(["en", "fr"], forKey: "AppleLanguages")
        case .system:
            defaults.removeObject(forKey: "AppleLanguages")
        }
    }
}

/// Returns `en` when the active language is English, `fr` otherwise.
func L(_ fr: String, _ en: String) -> String {
    AppLanguage.current.resolved == .en ? en : fr
}
