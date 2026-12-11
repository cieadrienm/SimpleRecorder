/*
 ShortcutsView.swift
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
import SwiftUI

/// Help ▸ Keyboard Shortcuts (⌘/): a two-column reference in the dark palette of the Simple family.
@MainActor
final class ShortcutsWindowController {
    static let shared = ShortcutsWindowController()
    private var window: NSWindow?
    private var languageObserver: NSObjectProtocol?

    private init() {
        languageObserver = NotificationCenter.default.addObserver(forName: .AppLanguageDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.window?.title = Self.windowTitle
            }
        }
    }

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
    }

    private static var windowTitle: String {
        L("Raccourcis clavier", "Keyboard Shortcuts")
    }

    func show(version: String) {
        if let window {
            window.title = Self.windowTitle
            window.contentView = NSHostingView(rootView: ShortcutsView(version: version) { [weak window] in
                window?.close()
            })
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let host = NSHostingView(rootView: ShortcutsView(version: version) { [weak self] in
            self?.window?.close()
        })
        let size = NSSize(width: 720, height: 330)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = Self.windowTitle
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0x16 / 255.0, green: 0x19 / 255.0, blue: 0x1E / 255.0, alpha: 1)
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }
}

struct ShortcutsView: View {
    let version: String
    var close: (() -> Void)? = nil

    private struct ShortcutItem: Identifiable {
        let id = UUID()
        let keys: String
        let action: String
    }

    private var recordingItems: [ShortcutItem] {
        [
            ShortcutItem(keys: "\u{2318}R", action: L("Démarrer ou arrêter l’enregistrement", "Start or stop recording")),
            ShortcutItem(keys: "\u{21E7}\u{2318}O", action: L("Ouvrir le dernier film enregistré", "Open last recorded movie")),
            ShortcutItem(keys: "\u{21E7}\u{2318}S", action: L("Enregistrer le préréglage…", "Save preset…")),
            ShortcutItem(keys: "\u{2318}W", action: L("Fermer la fenêtre (termine la prise en cours)", "Close window (finishes active take)")),
            ShortcutItem(keys: "\u{2318}Q", action: L("Quitter (termine la prise en cours)", "Quit (finishes active take)")),
        ]
    }

    private var interfaceItems: [ShortcutItem] {
        [
            ShortcutItem(keys: "\u{2325}\u{2318}S", action: L("Afficher / masquer la barre des sources", "Show / hide sources sidebar")),
            ShortcutItem(keys: "\u{2325}\u{2318}I", action: L("Afficher / masquer la barre de réglages", "Show / hide settings sidebar")),
            ShortcutItem(keys: "\u{2318},", action: L("Réglages (langue, performance, mises à jour)", "Settings (language, performance, updates)")),
            ShortcutItem(keys: "\u{2318}?", action: L("Guide d’aide complet (OSC, NDI, son)", "Complete Help guide (OSC, NDI, sound)")),
            ShortcutItem(keys: "\u{2318}/", action: L("Afficher cette liste de raccourcis", "Show this shortcuts reference")),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Raccourcis clavier", "Keyboard Shortcuts"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text(version == "dev" || version.isEmpty ? "dev" : "v\(version)")
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.textFaint)
            }

            HStack(alignment: .top, spacing: 28) {
                column(title: L("Enregistrement & préréglages", "Recording & Presets"), items: recordingItems)
                column(title: L("Interface & aide", "Interface & Help"), items: interfaceItems)
            }

            Spacer(minLength: 4)

            HStack {
                Text(L(
                    "Pilotage à distance : OSC (UDP :9230), OSCQuery (HTTP :9231) et simple-recorder-mcp.",
                    "Remote control: OSC (UDP :9230), OSCQuery (HTTP :9231), and simple-recorder-mcp."
                ))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Theme.textFaint)
                Spacer()
                if let close {
                    Button("OK", action: close)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityLabel(L("Fermer les raccourcis clavier", "Close keyboard shortcuts"))
                }
            }
        }
        .padding(22)
        .frame(width: 720, height: 330)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
    }

    private func column(title: String, items: [ShortcutItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Theme.sectionTitle(title)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(item.keys)
                            .font(Theme.mono(11.5, .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 58, alignment: .leading)
                        Text(item.action)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
