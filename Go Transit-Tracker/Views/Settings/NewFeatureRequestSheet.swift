//
//  NewFeatureRequestSheet.swift
//  Go Transit-Tracker
//
//  Sheet to submit an anonymous feature request.
//

import PostHog
import SwiftUI

struct NewFeatureRequestSheet: View {
    @ObservedObject var service: FeatureRequestService
    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var details: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String? = nil
    @FocusState private var isTitleFocused: Bool

    private var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Feature title")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .textCase(.uppercase)
                            .tracking(ShellTheme.sectionLabelTracking)

                        TextField("e.g. Add platform walking directions", text: $title)
                            .postHogMask()
                            .font(.system(size: 16, weight: .medium))
                            .padding(14)
                            .background(ShellTheme.fieldBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(ShellTheme.cardBorder, lineWidth: 1)
                            )
                            .focused($isTitleFocused)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Details & context")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ShellTheme.secondaryText)
                                .textCase(.uppercase)
                                .tracking(ShellTheme.sectionLabelTracking)

                            Spacer()

                            Text("Optional")
                                .font(.system(size: 12))
                                .foregroundStyle(ShellTheme.tertiaryText)
                        }

                        ZStack(alignment: .topLeading) {
                            if details.isEmpty {
                                Text("Why is this feature helpful? What problem does it solve?")
                                    .font(.system(size: 15))
                                    .foregroundStyle(ShellTheme.tertiaryText)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 14)
                                    .allowsHitTesting(false)
                            }

                            TextEditor(text: $details)
                                .postHogMask()
                                .font(.system(size: 15))
                                .frame(minHeight: 120)
                                .padding(10)
                                .scrollContentBackground(.hidden)
                                .background(ShellTheme.fieldBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(ShellTheme.cardBorder, lineWidth: 1)
                                )
                        }
                    }

                    if let errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(errorMessage)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.red)
                        }
                        .padding(.top, 4)
                    }

                    Spacer(minLength: 24)
                }
                .padding(20)
            }
            .background(ShellTheme.sheetBackground.ignoresSafeArea())
            .navigationTitle("Suggest a Feature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        dismiss()
                    }
                    .foregroundStyle(ShellTheme.primaryText)
                    .disabled(isSubmitting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submit()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Submit")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(isValid ? ShellTheme.accent : ShellTheme.tertiaryText)
                        }
                    }
                    .disabled(!isValid || isSubmitting)
                }
            }
        }
        .onAppear {
            isTitleFocused = true
        }
    }

    private func submit() {
        guard isValid, !isSubmitting else { return }
        ShellHaptics.heavyImpact()
        isSubmitting = true
        errorMessage = nil

        Task {
            do {
                try await service.submitRequest(title: title, details: details)
                AppAnalytics.logEvent(.featureRequestSubmitted)
                ShellHaptics.success()
                dismiss()
            } catch {
                isSubmitting = false
                errorMessage = String(localized: "Failed to submit request: \(error.localizedDescription)")
                ShellHaptics.lightImpact()
            }
        }
    }
}
