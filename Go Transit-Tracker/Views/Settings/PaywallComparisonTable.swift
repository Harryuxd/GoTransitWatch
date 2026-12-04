import SwiftUI

//
//  PaywallComparisonTable.swift
//  Go Transit-Tracker
//
//  Free vs Pro feature grid for the GO transit watch Pro paywall, in the app's
//  ink/lime (and lifetime gold) theme. Feature split mirrors `memory.md`'s Free/Pro model.
//

struct PaywallComparisonTable: View {
    struct Style {
        var sectionTitleColor: Color
        var bodyTextColor: Color
        var includedColor: Color
        var excludedColor: Color
        var proColumnFill: Color
        var cardFill: Color
        var dividerColor: Color
    }

    struct Row: Identifiable {
        let id = UUID()
        let title: String
        let free: Bool
        let pro: Bool
    }

    let style: Style

    /// The two-departure row is moot while free riders get full-day schedules.
    private var visibleRows: [Row] {
        guard EntitlementManager.freeTierIncludesFullSchedules else { return rows }
        return rows.filter { $0.title != "Next 2 departures" }
    }

    private let rows: [Row] = [
        Row(title: "No ads", free: false, pro: true),
        Row(title: "Trip reminders & Live Activities", free: false, pro: true),
        Row(title: "Platform numbers for every train", free: false, pro: true),
        Row(title: "Union departures", free: false, pro: true),
        Row(title: "Home Screen widgets", free: false, pro: true),
        Row(title: "Train tracking", free: false, pro: true),
        Row(title: "Next 2 departures", free: true, pro: true),
        Row(title: "Next train's platform", free: true, pro: true),
        Row(title: "GO network map", free: true, pro: true),
        Row(title: "Full-day schedules", free: EntitlementManager.freeTierIncludesFullSchedules, pro: true),
        Row(title: "Trip planner & search", free: EntitlementManager.freeTierIncludesTripPlanner, pro: true),
        Row(title: "Save trips to My Trips", free: false, pro: true),
        Row(title: "Favourite routes", free: false, pro: true),
        Row(title: "Pick any service date", free: false, pro: true),
        Row(title: "Auto-select nearest station", free: false, pro: true),
        Row(title: "Custom app icons", free: false, pro: true),
    ]

    private let markColumnWidth: CGFloat = 56
    private let rowHorizontalPadding: CGFloat = 16
    private var proStripWidth: CGFloat { markColumnWidth + rowHorizontalPadding }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            ForEach(Array(visibleRows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle()
                        .fill(style.dividerColor)
                        .frame(height: 1)
                        .padding(.trailing, proStripWidth)
                }
                featureRow(row)
            }
        }
        .padding(.vertical, 6)
        .background(style.cardFill)
        .background(alignment: .trailing) {
            // Continuous lifted highlight behind the whole PRO column.
            style.proColumnFill
                .frame(width: proStripWidth)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(style.dividerColor, lineWidth: 1)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            Text("FEATURES")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(style.bodyTextColor)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("FREE")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(style.bodyTextColor)
                .frame(width: markColumnWidth)

            Text("PRO")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(style.includedColor)
                .frame(width: markColumnWidth)
        }
        .padding(.horizontal, rowHorizontalPadding)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private func featureRow(_ row: Row) -> some View {
        HStack(spacing: 0) {
            Text(LocalizedStringKey(row.title))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(style.sectionTitleColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            mark(isIncluded: row.free)
                .frame(width: markColumnWidth)

            mark(isIncluded: row.pro)
                .frame(width: markColumnWidth)
        }
        .padding(.horizontal, rowHorizontalPadding)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func mark(isIncluded: Bool) -> some View {
        if isIncluded {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(style.includedColor)
        } else {
            Image(systemName: "minus")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(style.excludedColor)
        }
    }
}
