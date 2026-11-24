//
//  FeatureRequestsView.swift
//  Go Transit-Tracker
//
//  Feature Request board with anonymous upvoting and real-time status.
//

import PostHog
import SwiftUI

enum FeatureRequestFilter: String, CaseIterable, Identifiable {
    case topVoted = "Top Voted"
    case newest = "Newest"
    case myIdeas = "My Ideas"
    case completed = "Completed"

    var id: String { rawValue }
}

struct FeatureRequestsView: View {
    @StateObject private var service = FeatureRequestService.shared
    @State private var selectedFilter: FeatureRequestFilter = .topVoted
    @State private var searchQuery: String = ""
    @State private var showNewRequestSheet: Bool = false
    @State private var requestPendingDeletion: FeatureRequest? = nil
    @State private var showDeleteAlert: Bool = false
    @Environment(\.dismiss) private var dismiss

    private var filteredRequests: [FeatureRequest] {
        var list = service.requests

        // Filter by tab
        switch selectedFilter {
        case .topVoted:
            list = list.filter { $0.status != .completed }
                .sorted { $0.upvoteCount > $1.upvoteCount }
        case .newest:
            list = list.filter { $0.status != .completed }
                .sorted { $0.createdAt > $1.createdAt }
        case .myIdeas:
            let uid = service.currentUserId
            list = list.filter { !uid.isEmpty && ($0.authorId == uid || $0.isVoted(by: uid)) }
                .sorted { $0.upvoteCount > $1.upvoteCount }
        case .completed:
            list = list.filter { $0.status == .completed }
                .sorted { $0.createdAt > $1.createdAt }
        }

        // Filter by search query
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            list = list.filter {
                $0.title.lowercased().contains(query) ||
                $0.details.lowercased().contains(query)
            }
        }

        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(spacing: 16) {
                    searchBar
                    filterTabs

                    Group {
                    if service.isLoading && service.requests.isEmpty {
                        loadingPlaceholder
                    } else if filteredRequests.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredRequests) { request in
                                featureRequestCard(request)
                            }
                        }
                    }
                    }
                    .postHogMask(!searchQuery.isEmpty)
                }
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .background(ShellTheme.sheetBackground)
        }
        .background(ShellTheme.sheetBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .shellSheet(isPresented: $showNewRequestSheet, onDismiss: {
            service.startListening()
        }) {
            NewFeatureRequestSheet(service: service)
                .presentationDetents([.fraction(0.85), .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Delete Feature Request?", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) {
                if let request = requestPendingDeletion {
                    Task {
                        try? await service.deleteRequest(request)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let request = requestPendingDeletion {
                Text("Are you sure you want to delete \"\(request.title)\"? This cannot be undone.")
            }
        }
        .onAppear {
            service.startListening()
        }
        .onDisappear {
            service.stopListening()
        }
    }

    // MARK: - Header

    private var header: some View {
        ShellSubpageHeader(title: "Feature Requests") {
            Button {
                ShellHaptics.lightImpact()
                showNewRequestSheet = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(width: 46, height: 46)
                    .background(ShellTheme.cardBackground, in: Circle())
                    .overlay {
                        Circle().stroke(ShellTheme.cardBorder, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Suggest a Feature")
        }
    }

    // MARK: - Search & Filters

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.tertiaryText)

            TextField("Search ideas or suggestions…", text: $searchQuery)
                .postHogMask()
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.primaryText)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(ShellTheme.fieldBackground, in: Capsule())
        .overlay(
            Capsule()
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        )
    }

    private var filterTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FeatureRequestFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    Button {
                        ShellHaptics.selection()
                        selectedFilter = filter
                    } label: {
                        Text(filter.rawValue)
                            .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? ShellTheme.onAccent : ShellTheme.secondaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? ShellTheme.accent : ShellTheme.cardBackground,
                                in: Capsule()
                            )
                            .overlay {
                                if !isSelected {
                                    Capsule().stroke(ShellTheme.cardBorder, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Request Card

    private func featureRequestCard(_ request: FeatureRequest) -> some View {
        let isVoted = request.isVoted(by: service.currentUserId)

        return HStack(alignment: .top, spacing: 14) {
            // Upvote Button
            Button {
                AppAnalytics.logEvent(.featureRequestVoteChanged(action: isVoted ? "removed" : "added"))
                service.toggleUpvote(for: request)
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: isVoted ? "chevron.up" : "chevron.up")
                        .font(.system(size: 14, weight: .bold))
                    Text("\(request.upvoteCount)")
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundStyle(isVoted ? ShellTheme.accent : ShellTheme.primaryText)
                .frame(width: 50, height: 60)
                .background(
                    isVoted ? ShellTheme.accentSoft : ShellTheme.fieldBackground,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isVoted ? ShellTheme.accent.opacity(0.4) : ShellTheme.cardBorder, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Upvote. Current count: \(request.upvoteCount)")

            // Content
            VStack(alignment: .leading, spacing: 6) {
                Text(request.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if !request.details.isEmpty {
                    Text(request.details)
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    // Status Badge
                    HStack(spacing: 4) {
                        Image(systemName: request.status.icon)
                            .font(.system(size: 11, weight: .bold))
                        Text(request.status.title)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(request.status.badgeForeground)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(request.status.badgeBackground, in: Capsule())

                    Spacer()

                    Text(request.relativeTime)
                        .font(.system(size: 11))
                        .foregroundStyle(ShellTheme.tertiaryText)

                    if !service.currentUserId.isEmpty && request.authorId == service.currentUserId {
                        Menu {
                            Button(role: .destructive) {
                                requestPendingDeletion = request
                                showDeleteAlert = true
                            } label: {
                                Label("Delete Request", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(ShellTheme.tertiaryText)
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(ShellTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        )
    }

    // MARK: - Loading & Empty States

    /// Card-shaped placeholders matching `featureRequestCard`, so the list
    /// doesn't jump from a spinner to cards when suggestions arrive.
    private var loadingPlaceholder: some View {
        VStack(spacing: 12) {
            ForEach(0..<4, id: \.self) { index in
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 6) {
                        ShellSkeleton.block(width: 22, height: 14, cornerRadius: 4)
                        ShellSkeleton.block(width: 26, height: 18, cornerRadius: 5)
                    }
                    .frame(width: 44, height: 56)
                    VStack(alignment: .leading, spacing: 8) {
                        ShellSkeleton.block(width: index.isMultiple(of: 2) ? 190 : 150, height: 16)
                        ShellSkeleton.block(height: 11, cornerRadius: 4)
                        ShellSkeleton.block(width: 120, height: 11, cornerRadius: 4)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ShellTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                        .stroke(ShellTheme.cardBorder, lineWidth: 1)
                )
            }
        }
        .shimmering()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading suggestions")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "lightbulb.slash")
                .font(.system(size: 36))
                .foregroundStyle(ShellTheme.tertiaryText)
                .padding(.top, 24)

            Text(searchQuery.isEmpty ? "No requests found" : "No results for \"\(searchQuery)\"")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)

            Text(searchQuery.isEmpty ? "Have an idea to make GO transit watch better? Tap + to propose it!" : "Try searching for something else or suggest this feature.")
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button {
                ShellHaptics.lightImpact()
                showNewRequestSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("Suggest a Feature")
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.onAccent)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(ShellTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}
