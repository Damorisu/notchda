import AppKit
import Observation
import CoreLocation
import Foundation
import SwiftUI

struct WeatherSnapshot: Equatable {
    let temperature: Int
    let conditionSymbol: String
    let conditionText: String
    let highTemperature: Int
    let lowTemperature: Int
    var locationName: String
    let conditionTint: Color
    var isAvailable: Bool = true

    /// Shown until the first successful fetch; never presents made-up values.
    static let unavailable = WeatherSnapshot(
        temperature: 0,
        conditionSymbol: "cloud",
        conditionText: "",
        highTemperature: 0,
        lowTemperature: 0,
        locationName: "",
        conditionTint: Color.white.opacity(0.6),
        isAvailable: false
    )
}

@Observable
final class WeatherService: NSObject, CLLocationManagerDelegate {
    private(set) var snapshot: WeatherSnapshot = .unavailable

    private let locationManager = CLLocationManager()
    @ObservationIgnored private var isFetching = false
    @ObservationIgnored private var lastFetchTime: Date?
    /// Seoul until Core Location or a manual city provides a coordinate.
    @ObservationIgnored private var coordinate = CLLocationCoordinate2D(latitude: 37.5665, longitude: 126.9780)
    @ObservationIgnored private var locationName = "서울"
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Fixed, network-free weather for deterministic rendering (`--visual-audit`).
    convenience init(fixedSnapshot: WeatherSnapshot) {
        self.init()
        snapshot = fixedSnapshot
    }

    func start() {
        guard refreshTask == nil else { return }
        requestLocation()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.fetchWeather()
                try? await Task.sleep(for: .seconds(25 * 60))
            }
        }
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func refreshNow(force: Bool = false) {
        if force { lastFetchTime = nil }
        guard refreshTask != nil else {
            start()
            return
        }
        Task {
            let manualCity = AppSettings.shared.weatherManualCity.trimmingCharacters(in: .whitespacesAndNewlines)
            if !manualCity.isEmpty {
                let placemark = try? await CLGeocoder().geocodeAddressString(manualCity).first
                if let location = placemark?.location { coordinate = location.coordinate }
                locationName = placemark?.locality ?? manualCity
            }
            await fetchWeather()
        }
    }

    private func requestLocation() {
        switch locationManager.authorizationStatus {
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .authorizedAlways: locationManager.requestLocation()
        default: break
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            coordinate = location.coordinate
            lastFetchTime = nil
            if let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first {
                locationName = placemark.locality ?? placemark.subLocality ?? placemark.administrativeArea ?? "내 위치"
            }
            await fetchWeather()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Keep the default or last known coordinate.
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        }
    }

    private func fetchWeather() async {
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }
        if let last = lastFetchTime, Date().timeIntervalSince(last) < 60 { return }
        guard let url = Self.forecastURL(for: coordinate),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let reading = Self.decodeForecast(data)
        else { return }  // Keep the last good snapshot (or `.unavailable`).

        let condition = Self.condition(for: reading.code)
        let latest = WeatherSnapshot(
            temperature: reading.temperature,
            conditionSymbol: condition.symbol,
            conditionText: condition.text,
            highTemperature: reading.high,
            lowTemperature: reading.low,
            locationName: locationName,
            conditionTint: condition.tint
        )
        if snapshot != latest { snapshot = latest }
        lastFetchTime = Date()
    }

    private static func forecastURL(for coordinate: CLLocationCoordinate2D) -> URL? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(coordinate.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        return components?.url
    }

    private struct ForecastReading {
        let temperature: Int
        let code: Int
        let high: Int
        let low: Int
    }

    private static func decodeForecast(_ data: Data) -> ForecastReading? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let temperature = current["temperature_2m"] as? Double,
              let code = current["weather_code"] as? Int,
              let daily = json["daily"] as? [String: Any]
        else { return nil }
        let high = (daily["temperature_2m_max"] as? [Double])?.first ?? temperature
        let low = (daily["temperature_2m_min"] as? [Double])?.first ?? temperature
        return ForecastReading(
            temperature: Int(temperature.rounded()),
            code: code,
            high: Int(high.rounded()),
            low: Int(low.rounded())
        )
    }

    static func condition(for code: Int) -> (symbol: String, text: String, tint: Color) {
        switch code {
        case 0:
            return ("sun.max.fill", "맑음", Color(red: 1.0, green: 0.72, blue: 0.18))
        case 1:
            return ("sun.max.fill", "대체로 맑음", Color(red: 1.0, green: 0.75, blue: 0.25))
        case 2:
            return ("cloud.sun.fill", "구름 조금", Color(red: 0.95, green: 0.76, blue: 0.38))
        case 3:
            return ("cloud.fill", "흐림", Color(red: 0.72, green: 0.76, blue: 0.82))
        case 45, 48:
            return ("cloud.fog.fill", "안개", Color(red: 0.68, green: 0.72, blue: 0.78))
        case 51...55:
            return ("cloud.drizzle.fill", "이슬비", Color(red: 0.45, green: 0.70, blue: 0.95))
        case 56, 57:
            return ("cloud.sleet.fill", "진눈깨비", Color(red: 0.55, green: 0.75, blue: 0.95))
        case 61...65, 80...82:
            return ("cloud.rain.fill", "비", Color(red: 0.32, green: 0.62, blue: 0.95))
        case 71...77, 85, 86:
            return ("snowflake", "눈", Color(red: 0.78, green: 0.88, blue: 1.0))
        case 95...99:
            return ("cloud.bolt.rain.fill", "뇌우", Color(red: 0.85, green: 0.60, blue: 0.95))
        default:
            return ("cloud.sun.fill", "구름 조금", Color(red: 0.95, green: 0.76, blue: 0.38))
        }
    }

    func openWeatherApp() {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
            return
        }
        let fallbackURL = URL(fileURLWithPath: "/System/Applications/Weather.app")
        if FileManager.default.fileExists(atPath: fallbackURL.path) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: fallbackURL, configuration: config, completionHandler: nil)
            return
        }
        if let webURL = URL(string: "https://weather.com") {
            NSWorkspace.shared.open(webURL)
        }
    }
}
