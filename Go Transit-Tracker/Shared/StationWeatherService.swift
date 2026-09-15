//
//  StationWeatherService.swift
//  Go Transit-Tracker
//

import Foundation

/// Lightweight weather provider using Open-Meteo for station arrival notifications.
public actor StationWeatherService {
    public static let shared = StationWeatherService()

    public struct WeatherSummary: Codable, Sendable {
        public let temperatureCelsius: Double
        public let weatherCode: Int
        public let isDay: Bool
        public let fetchedAt: Date

        public var emoji: String {
            switch weatherCode {
            case 0:
                return isDay ? "☀️" : "🌙"
            case 1, 2:
                return isDay ? "🌤️" : "☁️"
            case 3:
                return "☁️"
            case 45, 48:
                return "🌫️"
            case 51...67, 80...82:
                return "🌧️"
            case 71...77, 85...86:
                return "❄️"
            case 95...99:
                return "⛈️"
            default:
                return isDay ? "☀️" : "🌙"
            }
        }

        public var temperatureString: String {
            "\(Int(round(temperatureCelsius)))°"
        }

        public var badgeText: String {
            "\(emoji) \(temperatureString)"
        }
    }

    private var cache: [String: WeatherSummary] = [:]
    private let cacheDuration: TimeInterval = 30 * 60 // 30 minutes

    private init() {}

    /// Fetch current weather for station coordinates (cached for 30 minutes).
    public func fetchWeather(latitude: Double, longitude: Double, stationCode: String) async -> WeatherSummary? {
        let key = stationCode.uppercased()
        if let cached = cache[key], Date().timeIntervalSince(cached.fetchedAt) < cacheDuration {
            return cached
        }

        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,weather_code,is_day"
        guard let url = URL(string: urlString) else { return nil }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 3.0
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }

            struct Response: Decodable {
                struct Current: Decodable {
                    let temperature_2m: Double
                    let weather_code: Int
                    let is_day: Int
                }
                let current: Current
            }

            let decoded = try JSONDecoder().decode(Response.self, from: data)
            let summary = WeatherSummary(
                temperatureCelsius: decoded.current.temperature_2m,
                weatherCode: decoded.current.weather_code,
                isDay: decoded.current.is_day == 1,
                fetchedAt: Date()
            )
            cache[key] = summary
            return summary
        } catch {
            return nil
        }
    }
}
