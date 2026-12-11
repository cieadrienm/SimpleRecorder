/*
 ContentView.swift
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

/// The window: the take on top, the sources on the left, what they deliver in the middle, the settings on the
/// right, the state at the bottom.
struct ContentView: View {
    @ObservedObject var model: RecorderModel

    var body: some View {
        VStack(spacing: 1) {
            TakeBar(model: model)
            HStack(spacing: 1) {
                if model.showSources {
                    SourcesSidebar(model: model)
                        .frame(width: 230)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                MonitorView(model: model)
                if model.showInspector {
                    InspectorView(model: model)
                        .frame(width: 230)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .clipped()
            .animation(.spring(duration: 0.22, bounce: 0.0), value: model.showSources)
            .animation(.spring(duration: 0.22, bounce: 0.0), value: model.showInspector)
            StatusBar(model: model)
        }
        .background(Theme.separator)
        .preferredColorScheme(.dark)
        .sheet(isPresented: Binding(
            get: { model.updater.isUpdateSheetPresented },
            set: { model.updater.isUpdateSheetPresented = $0 }
        )) {
            UpdateSheetView(updater: model.updater) {
                model.updater.isUpdateSheetPresented = false
            }
        }
    }
}
