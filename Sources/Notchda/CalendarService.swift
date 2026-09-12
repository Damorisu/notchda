import AppKit
import Combine
import EventKit
import Foundation

struct CalendarEventItem: Identifiable, Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarColor: NSColor
    let calendarTitle: String
    let location: String?

    var formattedTime: String {
        if isAllDay { return "종일" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")

        let calendar = Calendar.current
        if calendar.isDateInToday(startDate) {
            formatter.dateFormat = "HH:mm"
            let start = formatter.string(from: startDate)
            let end = formatter.string(from: endDate)
            return "\(start) - \(end)"
        } else {
            formatter.dateFormat = "M/d(E) HH:mm"
            return formatter.string(from: startDate)
        }
    }
}

final class CalendarService: ObservableObject {
    @Published private(set) var events: [CalendarEventItem] = []
    @Published private(set) var isAuthorized: Bool = false
    @Published private(set) var authorizationDenied: Bool = false

    private let eventStore = EKEventStore()
    private var storeObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?

    init() {
        checkAuthorization()
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshEvents()
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.checkAuthorization()
        }
    }

    deinit {
        if let storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    func checkAuthorization() {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .authorized, .fullAccess:
            isAuthorized = true
            authorizationDenied = false
            refreshEvents()
        case .denied, .restricted, .writeOnly:
            isAuthorized = false
            authorizationDenied = true
            events = []
        case .notDetermined:
            isAuthorized = false
            authorizationDenied = false
            requestAccess()
        @unknown default:
            isAuthorized = false
            authorizationDenied = false
        }
    }

    func requestAccess() {
        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.isAuthorized = granted
                    self?.authorizationDenied = !granted
                    if granted {
                        self?.refreshEvents()
                    }
                }
            }
        } else {
            eventStore.requestAccess(to: .event) { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.isAuthorized = granted
                    self?.authorizationDenied = !granted
                    if granted {
                        self?.refreshEvents()
                    }
                }
            }
        }
    }

    func refreshEvents() {
        guard isAuthorized else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let calendar = Calendar.current
            let startOfDay = calendar.startOfDay(for: Date())
            guard let endPeriod = calendar.date(byAdding: .day, value: 7, to: startOfDay) else { return }

            let predicate = self.eventStore.predicateForEvents(
                withStart: startOfDay,
                end: endPeriod,
                calendars: nil
            )

            let fetched = self.eventStore.events(matching: predicate)
                .sorted { $0.startDate < $1.startDate }
                .map { ekEvent in
                    CalendarEventItem(
                        id: ekEvent.eventIdentifier ?? UUID().uuidString,
                        title: ekEvent.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                            ? ekEvent.title!
                            : "제목 없는 일정",
                        startDate: ekEvent.startDate,
                        endDate: ekEvent.endDate,
                        isAllDay: ekEvent.isAllDay,
                        calendarColor: ekEvent.calendar.color,
                        calendarTitle: ekEvent.calendar.title,
                        location: ekEvent.location
                    )
                }

            DispatchQueue.main.async {
                self.events = fetched
            }
        }
    }

    func openCalendarApp(for date: Date = Date()) {
        if let calURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: calURL, configuration: config, completionHandler: nil)
            return
        }
        let fallbackURL = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        if FileManager.default.fileExists(atPath: fallbackURL.path) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: fallbackURL, configuration: config, completionHandler: nil)
        }
    }
}
