//
//  LiveActivityPushSessionClient.swift
//  Go Transit-Tracker
//
//  Registers ActivityKit push tokens with the live-activity-server so APNs can
//  refresh ContentState while the app is suspended or terminated.
//

import Foundation

enum LiveActivityPushSessionClient {
    struct RegisterBody: Encodable {
        let sessionID: String
        let pushToken: String
        /// Ordinary APNs token so boarding / arrival / unconfirmed-train alerts can be
        /// sent as banners without expanding the Dynamic Island.
        let alertPushToken: String?
        let kind: TripLiveActivityKind
        let payload: TripReminderPayload
        let attributes: ActivityAttributesPayload
        let contentState: TripReminderActivityAttributes.ContentState
        let notificationPreferences: TripNotificationPreferences
        let stopNotificationHistory: TrackedTripNotificationManager.StopNotificationHistory
        let environment: String
        let locale: String
    }

    /// Static ActivityAttributes fields the server needs for spine + routing.
    struct ActivityAttributesPayload: Encodable {
        let sessionID: String
        let kind: TripLiveActivityKind
        let routeLabel: String
        let fromCode: String
        let toCode: String
        let fromName: String
        let toName: String
        let lineName: String
        let lineCode: String?
        let tripNumber: String?
        let fireDate: Date
    }

    /// Register or rotate a push token for an active Live Activity session.
    /// Returns true only when the server accepted the current ActivityKit token.
    @discardableResult
    static func register(
        sessionID: String,
        pushToken: String,
        kind: TripLiveActivityKind,
        payload: TripReminderPayload,
        attributes: TripReminderActivityAttributes,
        contentState: TripReminderActivityAttributes.ContentState
    ) async -> Bool {
        guard LiveActivityPushConfig.isConfigured,
              let baseURL = LiveActivityPushConfig.baseURL,
              let secret = LiveActivityPushConfig.sharedSecret else {
            #if DEBUG
            print("[LiveActivityPush] registration skipped: server configuration is incomplete")
            #endif
            LiveActivityDebugTrace.logPushRegister(
                sessionID: sessionID,
                success: false,
                httpStatus: nil,
                skippedReason: "Server not configured (LiveActivityPushBaseURL / Secret)",
                tokenPrefix: String(pushToken.prefix(8))
            )
            return false
        }

        let body = RegisterBody(
            sessionID: sessionID,
            pushToken: pushToken,
            alertPushToken: FavouriteAlertPushManager.storedDeviceToken,
            kind: kind,
            payload: payload,
            attributes: ActivityAttributesPayload(
                sessionID: attributes.sessionID,
                kind: attributes.kind,
                routeLabel: attributes.routeLabel,
                fromCode: attributes.fromCode,
                toCode: attributes.toCode,
                fromName: attributes.fromName,
                toName: attributes.toName,
                lineName: attributes.lineName,
                lineCode: attributes.lineCode,
                tripNumber: attributes.tripNumber,
                fireDate: attributes.fireDate
            ),
            contentState: contentState,
            notificationPreferences: TripNotificationPreferences.current,
            stopNotificationHistory: TrackedTripNotificationManager.shared.stopNotificationHistory(for: payload.id),
            environment: apnsEnvironmentLabel,
            locale: AppLocaleResolver.current
        )

        var request = URLRequest(url: baseURL.appendingPathComponent("api/sessions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        do {
            request.httpBody = try JSONEncoder().encode(body)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode
                #if DEBUG
                if let status {
                    print("[LiveActivityPush] register failed: HTTP \(status)")
                } else {
                    print("[LiveActivityPush] register failed: non-HTTP response")
                }
                #endif
                let authHint = status == 401
                    ? "HTTP 401 — app LiveActivityPushSecret does not match Vercel LIVE_ACTIVITY_PUSH_SECRET (see Config/LocalSecrets.xcconfig)."
                    : nil
                LiveActivityDebugTrace.logPushRegister(
                    sessionID: sessionID,
                    success: false,
                    httpStatus: status,
                    skippedReason: authHint,
                    tokenPrefix: String(pushToken.prefix(8))
                )
                return false
            }
            LiveActivityDebugTrace.logPushRegister(
                sessionID: sessionID,
                success: true,
                httpStatus: http.statusCode,
                tokenPrefix: String(pushToken.prefix(8))
            )
            return true
        } catch {
            #if DEBUG
            print("[LiveActivityPush] register error: \(error.localizedDescription)")
            #endif
            LiveActivityDebugTrace.logPushRegister(
                sessionID: sessionID,
                success: false,
                httpStatus: nil,
                skippedReason: error.localizedDescription,
                tokenPrefix: String(pushToken.prefix(8))
            )
            return false
        }
    }

    /// Tell the server to stop polling and pushing for this session.
    static func unregister(sessionID: String) async {
        guard LiveActivityPushConfig.isConfigured,
              let baseURL = LiveActivityPushConfig.baseURL,
              let secret = LiveActivityPushConfig.sharedSecret else {
            return
        }

        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/sessions"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "sessionId", value: sessionID)]

        guard let url = components?.url else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        do {
            _ = try await URLSession.shared.data(for: request)
            LiveActivityDebugTrace.logPushUnregister(sessionID: sessionID)
        } catch {
            #if DEBUG
            print("[LiveActivityPush] unregister error: \(error.localizedDescription)")
            #endif
            LiveActivityDebugTrace.logPushUnregister(sessionID: sessionID, error: error.localizedDescription)
        }
    }

    // MARK: - Push-to-start

    struct ScheduledStartBody: Encodable {
        let sessionID: String
        let pushToStartToken: String
        let environment: String
        /// Unix seconds.
        let startAt: Int
        let payload: TripReminderPayload
        /// Encoded exactly as ActivityKit decodes it on the device.
        let attributes: TripReminderActivityAttributes
        let contentState: TripReminderActivityAttributes.ContentState
        let locale: String
    }

    /// Ask the server to start this trip's Live Activity at `startAt` (push-to-start).
    @discardableResult
    static func scheduleStart(
        sessionID: String,
        pushToStartToken: String,
        startAt: Date,
        payload: TripReminderPayload,
        attributes: TripReminderActivityAttributes,
        contentState: TripReminderActivityAttributes.ContentState
    ) async -> Bool {
        guard LiveActivityPushConfig.isConfigured,
              let baseURL = LiveActivityPushConfig.baseURL,
              let secret = LiveActivityPushConfig.sharedSecret else { return false }
        let body = ScheduledStartBody(
            sessionID: sessionID,
            pushToStartToken: pushToStartToken,
            environment: apnsEnvironmentLabel,
            startAt: Int(startAt.timeIntervalSince1970),
            payload: payload,
            attributes: attributes,
            contentState: contentState,
            locale: AppLocaleResolver.current
        )
        var request = URLRequest(url: baseURL.appendingPathComponent("api/scheduled-starts"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        do {
            request.httpBody = try JSONEncoder().encode(body)
            let (_, response) = try await URLSession.shared.data(for: request)
            let ok = (response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
            #if DEBUG
            print("[LiveActivityPush] schedule start \(sessionID.prefix(18)) at \(startAt): \(ok ? "ok" : "failed")")
            #endif
            return ok
        } catch {
            #if DEBUG
            print("[LiveActivityPush] schedule start error: \(error.localizedDescription)")
            #endif
            return false
        }
    }

    /// Cancel a pending push-to-start (trip removed, paused, or started on device).
    static func cancelScheduledStart(sessionID: String) async {
        guard LiveActivityPushConfig.isConfigured,
              let baseURL = LiveActivityPushConfig.baseURL,
              let secret = LiveActivityPushConfig.sharedSecret else { return }
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/scheduled-starts"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "sessionId", value: sessionID)]
        guard let url = components?.url else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        _ = try? await URLSession.shared.data(for: request)
    }

    private static var apnsEnvironmentLabel: String {
        APNsEnvironment.label
    }
}
