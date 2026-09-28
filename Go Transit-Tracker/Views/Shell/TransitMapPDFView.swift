//
//  TransitMapPDFView.swift
//

import SwiftUI
import PDFKit

struct TransitMapPDFView: View {
    let document: TransitMapDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: document.title) {
                if let url = document.bundleURL {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .frame(width: 46, height: 46)
                            .background(ShellTheme.cardBackground, in: Circle())
                            .overlay {
                                Circle().stroke(ShellTheme.cardBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share map")
                }
            }

            Group {
                if let url = document.bundleURL {
                    TransitMapPDFKitView(url: url)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView(
                        "Map unavailable",
                        systemImage: "doc.richtext",
                        description: Text("This PDF could not be loaded from the app bundle.")
                    )
                }
            }
        }
        .background(ShellTheme.sheetBackground)
    }
}

private struct TransitMapPDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .clear
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            uiView.document = PDFDocument(url: url)
        }
    }
}

struct TransitMapsListView: View {
    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "Transit maps")

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(TransitMapCatalog.all) { map in
                        NavigationLink {
                            TransitMapPDFInlineView(document: map)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "map.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(ShellTheme.accent)
                                    .frame(width: 28)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(map.title)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(ShellTheme.primaryText)
                                    if let subtitle = map.subtitle {
                                        Text(subtitle)
                                            .font(.system(size: 13))
                                            .foregroundStyle(ShellTheme.secondaryText)
                                    }
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(ShellTheme.tertiaryText)
                            }
                            .padding(.horizontal, ShellTheme.horizontalPadding)
                            .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)

                        Divider()
                            .padding(.leading, ShellTheme.horizontalPadding + 42)
                    }
                }
                .padding(.bottom, ShellTheme.chromeInset)
            }
            .scrollIndicators(.hidden)
        }
        .background(ShellTheme.sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Pushed inside an existing `NavigationStack` (e.g. More → Transit maps).
private struct TransitMapPDFInlineView: View {
    let document: TransitMapDocument

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: document.title) {
                if let url = document.bundleURL {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .frame(width: 46, height: 46)
                            .background(ShellTheme.cardBackground, in: Circle())
                            .overlay {
                                Circle().stroke(ShellTheme.cardBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share map")
                }
            }

            Group {
                if let url = document.bundleURL {
                    TransitMapPDFKitView(url: url)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView(
                        "Map unavailable",
                        systemImage: "doc.richtext",
                        description: Text("This PDF could not be loaded from the app bundle.")
                    )
                }
            }
        }
        .background(ShellTheme.sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
    }
}
