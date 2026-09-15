//
//  GOAssistantAccess.swift
//  Go Transit-Tracker
//
//  Who may open Ask GO: free riders with on-device Apple Intelligence, or any
//  Pro (monthly / yearly / lifetime / grace). Otherwise show the Pro paywall
//  instead of the chat sheet — cloud Gemini is a paid feature.
//

import Foundation

enum GOAssistantAccess {
    /// Free + on-device AI, or Pro (includes first-month grace). Else paywall.
    @MainActor
    static func canOpenAskGO(entitlement: EntitlementManager) -> Bool {
        if GOAssistantAvailability.current() == .availableOnDevice {
            return true
        }
        return entitlement.isProActive
    }
}
