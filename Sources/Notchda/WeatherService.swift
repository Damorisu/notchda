import AppKit
import Combine
import CoreLocation
import Foundation
import SwiftUI

struct WeatherSnapshot: Equatable {
    let temperature: Int
    let conditionSymbol: String
    let conditionText: String
    let highTemperature: Int
    let lowTemperature: Int
    let locationName: String
    let conditionTint: Color
    var isAvailable: Bool = true

    static let fallback = WeatherSnapshot(
        temperature: 22,
        conditionSymbol: "sun.max.fill",
        conditionText: "맑음",
        highTemperature: 26,
        lowTemperature: 17,
        locationName: "서울",
        conditionTint: Color(red: 1.0, green: 0.72, blue: 0.18),
        isAvailable: true
    )
}

final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var snapshot: WeatherSnapshot = .fallback
    @Published private(set) var isLoading: Bool = false

    private let locationManager = CLLocationManager()
    private var lastFetchTime: Date?
    private var cachedCoordinate: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: 37.5665, longitude: 126.9780) // 서울 기본
    private var cachedLocationName: String = "서울"
    private var refreshTimer: Timer?
    private var hasStarted = false

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    deinit {
        refreshTimer?.invalidate()
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        requestLocation()
        fetchWeather()

        // 25분마다 백그라운드 갱신
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 25 * 60, repeats: true) { [weak self] _ in
            self?.fetchWeather()
        }
    }

    func refreshNow(force: Bool = false) {
        if force {
            lastFetchTime = nil
        }
        if !hasStarted {
            start()
            return
        }
        let manualCity = AppSettings.shared.weatherManualCity.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manualCity.isEmpty {
            CLGeocoder().geocodeAddressString(manualCity) { [weak self] placemarks, _ in
                guard let self else { return }
                if let location = placemarks?.first?.location {
                    self.cachedCoordinate = location.coordinate
                    self.cachedLocationName = placemarks?.first?.locality ?? manualCity
                } else {
                    self.cachedLocationName = manualCity
                }
                self.fetchWeather()
            }
            return
        }
        fetchWeather()
    }

    func requestLocation() {
        let status = locationManager.authorizationStatus
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else if status == .authorizedAlways {
            locationManager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        cachedCoordinate = location.coordinate
        reverseGeocode(location)
        fetchWeather()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 위치 실패 시 기본 위치 유지
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedAlways {
            manager.requestLocation()
        }
    }

    private func reverseGeocode(_ location: CLLocation) {
        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            guard let self, let placemark = placemarks?.first else { return }
            let name = placemark.locality ?? placemark.subLocality ?? placemark.administrativeArea ?? "내 위치"
            self.cachedLocationName = name
            DispatchQueue.main.async {
                self.snapshot = WeatherSnapshot(
                    temperature: self.snapshot.temperature,
                    conditionSymbol: self.snapshot.conditionSymbol,
                    conditionText: self.snapshot.conditionText,
                    highTemperature: self.snapshot.highTemperature,
                    lowTemperature: self.snapshot.lowTemperature,
                    locationName: name,
                    conditionTint: self.snapshot.conditionTint
                )
            }
        }
    }

    func fetchWeather() {
        if let last = lastFetchTime, Date().timeIntervalSince(last) < 60 {
            return
        }

        let lat = cachedCoordinate.latitude
        let lon = cachedCoordinate.longitude
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min&timezone=auto") else {
            return
        }

        isLoading = true
        let locationName = cachedLocationName

        let task = URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            defer {
                DispatchQueue.main.async { self?.isLoading = false }
            }
            guard let self, let data, error == nil else { return }

            do {
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let current = json["current"] as? [String: Any],
                      let tempDouble = current["temperature_2m"] as? Double,
                      let weatherCode = current["weather_code"] as? Int,
                      let daily = json["daily"] as? [String: Any],
                      let maxTemps = daily["temperature_2m_max"] as? [Double],
                      let minTemps = daily["temperature_2m_min"] as? [Double]
                else { return }

                let conditionInfo = Self.condition(for: weatherCode)
                let high = Int(maxTemps.first?.rounded() ?? tempDouble.rounded())
                let low = Int(minTemps.first?.rounded() ?? tempDouble.rounded())
                let temp = Int(tempDouble.rounded())

                let newSnapshot = WeatherSnapshot(
                    temperature: temp,
                    conditionSymbol: conditionInfo.symbol,
                    conditionText: conditionInfo.text,
                    highTemperature: high,
                    lowTemperature: low,
                    locationName: locationName,
                    conditionTint: conditionInfo.tint
                )

                DispatchQueue.main.async {
                    self.snapshot = newSnapshot
                    self.lastFetchTime = Date()
                }
            } catch {
                // 파싱 오류 시 fallback 유지
            }
        }
        task.resume()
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
