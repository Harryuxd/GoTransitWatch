//
//  GOAssistantAvailability.swift
//  Go Transit-Tracker
//
//  Gates Apple Foundation Models (on-device) vs cloud Pro fallback for Ask GO.
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// How Ask GO will answer on this device right now.
enum GOAssistantBackend: String, Equatable {
    case onDevice
    case cloud
    case unavailable
}

/// Human-readable availability for the Ask sheet header / empty states.
enum GOAssistantAvailability {
    case availableOnDevice
    case deviceNotEligible
    case appleIntelligenceDisabled
    case modelNotReady
    case unknownUnavailable

    var backend: GOAssistantBackend {
        switch self {
        case .availableOnDevice: return .onDevice
        default: return .cloud
        }
    }

    var shortLabel: String {
        switch self {
        case .availableOnDevice: return "On-device"
        case .deviceNotEligible, .appleIntelligenceDisabled, .modelNotReady, .unknownUnavailable:
            return "Cloud (Pro)"
        }
    }

    var statusMessage: String {
        switch self {
        case .availableOnDevice:
            return "Answers on this device via Apple Intelligence. Live times come from GO tools."
        case .deviceNotEligible:
            return "Apple Intelligence isn’t available on this device. GO Train Watch Pro unlocks cloud Ask GO (monthly limit)."
        case .appleIntelligenceDisabled:
            return "Turn on Apple Intelligence in Settings for on-device answers, or use Pro cloud Ask GO."
        case .modelNotReady:
            return "Apple Intelligence is still downloading. Try again shortly, or use Pro cloud Ask GO."
        case .unknownUnavailable:
            return "On-device AI isn’t ready. GO Train Watch Pro unlocks cloud Ask GO (monthly limit)."
        }
    }

    /// Resolve current Foundation Models availability (compile-time + runtime gated).
    static func current() -> GOAssistantAvailability {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return resolveFoundationModels()
        }
        #endif
        return .deviceNotEligible
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func resolveFoundationModels() -> GOAssistantAvailability {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .availableOnDevice
        case .unavailable(.deviceNotEligible):
            return .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled):
            return .appleIntelligenceDisabled
        case .unavailable(.modelNotReady):
            return .modelNotReady
        case .unavailable:
            return .unknownUnavailable
        @unknown default:
            return .unknownUnavailable
        }
    }
    #endif
}
