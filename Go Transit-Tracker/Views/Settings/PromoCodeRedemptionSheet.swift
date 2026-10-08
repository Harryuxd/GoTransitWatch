import SwiftUI

//
//  PromoCodeRedemptionSheet.swift
//  Go Transit-Tracker
//
//  Bottom sheet allowing riders to enter and redeem promotional codes:
//  - Station names (e.g. UNION, OAKVILLE) -> 6 months free Pro
//  - Line names (e.g. LAKESHORE WEST, KITCHENER) -> 1 year free Pro
//  - VIP codes (e.g. HARRYVIP) -> 2 years free Pro
//

struct PromoCodeRedemptionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var promoManager = PromoCodeManager.shared
    @ObservedObject private var entitlementManager = EntitlementManager.shared

    @State private var codeInput: String = ""
    @State private var statusMessage: String?
    @State private var isSuccess: Bool = false
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                headerView

                VStack(spacing: 16) {
                    HStack {
                        Image(systemName: "ticket.fill")
                            .foregroundStyle(Color.lime)
                            .font(.system(size: 18))

                        TextField("Enter promo code (e.g. UNION)", text: $codeInput)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white)
                            .focused($isFieldFocused)
                            .submitLabel(.done)
                            .onSubmit {
                                handleRedeem()
                            }

                        if !codeInput.isEmpty {
                            Button {
                                codeInput = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color.white.opacity(0.4))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    }

                    if let statusMessage {
                        HStack(spacing: 8) {
                            Image(systemName: isSuccess ? "checkmark.seal.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(isSuccess ? Color.lime : Color.red)
                            Text(statusMessage)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(isSuccess ? Color.lime : Color.red.opacity(0.9))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                    }

                    redeemButton

                    if promoManager.isPromoActive, let expiresAt = promoManager.promoExpiresAt {
                        VStack(spacing: 4) {
                            Text("Active pass: \(promoManager.activeCode ?? "")")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.white)
                            Text("Valid until \(expiresAt.formatted(date: .long, time: .omitted))")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.6))
                        }
                        .padding(.top, 12)
                    }
                }

                Spacer()
            }
            .padding(24)
            .background(Color(hex: "#101317").ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundStyle(Color.lime)
                    .font(.system(size: 16, weight: .semibold))
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.fraction(0.55), .medium])
        .presentationDragIndicator(.visible)
        .onAppear {
            isFieldFocused = true
        }
    }

    private var headerView: some View {
        VStack(spacing: 8) {
            Image(systemName: "gift.fill")
                .font(.system(size: 34))
                .foregroundStyle(Color.lime)
                .padding(.bottom, 4)

            Text("Redeem Promo Code")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)

            Text("Enter a station name, giveaway pass, or VIP code to unlock full Pro access.")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
    }

    private var redeemButton: some View {
        Button {
            handleRedeem()
        } label: {
            Text("Redeem Code")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.lime.opacity(0.35) : Color.lime)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func handleRedeem() {
        ShellHaptics.selection()
        let result = promoManager.redeem(code: codeInput)
        switch result {
        case .success(_, let description):
            ShellHaptics.success()
            isSuccess = true
            statusMessage = "Success! Unlocked: \(description)"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                dismiss()
            }
        case .alreadyUsed:
            ShellHaptics.error()
            isSuccess = false
            statusMessage = "This promo code was already used on this device."
        case .invalidCode:
            ShellHaptics.error()
            isSuccess = false
            statusMessage = "Invalid code. Try entering your home station (e.g. UNION) or line name."
        }
    }
}
