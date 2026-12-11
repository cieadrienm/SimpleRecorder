/*
 TakeBar.swift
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

/// The take: the record button, the time recorded, what is being written.
struct TakeBar: View {
    @ObservedObject var model: RecorderModel

    var body: some View {
        HStack(spacing: 14) {
            RecordButton(isRecording: model.isRecording) { model.toggleRecording() }
                .help(model.isRecording ? L("Arrêter l’enregistrement et finaliser les films (\u{2318}R)", "Stop recording and finish the movies (\u{2318}R)") : L("Enregistrer les sources choisies (\u{2318}R)", "Record the sources chosen (\u{2318}R)"))
            Text(TimeFormat.clock(model.elapsed))
                .font(Theme.mono(26, .medium))
                .monospacedDigit()
                .foregroundStyle(model.isRecording ? Theme.text : Theme.textDim)
                .fixedSize()
                .accessibilityLabel(L("Durée enregistrée : \(TimeFormat.clock(model.elapsed))", "Recorded duration: \(TimeFormat.clock(model.elapsed))"))
            caption
            Spacer(minLength: 4)
            Button {
                model.openLastFile()
            } label: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 11))
                        Text(L("Ouvrir le dernier film", "Open last movie"))
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .fixedSize()
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 12))
                }
                .foregroundStyle(model.canOpenLastFile ? Theme.text : Theme.textFaint)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(model.canOpenLastFile ? Theme.field : Theme.field.opacity(0.45))
                )
            }
            .buttonStyle(.plain)
            .disabled(!model.canOpenLastFile)
            .help(openLastFileHelp)
            .accessibilityLabel(L("Ouvrir le dernier film enregistré", "Open last recorded movie"))

            // What the next take writes: it cannot change during one
            Picker("", selection: Binding(get: { model.output }, set: { model.setOutput($0) })) {
                ForEach(RecorderModel.outputs, id: \.name) { Text($0.title).tag($0.name) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            .fixedSize()
            .disabled(model.isRecording)
            .help(L("Un film par source, un seul film des sources assemblées, ou les deux", "A movie for each source, one movie of the sources assembled, or both"))
            .accessibilityLabel(L("Mode de sortie", "Output mode"))

            HStack(spacing: 4) {
                Button {
                    model.toggleSources()
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundStyle(model.showSources ? Theme.text : Theme.textDim)
                        .frame(width: 28, height: 24)
                        .background(RoundedRectangle(cornerRadius: 5).fill(model.showSources ? Theme.field : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.showSources
                    ? L("Masquer la barre des sources (\u{2325}\u{2318}S)", "Hide sources sidebar (\u{2325}\u{2318}S)")
                    : L("Afficher la barre des sources (\u{2325}\u{2318}S)", "Show sources sidebar (\u{2325}\u{2318}S)"))
                .accessibilityLabel(model.showSources
                    ? L("Masquer la barre des sources", "Hide sources sidebar")
                    : L("Afficher la barre des sources", "Show sources sidebar"))

                Button {
                    PreferencesWindowController.shared.show(model: model)
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textDim)
                        .frame(width: 28, height: 24)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.field.opacity(0.6)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Réglages (\u{2318},)", "Settings (\u{2318},)"))
                .accessibilityLabel(L("Réglages", "Settings"))

                Button {
                    model.toggleInspector()
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 13))
                        .foregroundStyle(model.showInspector ? Theme.text : Theme.textDim)
                        .frame(width: 28, height: 24)
                        .background(RoundedRectangle(cornerRadius: 5).fill(model.showInspector ? Theme.field : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.showInspector
                    ? L("Masquer la barre de réglages (\u{2325}\u{2318}I)", "Hide settings sidebar (\u{2325}\u{2318}I)")
                    : L("Afficher la barre de réglages (\u{2325}\u{2318}I)", "Show settings sidebar (\u{2325}\u{2318}I)"))
                .accessibilityLabel(model.showInspector
                    ? L("Masquer la barre de réglages", "Hide settings sidebar")
                    : L("Afficher la barre de réglages", "Show settings sidebar"))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .background(Theme.panel)
    }

    private var openLastFileHelp: String {
        if model.lastFile.isEmpty {
            return L("Ouvrir le dernier film enregistré avec l’application par défaut (\u{21E7}\u{2318}O)", "Open the last recorded movie with the default application (\u{21E7}\u{2318}O)")
        }
        let name = URL(fileURLWithPath: model.lastFile).lastPathComponent
        return L("Ouvrir « \(name) » avec l’application par défaut (\u{21E7}\u{2318}O)", "Open “\(name)” with the default application (\u{21E7}\u{2318}O)")
    }

    @ViewBuilder private var caption: some View {
        switch TakeCaption.of(state: model.state, notice: model.notice, failure: model.failure, frames: model.frames, dropped: model.dropped, soundLost: model.soundLeftOut) {
        case .none:
            EmptyView()
        case .notice(let notice):
            Label(notice, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.accent).font(.system(size: 12)).lineLimit(2)
        case .failure(let failure):
            Label(failure, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.record).font(.system(size: 12)).lineLimit(2)
        case .finishing:
            Text(L("Finalisation des films\u{2026}", "Finishing the movies\u{2026}")).font(.system(size: 12)).foregroundStyle(Theme.textDim)
        case .progress(let frames, let dropped, let soundLost):
            HStack(spacing: 0) {
                let frameUnit = frames == 1 ? L("image", "frame") : L("images", "frames")
                let droppedUnit = dropped == 1 ? L("perdue", "dropped") : L("perdues", "dropped")
                Text("\(frames) \(frameUnit) \u{00B7} \(dropped) \(droppedUnit)")
                    .foregroundStyle(dropped > 0 ? Theme.accent : Theme.textDim)
                if soundLost > 0 {
                    Text(L(" \u{00B7} \(TakeCaption.soundLostText(soundLost)) de son perdu", " \u{00B7} \(TakeCaption.soundLostText(soundLost)) of sound lost")).foregroundStyle(Theme.accent)
                }
            }
            .font(Theme.mono(12))
            .monospacedDigit()
        }
    }
}

/// What is said beside the time.
enum TakeCaption: Equatable {
    case none
    /// An error which has just happened: a refused message, a recording which could not start
    case notice(String)
    /// Why a recording ended, or why one of its movies has stopped while the others go on
    case failure(String)
    case finishing
    case progress(frames: Int, dropped: Int, soundLost: Double)

    static func of(state: String, notice: String, failure: String, frames: Int, dropped: Int, soundLost: Double = 0) -> TakeCaption {
        if !notice.isEmpty { return .notice(notice) }
        // A movie which has failed while the take goes on must stay in sight for as long as it does: nobody is
        // watching at the moment it happens
        if !failure.isEmpty { return .failure(failure) }
        switch state {
        case "recording": return .progress(frames: frames, dropped: dropped, soundLost: soundLost)
        case "finishing": return .finishing
        default: return .none
        }
    }

    /// Seconds of sound lost, said briefly: "0.4 s", "3.0 s", "12 s"; empty when none was
    static func soundLostText(_ seconds: Double) -> String {
        guard seconds > 0 else { return "" }
        return seconds < 10 ? String(format: "%.1f s", seconds) : String(format: "%.0f s", seconds)
    }
}

/// Stays pressed, and shows a stop square, for as long as a recording is in progress — whatever started it.
struct RecordButton: View {
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(isRecording ? Theme.record : Color.clear)
                    .overlay(Circle().strokeBorder(Theme.record, lineWidth: 2))
                if isRecording {
                    RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 12, height: 12)
                } else {
                    Circle().fill(Theme.record).frame(width: 14, height: 14)
                }
            }
            .frame(width: 34, height: 34)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? L("Arrêter l’enregistrement", "Stop recording") : L("Enregistrer", "Record"))
    }
}
