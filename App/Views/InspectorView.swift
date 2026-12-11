/*
 InspectorView.swift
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
import AppKit

/// The settings: of the movies, of the assembled picture, and of where they go.
struct InspectorView: View {
    @ObservedObject var model: RecorderModel
    private static let rates: [Double] = [0, 24, 25, 30, 50, 60, 120]
    private static let sizes: [(width: Int, height: Int)] = [(1920, 1080), (3840, 2160)]
    /// "Custom" was chosen: the fields stay even when what they hold is one of the sizes offered
    @State private var customSize = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Theme.sectionTitle(L("Préréglages", "Presets"))
            HStack(spacing: 4) {
                Picker("", selection: Binding(
                    get: { model.activePreset ?? "" },
                    set: { if !$0.isEmpty { model.applyPreset(named: $0) } }
                )) {
                    Text(model.presets.isEmpty ? L("Aucun préréglage", "No preset") : L("Personnalisé", "Custom")).tag("")
                    if !model.presets.isEmpty {
                        Divider()
                        ForEach(model.presets) { preset in
                            Text(preset.name).tag(preset.name)
                        }
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .disabled(model.isRecording || model.presets.isEmpty)
                .accessibilityLabel(L("Préréglage actif", "Active preset"))

                Button {
                    if model.isNamingPreset {
                        model.isNamingPreset = false
                    } else {
                        model.beginNamingPreset()
                    }
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 16, height: 16)
                }
                .help(L("Enregistrer les réglages actuels comme préréglage…", "Save current settings as a preset…"))
                .accessibilityLabel(L("Enregistrer un préréglage", "Save Preset"))

                if let active = model.activePreset {
                    Button {
                        model.deletePreset(named: active)
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 16, height: 16)
                    }
                    .disabled(model.isRecording)
                    .help(L("Supprimer le préréglage « \(active) »", "Delete preset “\(active)”"))
                    .accessibilityLabel(L("Supprimer le préréglage", "Delete Preset"))
                }
            }
            if model.isNamingPreset {
                HStack(spacing: 4) {
                    TextField(L("Nom du préréglage", "Preset name"), text: $model.presetNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            model.savePreset(named: model.presetNameDraft)
                        }
                        .onExitCommand {
                            model.isNamingPreset = false
                        }
                        .accessibilityLabel(L("Nom du préréglage", "Preset name"))
                    Button(L("Enregistrer", "Save")) {
                        model.savePreset(named: model.presetNameDraft)
                    }
                    .disabled(model.presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button {
                        model.isNamingPreset = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textDim)
                    .help(L("Annuler", "Cancel"))
                    .accessibilityLabel(L("Annuler", "Cancel"))
                }
            }

            Theme.sectionTitle(L("Film", "Movie")).padding(.top, 10)
            row(L("Codec", "Codec")) {
                Picker("", selection: Binding(get: { model.codec }, set: { model.setCodec($0) })) {
                    ForEach(RecorderModel.codecs, id: \.name) { Text($0.title).tag($0.name) }
                }
                .labelsHidden()
                .accessibilityLabel(L("Codec vidéo", "Video codec"))
            }
            row(L("Cadence", "Frame rate")) {
                Picker("", selection: Binding(get: { model.fps }, set: { model.setFPS($0) })) {
                    ForEach(rates, id: \.self) { rate in
                        Text(rate == 0 ? L("Identique à la source", "Same as source") : String(format: "%g", rate)).tag(rate)
                    }
                }
                .labelsHidden()
                .monospacedDigit()
                .accessibilityLabel(L("Cadence maximale", "Maximum frame rate"))
            }
            row(L("Débit", "Bitrate")) {
                HStack(spacing: 6) {
                    TextField(L("Automatique", "Automatic"), value: Binding(get: { model.bitrate == 0 ? nil : model.bitrate }, set: { model.setBitrate($0 ?? 0) }),
                              format: .number)
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                        .disabled(!model.codecHasBitrate)
                        .accessibilityLabel(L("Débit en mégabits par seconde", "Bitrate in megabits per second"))
                    Text("Mbit/s").font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                }
            }
            row(L("Son", "Sound")) {
                Picker("", selection: Binding(get: { model.sound }, set: { model.setSound($0) })) {
                    Text(L("Aucun", "None")).tag("")
                    Text(L("Ordinateur", "Computer")).tag(RecorderModel.computerSound)
                    ForEach(model.soundChoices, id: \.self) { Text($0).tag($0) }
                    if model.soundIsMissing {
                        Text("\(model.sound) (\(L("non sélectionnée", "not selected")))").tag(model.sound)
                    }
                }
                .labelsHidden()
                .disabled(model.isRecording)
                .help(L("Le son enregistré : celui du Mac, ou celui de l’une des sources pour le film assemblé", "The sound recorded: the Mac’s, or one of the sources’ for the assembled movie"))
                .accessibilityLabel(L("Source sonore", "Sound source"))
            }
            if model.soundIsMissing {
                // The picker's text is cut at this width: the hint says what its entry says
                Text(L("\(model.sound) n’est pas sélectionnée : le film assemblé n’a pas de son.", "\(model.sound) is not selected: the assembled movie has no sound."))
                    .font(.system(size: 10)).foregroundStyle(Theme.textFaint)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(model.output == "separate" ? 0.5 : 1)
            }

            Theme.sectionTitle(L("Image assemblée", "Assembled")).padding(.top, 10)
            // The picture of a take does not change: these are for the next one
            Group {
                row(L("Taille", "Size")) {
                    Picker("", selection: Binding(get: { sizeChoice }, set: { chooseSize($0) })) {
                        Text(L("Automatique", "Automatic")).tag("auto")
                        ForEach(Self.sizes, id: \.width) { Text(verbatim: "\($0.width) \u{00D7} \($0.height)").tag("\($0.width)x\($0.height)") }
                        Text(L("Personnalisée", "Custom")).tag("custom")
                    }
                    .labelsHidden()
                    .monospacedDigit()
                    .accessibilityLabel(L("Taille de l’image assemblée", "Assembled picture size"))
                }
                if sizeChoice == "custom" {
                    row("") {
                        HStack(spacing: 4) {
                            TextField(L("Largeur", "Width"), value: Binding(get: { model.width }, set: { model.setSize(width: $0, height: model.height) }), format: .number.grouping(.never))
                                .textFieldStyle(.roundedBorder)
                                .monospacedDigit()
                                .accessibilityLabel(L("Largeur en pixels", "Width in pixels"))
                            Text("\u{00D7}").font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                            TextField(L("Hauteur", "Height"), value: Binding(get: { model.height }, set: { model.setSize(width: model.width, height: $0) }), format: .number.grouping(.never))
                                .textFieldStyle(.roundedBorder)
                                .monospacedDigit()
                                .accessibilityLabel(L("Hauteur en pixels", "Height in pixels"))
                        }
                    }
                }
                row(L("Écart", "Gap")) {
                    HStack(spacing: 6) {
                        TextField("0", value: Binding(get: { model.gap }, set: { model.setGap($0) }), format: .number.grouping(.never))
                            .textFieldStyle(.roundedBorder)
                            .monospacedDigit()
                            .accessibilityLabel(L("Écart en pixels entre les sources", "Gap in pixels between sources"))
                        Text("pixels").font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                    }
                }
            }
            .disabled(model.isRecording)

            Theme.sectionTitle(L("Fichiers", "Files")).padding(.top, 10)
            row(L("Dossier", "Folder")) {
                Button(action: chooseFolder) {
                    Label(URL(fileURLWithPath: model.folder).lastPathComponent, systemImage: "folder")
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                .help(model.folder)
                .accessibilityLabel(L("Choisir le dossier de destination", "Choose destination folder"))
            }
            row(L("Nom", "Name")) {
                TextField(L("Date et heure", "Date and time"), text: Binding(get: { model.name }, set: { model.setName($0) }))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(L("Nom de base des films", "Base name for movies"))
            }
            Text(namingHint)
                .font(.system(size: 10)).foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .controlSize(.small)
        .padding(14)
        .background(Theme.panel)
    }

    private var namingHint: String {
        switch model.output {
        case "both": return L("Le film assemblé porte ce nom ; chaque source y ajoute son titre.", "The assembled movie has the name; each source\u{2019}s adds its title.")
        case "assembled": return L("Un film n’est jamais écrasé : un numéro est ajouté.", "A movie is never overwritten: a number is added.")
        default: return model.movieCount > 1 ? L("Chaque film ajoute le titre de sa source au nom.", "Each movie adds its source\u{2019}s title to the name.") : L("Un film n’est jamais écrasé : un numéro est ajouté.", "A movie is never overwritten: a number is added.")
        }
    }

    /// "auto", one of the sizes offered as "1920x1080", or "custom"
    private var sizeChoice: String {
        if customSize { return "custom" }
        if model.width == 0 || model.height == 0 { return "auto" }
        return Self.sizes.contains { $0.width == model.width && $0.height == model.height } ? "\(model.width)x\(model.height)" : "custom"
    }

    private func chooseSize(_ choice: String) {
        customSize = choice == "custom"
        if choice == "auto" {
            model.setSize(width: 0, height: 0)
        } else if let size = Self.sizes.first(where: { "\($0.width)x\($0.height)" == choice }) {
            model.setSize(width: size.width, height: size.height)
        } else if model.width == 0 || model.height == 0 {
            // The fields start from the picture as it is
            let picture = model.pictureSize
            model.setSize(width: picture.width > 0 ? min(Int(picture.width), Int(RecorderModel.largestSide)) : 1920,
                          height: picture.height > 0 ? min(Int(picture.height), Int(RecorderModel.largestSide)) : 1080)
        }
    }

    /// The rates offered, with the one in use if it is another
    private var rates: [Double] {
        Self.rates.contains(model.fps) ? Self.rates : Self.rates + [model.fps]
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.textDim).frame(width: 64, alignment: .leading)
            content()
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L("Choisir", "Choose")
        panel.directoryURL = URL(fileURLWithPath: model.folder)
        if panel.runModal() == .OK, let url = panel.url {
            model.setFolder(url.path)
        }
    }
}
