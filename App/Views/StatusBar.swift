/*
 StatusBar.swift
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

import SwiftUI

/// The state: how the recorder can be reached, and what a recording will write, and where.
struct StatusBar: View {
    @ObservedObject var model: RecorderModel

    var body: some View {
        HStack(spacing: 16) {
            if model.oscPort > 0 {
                Text("OSC :\(String(model.oscPort))")
                    .monospacedDigit()
                Text("OSCQuery :\(String(model.oscQueryPort))")
                    .monospacedDigit()
            } else {
                Text(L("OSC non disponible", "OSC is not available"))
            }
            Text(model.ndiAvailable ? L("NDI actif", "NDI on") : L("NDI inactif", "NDI off"))
                .foregroundStyle(Theme.textDim)
                .help(model.ndiAvailable ? "" : model.ndiOffReason)
            Spacer()
            if !model.failure.isEmpty {
                Text(model.failure).foregroundStyle(Theme.record).lineLimit(1)
            }
            Text(summary)
                .monospacedDigit()
                .fixedSize()
            Rectangle()
                .fill(Theme.separator)
                .frame(width: 1, height: 12)
            Button {
                HelpWindowController.shared.show(version: model.version)
            } label: {
                Text(L("? aide", "? help"))
                    .foregroundStyle(Theme.textFaint)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(L("Ouvrir le guide d’aide (\u{2318}?)", "Open Help guide (\u{2318}?)"))
            .accessibilityLabel(L("Ouvrir le guide d’aide", "Open Help guide"))
            Button {
                ShortcutsWindowController.shared.show(version: model.version)
            } label: {
                Text(L("\u{2318}/ raccourcis", "\u{2318}/ shortcuts"))
                    .foregroundStyle(Theme.textFaint)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(L("Afficher les raccourcis clavier (\u{2318}/)", "Show keyboard shortcuts (\u{2318}/)"))
            .accessibilityLabel(L("Afficher les raccourcis clavier", "Show keyboard shortcuts"))
            Button {
                AboutWindowController.shared.show(model: model) {
                    HelpWindowController.shared.show(version: model.version)
                }
            } label: {
                Text(model.version == "dev" ? "dev" : "v\(model.version)")
                    .monospacedDigit()
                    .foregroundStyle(Theme.textFaint)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(L("À propos de SimpleRecorder", "About SimpleRecorder"))
            .accessibilityLabel(L("À propos de SimpleRecorder", "About SimpleRecorder"))
            if case .updateAvailable(let rel) = model.updater.state {
                Button {
                    model.updater.isUpdateSheetPresented = true
                } label: {
                    Text(L("↑ MAJ v\(rel.version)", "↑ Update v\(rel.version)"))
                        .font(Theme.mono(10, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.background)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(L("Une mise à jour est disponible", "An update is available"))
                .accessibilityLabel(L("Mise à jour disponible v\(rel.version)", "Update available v\(rel.version)"))
            }
        }
        .font(Theme.mono(10))
        .foregroundStyle(Theme.textFaint)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(Theme.panel)
    }

    static func formatFreeSpace(_ bytes: Int64, language: AppLanguage = AppLanguage.current) -> String {
        let resolved = language.resolved
        let locale = Locale(identifier: resolved == .en ? "en_US" : "fr_FR")
        let style = ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: false, includesActualByteCount: false, locale: locale)
        let formatted = style.format(bytes)
        return resolved == .en ? "\(formatted) free" : "\(formatted) libres"
    }

    private var summary: String {
        var parts: [String] = []
        if let free = model.freeSpace {
            parts.append(Self.formatFreeSpace(free, language: model.language))
        }
        // What the next take writes, which follows the output chosen
        parts.append(model.movieCount == 1 ? L("1 film", "1 movie") : L("\(model.movieCount) films", "\(model.movieCount) movies"))
        return parts.joined(separator: " \u{00B7} ")
    }
}
