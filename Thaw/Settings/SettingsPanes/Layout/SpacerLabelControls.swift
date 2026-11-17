//
//  SpacerLabelControls.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI

/// The label part of a spacer's row: text or emoji in a field, or an SF Symbol
/// from a menu. Choosing one replaces the other; clearing both removes the label.
struct SpacerLabelControls: View {
    let spacer: MenuBarSpacer
    let spacerManager: MenuBarSpacerManager

    var body: some View {
        HStack(spacing: 8) {
            TextField("Text or emoji", text: textBinding)
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)
                .help("Show this text or emoji in the spacer. The spacer widens to fit it.")
            Picker("Symbol", selection: symbolBinding) {
                Text("No symbol").tag("")
                ForEach(MenuBarSpacerLabel.suggestedSymbols, id: \.self) { symbol in
                    Label {
                        Text(verbatim: symbol)
                    } icon: {
                        Image(systemName: symbol)
                    }
                    .tag(symbol)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .help("Show a symbol in the spacer.")
        }
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { spacer.label?.kind == .text ? spacer.label?.value ?? "" : "" },
            set: { spacerManager.setLabel(MenuBarSpacerLabel(kind: .text, value: $0), for: spacer.id) }
        )
    }

    private var symbolBinding: Binding<String> {
        Binding(
            get: { spacer.label?.kind == .symbol ? spacer.label?.value ?? "" : "" },
            set: { symbol in
                // "No symbol" must not wipe a text label the menu isn't showing.
                if symbol.isEmpty, spacer.label?.kind == .text {
                    return
                }
                spacerManager.setLabel(MenuBarSpacerLabel(kind: .symbol, value: symbol), for: spacer.id)
            }
        )
    }
}
