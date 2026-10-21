//
//  ReportDataIssueSheet.swift
//  Go Transit-Tracker
//
//  Multi-select "what's wrong with this trip" form. Send stays disabled until
//  at least one issue is picked.
//

import SwiftUI

struct ReportDataIssueSheet: View {
    let context: DataIssueReportContext
    var onSent: () -> Void
    var onEmailInstead: (SupportMail) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<DataIssueCategory> = []
    @State private var details = ""
    @State private var isSending = false
    @State private var errorMessage: String?
    @FocusState private var isDetailsFocused: Bool

    private var canSend: Bool { !selected.isEmpty }

    var body: some View {
        ZStack {
            ShellTheme.sheetBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        intro

                        ForEach(DataIssueCategory.sections(isBus: context.isBus)) { section in
                            optionCard(title: section.title, categories: section.categories)
                        }

                        optionCard(title: nil, categories: [.other])

                        detailsField

                        Text("Your report includes this trip's details and the app's diagnostics log so we can trace what went wrong. It doesn't include your name or email.")
                            .font(.system(size: 13))
                            .foregroundStyle(ShellTheme.tertiaryText)
                            .padding(.horizontal, 4)
                    }
                    .padding(.horizontal, ShellTheme.horizontalPadding)
                    .padding(.top, 12)
                    .padding(.bottom, 40)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .interactiveDismissDisabled(isSending)
        .alert("Report not sent", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Try Again") { submit() }
            Button("Email Instead") {
                dismiss()
                onEmailInstead(context.fallbackMail)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(width: 44, height: 44)
                    .shellGlassCircle()
            }
            .buttonStyle(.plain)
            .disabled(isSending)
            .accessibilityLabel("Close")

            Spacer()

            Button(action: submit) {
                ZStack {
                    if isSending {
                        ProgressView().tint(ShellTheme.onAccent)
                    } else {
                        Image(systemName: "checkmark")
                            .font(.system(size: 17, weight: .bold))
                    }
                }
                .foregroundStyle(canSend ? ShellTheme.onAccent : ShellTheme.tertiaryText)
                .frame(width: 44, height: 44)
                .background(Circle().fill(canSend ? ShellTheme.accent : ShellTheme.fieldBackground))
                .animation(.easeOut(duration: 0.15), value: canSend)
            }
            .buttonStyle(.plain)
            .disabled(!canSend || isSending)
            .accessibilityLabel("Send report")
            .accessibilityHint(canSend ? "" : "Select at least one issue first")
        }
        .overlay {
            Text("Report Data Issue")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(context.heading)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text("Select what's wrong to help us improve \(AppBranding.displayName). Thanks for your help!")
                .font(.system(size: 17))
                .foregroundStyle(ShellTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Options

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 13, weight: .semibold))
            .tracking(ShellTheme.sectionLabelTracking)
            .foregroundStyle(ShellTheme.secondaryText)
            .padding(.leading, 16)
            .accessibilityAddTraits(.isHeader)
    }

    private func optionCard(title: String?, categories: [DataIssueCategory]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { sectionLabel(title) }

            VStack(spacing: 0) {
                ForEach(Array(categories.enumerated()), id: \.element) { index, category in
                    optionRow(category)
                    if index < categories.count - 1 {
                        Divider().overlay(ShellTheme.cardBorder).padding(.leading, 16)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .fill(ShellTheme.fieldBackground)
            )
        }
    }

    private func optionRow(_ category: DataIssueCategory) -> some View {
        let isOn = selected.contains(category)
        return Button {
            ShellHaptics.selection()
            if isOn { selected.remove(category) } else { selected.insert(category) }
        } label: {
            HStack(spacing: 12) {
                Text(category.label(isBus: context.isBus))
                    .font(.system(size: 17))
                    .foregroundStyle(ShellTheme.primaryText)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isOn ? ShellTheme.accent : ShellTheme.tertiaryText)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSending)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Details

    private var detailsField: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Anything else we should know?")

            ZStack(alignment: .topLeading) {
                if details.isEmpty {
                    Text("Tell us what you saw at the station or on the board. The more detail, the faster we can fix it.")
                        .font(.system(size: 17))
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $details)
                    .font(.system(size: 17))
                    .foregroundStyle(ShellTheme.primaryText)
                    .scrollContentBackground(.hidden)
                    .focused($isDetailsFocused)
                    .frame(minHeight: 140)
                    .onChange(of: details) { _, newValue in
                        if newValue.count > 2000 { details = String(newValue.prefix(2000)) }
                    }
                    .accessibilityLabel("Anything else we should know?")
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .fill(ShellTheme.fieldBackground)
            )
        }
    }

    // MARK: - Send

    private func submit() {
        guard canSend, !isSending else { return }
        isDetailsFocused = false
        isSending = true
        let categories = DataIssueCategory.allCases.filter(selected.contains)
        Task {
            do {
                try await DataIssueReportClient.send(context: context, categories: categories, details: details)
                ShellHaptics.success()
                onSent()
                dismiss()
            } catch {
                ShellHaptics.error()
                isSending = false
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? DataIssueReportClient.Failure.server.errorDescription
            }
        }
    }
}
