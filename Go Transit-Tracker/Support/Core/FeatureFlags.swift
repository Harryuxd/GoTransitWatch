//
//  FeatureFlags.swift
//  Go Transit-Tracker
//
//  Central, compile-time product feature flags. Keep these documented so it is
//  obvious why something is gated and what must be true before flipping it on.
//

import Foundation

enum FeatureFlags {
    /// User-generated Feature Requests board (anonymous Firebase submissions +
    /// upvotes). Gated OFF for the initial App Store release.
    ///
    /// App Store Review Guideline 1.2 requires UGC apps to ship: a terms/EULA
    /// zero-tolerance clause, content filtering, an in-app report mechanism, the
    /// ability to block abusive users, and a contact path. Until those land, the
    /// board stays hidden from Settings so it is not a submission blocker.
    /// Flip to `true` only after the 1.2 safeguards are implemented.
    static let featureRequestsBoardEnabled = false
}
