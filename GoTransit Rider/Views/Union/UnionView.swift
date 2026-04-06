import SwiftUI

struct UnionView: View {
    @StateObject private var viewModel = UnionViewModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if viewModel.isLoading && viewModel.trips.isEmpty {
                    Spacer()
                    ProgressView()
                        .tint(Color("GOGreen"))
                    Spacer()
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
                    ScrollView {
                        LazyVStack(spacing: 12) {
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
                                .padding(.horizontal, 16)
                                .padding(.top, 12)
                            }

                            ForEach(viewModel.trips) { trip in
                                GoTripCard(
                                    trip: trip,
                                    from: .union,
                                    to: viewModel.destinationStation(for: trip),
                                    routeFare: nil,
                                    allowsExpansion: false
                                )
                                .padding(.horizontal, 16)
                            }
                        }
                        .padding(.bottom, 24)
                    }
                    .background(Color(UIColor.systemGroupedBackground))
                    .refreshable {
                        await viewModel.loadDepartures()
                    }
                }
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Union")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await viewModel.loadDepartures() }
    }

    private func relativeUpdatedText(from updated: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }
}
