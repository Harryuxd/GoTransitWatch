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
        let kind: TripLiveActivityKind
        let payload: TripReminderPayload
        let attributes: ActivityAttributesPayload
        let contentState: TripReminderActivityAttributes.ContentState
        let environment: String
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
    static func register(
        sessionID: String,
        pushToken: String,
        kind: TripLiveActivityKind,
        payload: TripReminderPayload,
        attributes: TripReminderActivityAttributes,
        contentState: TripReminderActivityAttributes.ContentState
    ) async {
        guard LiveActivityPushConfig.isConfigured,
              let baseURL = LiveActivityPushConfig.baseURL,
              let secret = LiveActivityPushConfig.sharedSecret else {
            return
        }

        let body = RegisterBody(
            sessionID: sessionID,
            pushToken: pushToken,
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
            environment: apnsEnvironmentLabel
        )

        var request = URLRequest(url: baseURL.appendingPathComponent("api/sessions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        do {
            request.httpBody = try JSONEncoder().encode(body)
            let (_, response) = try await URLSession.shared.data(for: request)
            #if DEBUG
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                print("[LiveActivityPush] register failed: HTTP \(http.statusCode)")
            }
            #endif
        } catch {
            #if DEBUG
            print("[LiveActivityPush] register error: \(error.localizedDescription)")
            #endif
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
        } catch {
            #if DEBUG
            print("[LiveActivityPush] unregister error: \(error.localizedDescription)")
            #endif
        }
    }

    private static var apnsEnvironmentLabel: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }
}
