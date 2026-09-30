//
//  ShellDeferredTabContent.swift
//  Go Transit-Tracker
//
//  `TabView` can build every tab’s root on launch; defer Union / Search / UP
//  until the rider selects that tab so their `.task` loaders and view models
//  do not compete with first paint.
//

import SwiftUI

struct ShellDeferredTabContent<Tab: Hashable, Content: View>: View {
    let tab: Tab
    @Binding var selection: Tab
    @ViewBuilder var content: () -> Content

    @State private var didMount = false

    private var isSelected: Bool { selection == tab }

    var body: some View {
        Group {
            if didMount {
                content()
            } else {
                ShellTheme.sheetBackground
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if isSelected { didMount = true }
        }
        .onChange(of: selection) { _, newValue in
            if newValue == tab { didMount = true }
        }
    }
}
