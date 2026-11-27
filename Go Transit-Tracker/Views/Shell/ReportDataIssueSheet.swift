//
//  ReportDataIssueSheet.swift
//  Go Transit-Tracker
//
//  Multi-select "what's wrong with this trip" form. Send stays disabled until
//  at least one issue is picked. Riders can attach a few screenshots.
//

import PhotosUI
import PostHog
import SwiftUI

struct ReportDataIssueSheet: View {
    enum Outcome { case sent, queued }

    let context: DataIssueReportContext
    var onSent: (Outcome) -> Void
    var onEmailInstead: (SupportMail) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<DataIssueCategory> = []
    @State private var details = ""
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var attachments: [DataIssueImageAttachment] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isProcessingImages = false
    @State private var imageErrorMessage: String?
    @FocusState private var isDetailsFocused: Bool

    private var canSend: Bool { !selected.isEmpty && !isProcessingImages }
    private var remainingImageSlots: Int { DataIssueImageProcessor.maxImages - attachments.count }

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

                        screenshotsField

                        Text("Your report includes this trip's details, the app's diagnostics log and any screenshots you add so we can trace what went wrong. It doesn't include your name or email, and photo location and camera details are removed.")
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
            if !attachments.isEmpty {
                Button("Send Without Screenshots") { submit(includeImages: false) }
            }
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

            Button { submit() } label: {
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
        Text(LocalizedStringKey(title)).textCase(.uppercase)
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
                    .postHogMask()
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

    // MARK: - Screenshots

    private var screenshotsField: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Screenshots")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                        screenshotThumbnail(attachment, number: index + 1)
                    }
                    if isProcessingImages {
                        thumbnailTile { ProgressView().tint(ShellTheme.secondaryText) }
                            .accessibilityLabel("Adding screenshots")
                    } else if remainingImageSlots > 0 {
                        PhotosPicker(selection: $pickerItems,
                                     maxSelectionCount: remainingImageSlots,
                                     selectionBehavior: .ordered,
                                     matching: .images) {
                            thumbnailTile {
                                VStack(spacing: 6) {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.system(size: 22))
                                    Text("Add")
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .foregroundStyle(ShellTheme.secondaryText)
                            }
                        }
                        .disabled(isSending)
                        .accessibilityLabel("Add screenshots")
                        .accessibilityHint("Up to \(remainingImageSlots) more")
                    }
                }
                .padding(.vertical, 2)
            }
            .postHogMask()

            Text(imageErrorMessage ?? String(localized: "Optional. Add up to \(DataIssueImageProcessor.maxImages), like a photo of the station board."))
                .font(.system(size: 13))
                .foregroundStyle(imageErrorMessage == nil ? ShellTheme.tertiaryText : Color.red)
                .padding(.horizontal, 4)
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            pickerItems = []
            addImages(from: items)
        }
    }

    private func thumbnailTile<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(ShellTheme.fieldBackground)
            .frame(width: 76, height: 104)
            .overlay(content())
    }

    private func screenshotThumbnail(_ attachment: DataIssueImageAttachment, number: Int) -> some View {
        Image(uiImage: attachment.preview)
            .resizable()
            .scaledToFill()
            .frame(width: 76, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button {
                    ShellHaptics.selection()
                    attachments.removeAll { $0.id == attachment.id }
                    imageErrorMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .frame(width: 44, height: 44, alignment: .topTrailing)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .disabled(isSending)
                .accessibilityLabel("Remove screenshot \(number)")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Screenshot \(number)")
    }

    private func addImages(from items: [PhotosPickerItem]) {
        isProcessingImages = true
        imageErrorMessage = nil
        Task {
            var failed = 0
            for item in items.prefix(remainingImageSlots) {
                guard let raw = try? await item.loadTransferable(type: Data.self),
                      let jpeg = await Task.detached(priority: .userInitiated, operation: {
                          DataIssueImageProcessor.jpeg(from: raw)
                      }).value,
                      let preview = UIImage(data: jpeg) else {
                    failed += 1
                    continue
                }
                attachments.append(DataIssueImageAttachment(jpegData: jpeg, preview: preview))
            }
            if failed > 0 {
                imageErrorMessage = failed == 1
                    ? String(localized: "Couldn't add one of those photos. Try a different one.")
                    : String(localized: "Couldn't add \(failed) of those photos. Try different ones.")
            }
            isProcessingImages = false
        }
    }

    // MARK: - Send

    private func submit(includeImages: Bool = true) {
        guard canSend, !isSending else { return }
        isDetailsFocused = false
        isSending = true
        let categories = DataIssueCategory.allCases.filter(selected.contains)
        let images = includeImages ? attachments.map(\.jpegData) : []
        let report: DataIssueReportClient.PreparedReport
        do {
            report = try DataIssueReportClient.prepare(context: context, categories: categories,
                                                       details: details, images: images)
        } catch {
            fail(error)
            return
        }
        // No signal (common on a moving train): keep it and send once back online,
        // so the rider isn't left tapping Send at a dead connection.
        guard NetworkMonitor.shared.isConnected else {
            queue(report)
            return
        }
        Task {
            do {
                try await DataIssueReportClient.post(report.body, hasImages: report.hasImages)
                ShellHaptics.success()
                onSent(.sent)
                dismiss()
            } catch where DataIssueReportClient.isConnectivityError(error) {
                queue(report)
            } catch {
                fail(error)
            }
        }
    }

    private func queue(_ report: DataIssueReportClient.PreparedReport) {
        DataIssueOutbox.shared.enqueue(report)
        AppAnalytics.logEvent(.dataIssueReportQueued)
        ShellHaptics.success()
        onSent(.queued)
        dismiss()
    }

    private func fail(_ error: Error) {
        ShellHaptics.error()
        isSending = false
        errorMessage = (error as? LocalizedError)?.errorDescription
            ?? DataIssueReportClient.Failure.server.errorDescription
    }
}
