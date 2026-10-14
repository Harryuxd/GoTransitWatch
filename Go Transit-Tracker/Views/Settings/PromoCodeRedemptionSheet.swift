import SwiftUI

/// Promo entry destination within the Settings sheet's navigation stack.
struct PromoCodeRedemptionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var promoManager = PromoCodeManager.shared

    @State private var codeInput = ""
    @State private var statusMessage: String?
    @State private var isSuccess = false
    @FocusState private var isFieldFocused: Bool

    private var canApply: Bool {
        !codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSuccess
    }

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "", backIcon: "arrow.left", onBack: {
                isFieldFocused = false
                dismiss()
            })

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Enter promo code")
                        .font(.largeTitle.bold())
                        .foregroundStyle(ShellTheme.primaryText)
                        .accessibilityAddTraits(.isHeader)

                    VStack(alignment: .leading, spacing: 12) {
                        codeField

                        Text("Apply a promo code to unlock GO transit watch Pro.")
                            .font(.subheadline)
                            .foregroundStyle(ShellTheme.secondaryText)

                        if let statusMessage {
                            Label(statusMessage, systemImage: isSuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(isSuccess ? ShellTheme.onTime : ShellTheme.late)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("promoCodeStatus")
                        }
                    }

                    if promoManager.isPromoActive, let expiresAt = promoManager.promoExpiresAt {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Pro promo active", systemImage: "ticket")
                                .font(.headline)
                                .foregroundStyle(ShellTheme.primaryText)
                            Text("Valid until \(expiresAt.formatted(date: .long, time: .omitted))")
                                .font(.subheadline)
                                .foregroundStyle(ShellTheme.secondaryText)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(ShellTheme.sheetBackground.ignoresSafeArea(edges: .bottom))
        // Respect the keyboard safe area so Apply follows the keyboard as it opens.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            applyButton
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.top, 12)
                .padding(.bottom, 16)
                .background(ShellTheme.sheetBackground)
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: codeInput) { _, _ in
            statusMessage = nil
        }
        .onAppear {
            promoManager.refreshState()
        }
    }

    private var codeField: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Promo code")
                    .font(.subheadline)
                    .foregroundStyle(ShellTheme.secondaryText)

                TextField("Enter code", text: $codeInput)
                    .font(.body.weight(.medium))
                    .foregroundStyle(ShellTheme.primaryText)
                    .tint(ShellTheme.accent)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($isFieldFocused)
                    .submitLabel(.go)
                    .onSubmit(handleRedeem)
                    .disabled(isSuccess)
                    .accessibilityLabel("Promo code")
                    .accessibilityIdentifier("promoCodeInput")
            }

            if !codeInput.isEmpty && !isSuccess {
                Button {
                    codeInput = ""
                    isFieldFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(ShellTheme.secondaryText)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear promo code")
            }
        }
        .padding(16)
        .background(ShellTheme.fieldBackground, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(isFieldFocused ? ShellTheme.accent : ShellTheme.cardBorder, lineWidth: isFieldFocused ? 2 : 1)
        }
    }

    private var applyButton: some View {
        Button {
            if isSuccess {
                dismiss()
            } else {
                handleRedeem()
            }
        } label: {
            Text(isSuccess ? "Done" : "Apply")
                .font(.headline)
                .foregroundStyle(ShellTheme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(ShellTheme.accent, in: Capsule())
                .opacity(canApply || isSuccess ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!canApply && !isSuccess)
        .accessibilityIdentifier("promoCodeApply")
    }

    private func handleRedeem() {
        guard canApply else { return }
        ShellHaptics.selection()
        switch promoManager.redeem(code: codeInput) {
        case .success(_, let description):
            ShellHaptics.success()
            isSuccess = true
            isFieldFocused = false
            statusMessage = "Applied! \(description)"
        case .alreadyUsed:
            ShellHaptics.error()
            statusMessage = "This promo code has already been used on this device."
        case .invalidCode:
            ShellHaptics.error()
            statusMessage = "That code isn't valid. Check it and try again."
        }
    }
}
