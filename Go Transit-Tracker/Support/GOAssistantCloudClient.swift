//
//  GOAssistantCloudClient.swift
//  Go Transit-Tracker
//
//  Calls live-activity-server `/api/assistant` for Pro cloud Ask GO answers.
//  Prefer SSE token streaming so the Ask sheet paints progressively; falls back
//  to a single JSON `{ answer }` body when the server returns application/json.
//  API keys stay server-side.
//

import Foundation

enum GOAssistantCloudClient {
    struct RequestBody: Encodable {
        let question: String
        let facts: String
        let fromCode: String?
        let toCode: String?
        let nearestCode: String?
        /// Ask the server for SSE deltas (OpenAI-compatible `data:` lines).
        let stream: Bool
    }

    struct ResponseBody: Decodable {
        let answer: String
        let model: String?
    }

    /// Minimal decode of OpenAI chat.completion.chunk SSE payloads.
    private struct StreamChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: String?
            }
            let delta: Delta?
        }
        let choices: [Choice]?
        let error: ErrorBody?
    }

    private struct ErrorBody: Decodable {
        let message: String?
    }

    enum CloudError: LocalizedError {
        case notConfigured
        case http(Int, String)
        case emptyAnswer

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "Cloud assistant isn’t configured on this build."
            case .http(let code, let message):
                return "Cloud assistant error (\(code)): \(message)"
            case .emptyAnswer:
                return "Cloud assistant returned an empty answer."
            }
        }
    }

    /// Yields the **accumulated** answer so far as each SSE delta arrives.
    static func askStreaming(
        question: String,
        facts: String,
        context: GOAssistantContext
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await streamIntoContinuation(
                        question: question,
                        facts: facts,
                        context: context,
                        continuation: continuation
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func streamIntoContinuation(
        question: String,
        facts: String,
        context: GOAssistantContext,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        guard LiveActivityPushConfig.isConfigured,
              let baseURL = LiveActivityPushConfig.baseURL,
              let secret = LiveActivityPushConfig.sharedSecret else {
            throw CloudError.notConfigured
        }

        var request = URLRequest(url: baseURL.appendingPathComponent("api/assistant"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60

        let body = RequestBody(
            question: question,
            facts: facts,
            fromCode: context.fromCode,
            toCode: context.toCode,
            nearestCode: context.nearestCode,
            stream: true
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        let contentType = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()

        guard (200..<300).contains(status) else {
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
            }
            // Prefer `{ "error": "…" }` when the server returns JSON capacity / Gemini errors.
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let serverError = obj["error"] as? String,
               !serverError.isEmpty {
                throw CloudError.http(status, serverError)
            }
            let message = String(data: data, encoding: .utf8) ?? "Unknown"
            throw CloudError.http(status, message)
        }

        // Non-streaming JSON fallback (older deploys or stream=false).
        if contentType.contains("application/json") {
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
            }
            let decoded = try JSONDecoder().decode(ResponseBody.self, from: data)
            let answer = decoded.answer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !answer.isEmpty else { throw CloudError.emptyAnswer }
            continuation.yield(answer)
            return
        }

        var accumulated = ""
        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { continue }
            let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let payloadData = payload.data(using: .utf8) else { continue }

            // Ignore our optional `event: meta` JSON if it ever lands as data.
            if let chunk = try? JSONDecoder().decode(StreamChunk.self, from: payloadData) {
                if let message = chunk.error?.message, !message.isEmpty {
                    throw CloudError.http(502, message)
                }
                if let piece = chunk.choices?.first?.delta?.content, !piece.isEmpty {
                    accumulated += piece
                    continuation.yield(accumulated)
                }
            }
        }

        let finalText = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalText.isEmpty else { throw CloudError.emptyAnswer }
        // Ensure the last paint is the trimmed final answer.
        if finalText != accumulated {
            continuation.yield(finalText)
        }
    }
}
