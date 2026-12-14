import EventKit
import SwiftUI

/// Adds a meeting's action items to Apple Reminders.
@MainActor
@Observable
final class RemindersExport {
    enum Access { case unknown, granted, denied }

    private let store = EKEventStore()
    private(set) var access: Access = .unknown
    private(set) var lists: [EKCalendar] = []
    var selectedListID: String?

    func requestAccess() async {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            access = .granted
        case .notDetermined:
            access = ((try? await store.requestFullAccessToReminders()) ?? false) ? .granted : .denied
        default:
            access = .denied
        }
        if access == .granted { loadLists() }
    }

    private func loadLists() {
        lists = store.calendars(for: .reminder)
            .filter(\.allowsContentModifications)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        if selectedListID == nil || !lists.contains(where: { $0.calendarIdentifier == selectedListID }) {
            selectedListID = store.defaultCalendarForNewReminders()?.calendarIdentifier ?? lists.first?.calendarIdentifier
        }
    }

    /// Add one reminder per item to the selected list. Returns how many were added.
    func add(_ items: [String], from meeting: Meeting) throws -> Int {
        guard let list = lists.first(where: { $0.calendarIdentifier == selectedListID }) else { return 0 }
        let source = "From the meeting “\(meeting.title)” on \(meeting.startedAt.formatted(date: .abbreviated, time: .shortened))."
        for item in items {
            let reminder = EKReminder(eventStore: store)
            reminder.title = MarkdownBlock.plainText(item)
            reminder.notes = source
            reminder.calendar = list
            try store.save(reminder, commit: false)
        }
        try store.commit()
        return items.count
    }

    static func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
    }
}

/// Sheet: pick action items and a list, then add them to Reminders.
struct SendToRemindersView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(MeetingPipeline.self) private var pipeline
    let meeting: Meeting
    let items: [String]

    @State private var reminders = RemindersExport()
    @State private var selected: Set<String> = []
    @State private var error: String?

    private var alreadySent: Set<String> { Set(meeting.remindersAdded ?? []) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Action Items to Reminders").font(.headline)
            switch reminders.access {
            case .unknown:
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            case .denied:
                VStack(alignment: .leading, spacing: 10) {
                    Label("OpenConfidant isn't allowed to use Reminders.", systemImage: "lock")
                    Text("Allow it in System Settings › Privacy & Security › Reminders, then try again.")
                        .foregroundStyle(.secondary)
                    Button("Open Privacy Settings") { RemindersExport.openPrivacySettings() }
                }
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            case .granted:
                List(items, id: \.self) { item in
                    Toggle(isOn: Binding(
                        get: { selected.contains(item) },
                        set: { if $0 { selected.insert(item) } else { selected.remove(item) } })) {
                        HStack {
                            Text(MarkdownBlock.plainText(item))
                            if alreadySent.contains(item) {
                                Text("Added").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(minHeight: 160)
                Picker("List", selection: $reminders.selectedListID) {
                    ForEach(reminders.lists, id: \.calendarIdentifier) { list in
                        Text(list.title).tag(Optional(list.calendarIdentifier))
                    }
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(selected.count == 1 ? "Add 1 Reminder" : "Add \(selected.count) Reminders") { add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(reminders.access != .granted || selected.isEmpty || reminders.selectedListID == nil)
            }
        }
        .padding(20)
        .frame(width: 460)
        .task {
            selected = Set(items).subtracting(alreadySent)
            await reminders.requestAccess()
        }
    }

    private func add() {
        let chosen = items.filter(selected.contains)
        do {
            _ = try reminders.add(chosen, from: meeting)
            pipeline.store.update(meeting.id) {
                $0.remindersAdded = Array(Set(($0.remindersAdded ?? []) + chosen))
            }
            dismiss()
        } catch {
            self.error = "Couldn't add the reminders: \(error.localizedDescription)"
        }
    }
}
