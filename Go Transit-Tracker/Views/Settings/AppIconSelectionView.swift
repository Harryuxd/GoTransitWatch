//
//  AppIconSelectionView.swift
//  Go Transit-Tracker
//
//  Screen matching Meetup-style custom App Icon selector with automatic seasonal support.
//

import SwiftUI

struct AppIconSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var iconManager = AppIconManager.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    headerBar
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.top, 16)

                    autoSeasonalCard
                        .padding(.horizontal, ShellTheme.horizontalPadding)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("ALL ICONS")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .padding(.horizontal, 4)

                        iconListCard
                    }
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

    // MARK: - Auto Seasonal Toggle Card

    private var autoSeasonalCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Automatic (Seasonal)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)

                    Text("Automatically updates your icon to match the season in Ontario.")
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { iconManager.isAutoSeasonalEnabled },
                    set: { iconManager.setAutoSeasonalEnabled($0) }
                ))
                .labelsHidden()
                .tint(Color(red: 0.15, green: 0.58, blue: 0.32))
            }

            if iconManager.isAutoSeasonalEnabled {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Active: \(AppIconManager.seasonalIcon().displayName) season")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color(red: 0.15, green: 0.58, blue: 0.32))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(red: 0.15, green: 0.58, blue: 0.32).opacity(0.1))
                .clipShape(Capsule())
            }
        }
        .padding(16)
        .background(ShellTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        )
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
        let isCurrentSeason = AppIconManager.seasonalIcon() == option

        return Button {
            iconManager.selectIcon(option, disableAutoSeasonal: true)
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

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(option.displayName)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)

                        if isCurrentSeason {
                            Text("Current season")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color(red: 0.15, green: 0.58, blue: 0.32))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(red: 0.15, green: 0.58, blue: 0.32).opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }

                    Text(option.seasonMonthsDescription)
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                }

                Spacer()

                radioButton(isSelected: isSelected)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(option.displayName) app icon, \(option.seasonMonthsDescription)")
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
