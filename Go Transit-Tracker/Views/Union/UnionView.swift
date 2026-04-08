import SwiftUI

struct UnionView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var viewModel = UnionViewModel()

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            unionContent
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Union")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await viewModel.loadDepartures() }
    }

    @ViewBuilder
    private var unionContent: some View {
        if viewModel.isLoading && viewModel.trips.isEmpty {
            List {
                HStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(UIColor.secondarySystemBackground))
                        .frame(width: 108, height: 12)
                    Spacer()
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(UIColor.secondarySystemBackground))
                        .frame(width: 92, height: 12)
                }
                .redacted(reason: .placeholder)
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                ForEach(0..<4, id: \.self) { _ in
                    UnionTripSkeletonRow()
                        .listRowInsets(EdgeInsets(top: 8, leading: isPadLayout ? 24 : 16, bottom: 8, trailing: isPadLayout ? 24 : 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color(UIColor.systemGroupedBackground))
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            ServiceErrorView(message: error)
        } else if viewModel.trips.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "building.2.crop.circle")
                    .font(.system(size: 42))
                    .foregroundColor(.secondary)
                Text("No Union departures right now")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if let updated = viewModel.lastUpdated {
                    HStack {
                        Text("UNION STATION")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Updated \(relativeUpdatedText(from: updated))")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                ForEach(viewModel.filteredTrips) { trip in
                    GoTripCard(
                        trip: trip,
                        from: .union,
                        to: viewModel.destinationStation(for: trip),
                        routeFare: nil,
                        allowsExpansion: true
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: isPadLayout ? 24 : 16, bottom: 8, trailing: isPadLayout ? 24 : 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .frame(maxWidth: isPadLayout ? 920 : .infinity, alignment: .center)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color(UIColor.systemGroupedBackground))
            .refreshable {
                await viewModel.loadDepartures()
            }
        }
    }

    private func relativeUpdatedText(from updated: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }
}

private struct UnionTripSkeletonRow: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color(UIColor.secondarySystemBackground))
                    .frame(width: 4)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 8) {
                            skeletonBlock(width: 88, height: 22)
                            skeletonBlock(width: 74, height: 11)
                        }

                        VStack(spacing: 8) {
                            skeletonCapsule(width: 102, height: 20)
                            HStack(spacing: 6) {
                                skeletonLine(width: 48)
                                Circle()
                                    .fill(Color(UIColor.secondarySystemBackground))
                                    .frame(width: 14, height: 14)
                                skeletonLine(width: 48)
                            }
                            skeletonBlock(width: 70, height: 10)
                        }
                        .frame(maxWidth: .infinity)

                        VStack(alignment: .trailing, spacing: 8) {
                            skeletonBlock(width: 88, height: 22)
                            skeletonBlock(width: 96, height: 11)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
        }
        .background(Color(UIColor.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
        .redacted(reason: .placeholder)
    }

    private func skeletonBlock(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(UIColor.secondarySystemBackground))
            .frame(width: width, height: height)
    }

    private func skeletonCapsule(width: CGFloat, height: CGFloat) -> some View {
        Capsule(style: .continuous)
            .fill(Color(UIColor.secondarySystemBackground))
            .frame(width: width, height: height)
    }

    private func skeletonLine(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 999, style: .continuous)
            .fill(Color(UIColor.secondarySystemBackground))
            .frame(width: width, height: 2)
    }
}
