//
//  AppIconSelectionView.swift
//  Go Transit-Tracker
//
//  Screen matching Meetup-style custom App Icon selector.
//

import SwiftUI

struct AppIconSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var iconManager = AppIconManager.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    headerBar
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.top, 16)
                        .padding(.bottom, 24)

                    iconListCard
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.bottom, 32)
                }
            }
            .background(ShellTheme.sheetBackground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(ShellTheme.accent)
        .onAppear {
            iconManager.refreshCurrentIcon()
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(width: 40, height: 40)
                    .background(ShellTheme.cardBackground, in: Circle())
                    .overlay(
                        Circle()
                            .stroke(ShellTheme.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            Spacer()

            Text("App icon")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)

            Spacer()

            Color.clear
                .frame(width: 40, height: 40)
        }
    }

    // MARK: - Icon List Card

    private var iconListCard: some View {
        VStack(spacing: 0) {
            let options = AppIconManager.AppIconOption.allCases
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                iconRow(option: option)

                if index < options.count - 1 {
                    Divider()
                        .padding(.leading, 88)
                }
            }
        }
        .background(ShellTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        )
    }

    private func iconRow(option: AppIconManager.AppIconOption) -> some View {
        let isSelected = iconManager.currentIcon == option

        return Button {
            iconManager.selectIcon(option)
        } label: {
            HStack(spacing: 16) {
                Image(option.previewAssetName)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(Color.black.opacity(0.08), lineWidth: 0.5)
                    )
                    .shadow(color: Color.black.opacity(0.06), radius: 4, x: 0, y: 2)

                Text(option.displayName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)

                Spacer()

                radioButton(isSelected: isSelected)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(option.displayName) app icon")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    private func radioButton(isSelected: Bool) -> some View {
        ZStack {
            Circle()
                .stroke(
                    isSelected ? Color(red: 0.45, green: 0.38, blue: 0.85) : ShellTheme.cardBorder.opacity(0.9),
                    lineWidth: 2
                )
                .frame(width: 22, height: 22)

            if isSelected {
                Circle()
                    .fill(Color(red: 0.45, green: 0.38, blue: 0.85))
                    .frame(width: 12, height: 12)
            }
        }
    }
}
