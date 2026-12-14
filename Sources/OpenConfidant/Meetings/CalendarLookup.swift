import EventKit

/// Finds the calendar event a meeting belongs to, for its title and attendees.
@MainActor
final class CalendarLookup {
    static let shared = CalendarLookup()
    private let store = EKEventStore()

    static var isAuthorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestAccess() async -> Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return true
        case .notDetermined: return (try? await store.requestFullAccessToEvents()) ?? false
        default: return false
        }
    }

    struct Match {
        let title: String
        let attendees: [String]
    }

    /// The event going on at `date` (or starting within 10 minutes).
    func event(at date: Date) -> Match? {
        guard Self.isAuthorized else { return nil }
        let predicate = store.predicateForEvents(
            withStart: date.addingTimeInterval(-12 * 3600), end: date.addingTimeInterval(3600), calendars: nil)
        let candidates = store.events(matching: predicate).filter {
            !$0.isAllDay && $0.startDate <= date.addingTimeInterval(600) && $0.endDate > date
                && $0.availability != .free
        }
        let best = Self.pick(candidates.map { (start: $0.startDate, attendees: $0.attendees?.count ?? 0, event: $0) }, at: date)
        guard let event = best, let title = event.title, !title.isEmpty else { return nil }
        return Match(title: title, attendees: Self.names(event))
    }

    /// Prefer events with attendees (real meetings over blockers), then the
    /// one whose start is closest to now.
    nonisolated static func pick<T>(_ candidates: [(start: Date, attendees: Int, event: T)], at date: Date) -> T? {
        candidates.min { a, b in
            if (a.attendees > 0) != (b.attendees > 0) { return a.attendees > 0 }
            return abs(a.start.timeIntervalSince(date)) < abs(b.start.timeIntervalSince(date))
        }?.event
    }

    private static func names(_ event: EKEvent) -> [String] {
        var seen = Set<String>()
        return (event.attendees ?? []).compactMap { participant -> String? in
            guard participant.participantType != .room, participant.participantType != .resource else { return nil }
            let name = participant.name?.trimmingCharacters(in: .whitespaces)
            let label = (name?.isEmpty == false ? name : nil)
                ?? participant.url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
            return seen.insert(label).inserted ? label : nil
        }
    }
}
