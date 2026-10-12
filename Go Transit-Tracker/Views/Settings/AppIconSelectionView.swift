//
//  AppIconSelectionView.swift
//  Go Transit-Tracker
//
//  Screen matching Meetup-style custom App Icon selector with automatic seasonal support.
//

import SwiftUI

struct AppIconSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var iconManager = AppIconManager.shared

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "App icon")

            ScrollView {
                VStack(spacing: 20) {
                    notificationPreviewCard
                        .padding(.horizontal, ShellTheme.horizontalPadding)
                        .padding(.top, 4)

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
            .scrollIndicators(.hidden)
        }
        .background(ShellTheme.sheetBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .tint(ShellTheme.accent)
        .onAppear {
            iconManager.refreshCurrentIcon()
        }
    }

    // MARK: - Notification preview

    private var notificationPreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("NOTIFICATION PREVIEW")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ShellTheme.secondaryText)
                .padding(.horizontal, 4)

            AppIconNotificationPreviewBanner()
                .frame(maxWidth: .infinity)

            Text("Alerts use your active app icon. On some iOS versions, Notification Center may keep showing the previous icon until you send a new alert or restart your iPhone.")
                .font(.system(size: 12))
                .foregroundStyle(ShellTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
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
                    set: { newValue in
                        // Custom / seasonal icons are a Pro feature.
                        if newValue, !entitlementManager.hasAccess(to: .appIcons) {
                            entitlementManager.presentPaywall(source: .appIcons, bypassSessionLimit: true)
                            return
                        }
                        iconManager.setAutoSeasonalEnabled(newValue)
                    }
                ))
                .labelsHidden()
                .tint(ShellTheme.accent)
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
            ShellHaptics.heavyImpact()
            // Switching to any non-default icon requires Pro. Selecting the default
            // icon is always allowed so free riders can revert.
            if option != .primary, !entitlementManager.hasAccess(to: .appIcons) {
                entitlementManager.presentPaywall(source: .appIcons, bypassSessionLimit: true)
                return
            }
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
                                .foregroundStyle(ShellTheme.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(ShellTheme.accent.opacity(0.12))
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
                    isSelected ? ShellTheme.accent : ShellTheme.cardBorder.opacity(0.9),
                    lineWidth: 2
                )
                .frame(width: 22, height: 22)

            if isSelected {
                Circle()
                    .fill(ShellTheme.accent)
                    .frame(width: 12, height: 12)
            }
        }
    }
}
