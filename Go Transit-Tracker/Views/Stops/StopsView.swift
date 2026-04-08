import SwiftUI

// MARK: - Stops View
struct StopsView: View {
    @StateObject private var viewModel = StopsViewModel()

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.stops.isEmpty {
                    TrainLoadingView()
                } else {
                    List(viewModel.filteredStops) { stop in
                        NavigationLink(destination: StopDetailView(stop: stop)) {
                            StopRow(stop: stop)
                        }
                        .listRowBackground(Color(UIColor.systemBackground))
                        .listRowSeparatorTint(Color(UIColor.systemGray5))
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("All Stops")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $viewModel.searchText, prompt: "Search stations & stops...")
        }
        .task { await viewModel.loadStops() }
    }
}

// MARK: - Stop Row
struct StopRow: View {
    let stop: Stop

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color("GOGreen").opacity(0.12))
                    .frame(width: 42, height: 42)
                Image(systemName: "train.side.front.car")
                    .font(.system(size: 18))
                    .foregroundColor(Color("GOGreen"))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(stop.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                HStack(spacing: 8) {
                    if let code = stop.stopCode {
                        Text(code)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color("GOGreen").opacity(0.10))
                            .cornerRadius(4)
                    }
                    if let lat = stop.latitude, let lon = stop.longitude {
                        Text(String(format: "%.3f, %.3f", lat, lon))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            Spacer()
        }
        .padding(.vertical, 5)
    }
}

// MARK: - Stop Detail View
struct StopDetailView: View {
    let stop: Stop
    @StateObject private var viewModel: StopDetailViewModel

    init(stop: Stop) {
        self.stop    = stop
        _viewModel   = StateObject(wrappedValue: StopDetailViewModel(stop: stop))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                StopHeaderCard(stop: stop)

                if viewModel.isLoading {
                    ProgressView()
                        .tint(Color("GOGreen"))
                        .padding(30)
                } else if let service = viewModel.nextService {
                    NextServiceSection(service: service)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.badge.questionmark")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary)
                        Text("No upcoming service")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                    .padding(30)
                }
            }
            .padding(.bottom, 32)
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(stop.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.loadNextService() }
    }
}

// MARK: - Stop Header Card
struct StopHeaderCard: View {
    let stop: Stop

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color("GOGreen").opacity(0.12))
                        .frame(width: 52, height: 52)
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 22))
                        .foregroundColor(Color("GOGreen"))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(stop.displayName)
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(.primary)
                    if let code = stop.stopCode {
                        HStack(spacing: 4) {
                            Text("Stop Code")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(code)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(Color("GOGreen"))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color("GOGreen").opacity(0.10))
                                .cornerRadius(4)
                        }
                    }
                }
                Spacer()
            }

            if let lat = stop.latitude, let lon = stop.longitude {
                HStack(spacing: 6) {
                    Image(systemName: "location.fill")
                        .font(.caption)
                        .foregroundColor(Color("GOGreen"))
                    Text(String(format: "%.4f° N,  %.4f° W", lat, abs(lon)))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(18)
        .background(Color(UIColor.systemBackground))
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }
}

// MARK: - Next Service Section
struct NextServiceSection: View {
    let service: NextServiceData

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("NEXT SERVICE")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.secondary)
                PulseDot()
                Spacer()
            }
            .padding(.horizontal, 20)

            if let lines = service.lines {
                ForEach(lines) { line in
                    LineServiceCard(line: line)
                        .padding(.horizontal, 16)
                }
            }
        }
    }
}

// MARK: - Line Service Card
struct LineServiceCard: View {
    let line: LineService

    var lineColor: Color {
        Color(hex: GOLine.find(code: line.lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Text(line.lineCode ?? "??")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(lineColor)
                    .cornerRadius(5)

                Text(line.lineName ?? "")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)

                Spacer()
            }
            .padding(14)
            .background(lineColor.opacity(0.06))

            Divider()

            // Trips
            if let trips = line.trips {
                ForEach(trips.prefix(4)) { trip in
                    HStack {
                        Text(trip.displayTime)
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundColor(.primary)
                            .frame(width: 65, alignment: .leading)

                        Text(trip.destinationName ?? "")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)

                        Spacer()

                        if let plt = trip.platform {
                            VStack(spacing: 1) {
                                Text("PLT")
                                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.secondary)
                                Text(plt)
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundColor(lineColor)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if trip.id != trips.prefix(4).last?.id {
                        Divider().padding(.leading, 14)
                    }
                }
            }
        }
        .background(Color(UIColor.systemBackground))
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(lineColor.opacity(0.2), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
    }
}
