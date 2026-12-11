/*
 PreferencesView.swift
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

/// SimpleRecorder ▸ Settings… (⌘,): language, performance mode, right sidebar visibility, and automatic updates.
@MainActor
final class PreferencesWindowController {
    static let shared = PreferencesWindowController()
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
        L("Réglages de \(SimpleRecorderApp.name)", "\(SimpleRecorderApp.name) Settings")
    }

    func show(model: RecorderModel) {
        if let window {
            window.title = Self.windowTitle
            window.contentView = NSHostingView(rootView: PreferencesView(model: model))
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let host = NSHostingView(rootView: PreferencesView(model: model))
        let size = NSSize(width: 480, height: 390)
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

struct PreferencesView: View {
    @ObservedObject var model: RecorderModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // MARK: Language
            Theme.sectionTitle(L("Langue", "Language"))
            HStack(spacing: 10) {
                Text(L("Langue de l’interface", "Interface language"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textDim)
                Spacer()
                Picker("", selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.label).tag(lang)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 220)
                .accessibilityLabel(L("Langue de l’interface", "Interface language"))
            }

            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)

            // MARK: Updates
            Theme.sectionTitle(L("Mises à jour", "Updates"))
            HStack(spacing: 12) {
                Toggle(
                    L("Vérifier les mises à jour au lancement", "Check for updates on launch"),
                    isOn: Binding(
                        get: { model.updater.autoCheckOnLaunch },
                        set: { model.updater.autoCheckOnLaunch = $0 }
                    )
                )
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.text)

                Spacer()

                Button {
                    model.updater.presentUpdateSheetAndCheck()
                } label: {
                    Label(L("Vérifier maintenant…", "Check Now…"), systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.small)
            }

            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)

            // MARK: Display & Performance
            Theme.sectionTitle(L("Affichage & Performance", "Display & Performance"))
            VStack(alignment: .leading, spacing: 6) {
                Toggle(
                    L("Mode performance", "Performance mode"),
                    isOn: Binding(get: { model.performance }, set: { model.setPerformance($0) })
                )
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.text)

                Text(L(
                    "Pendant l’enregistrement, l’image est affichée dix fois par seconde pour laisser le GPU aux films.",
                    "While recording, the picture is shown ten times a second, to leave the GPU to the movies."
                ))
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)

                Toggle(
                    L("Afficher la barre des sources (\u{2325}\u{2318}S)", "Show sources sidebar (\u{2325}\u{2318}S)"),
                    isOn: Binding(get: { model.showSources }, set: { model.setShowSources($0) })
                )
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.text)
                .padding(.top, 2)

                Toggle(
                    L("Afficher la barre de réglages (\u{2325}\u{2318}I)", "Show settings sidebar (\u{2325}\u{2318}I)"),
                    isOn: Binding(get: { model.showInspector }, set: { model.setShowInspector($0) })
                )
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.text)
            }

            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)

            // MARK: Privacy
            Text(L(
                "SimpleRecorder communique uniquement en local avec les sources Syphon et NDI, les logiciels de régie (OSC et OSCQuery) et le serveur MCP local. Aucune télémétrie.",
                "SimpleRecorder communicates strictly locally with Syphon and NDI sources, show-control software (OSC and OSCQuery), and the local MCP server. Zero telemetry."
            ))
            .font(.system(size: 10))
            .foregroundStyle(Theme.textFaint)
            .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.checkbox)
        .padding(20)
        .frame(width: 480)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
    }
}
