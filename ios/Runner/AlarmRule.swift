import ActivityKit
import AlarmKit
import AppIntents
import Foundation
import SwiftUI

struct AlarmFailure: LocalizedError {
  let message: String
  var errorDescription: String? { message }
  init(_ message: String) { self.message = message }
}

/// Only scheduling data crosses into AlarmKit. Target contents and challenge
/// answers never enter the native schedule, intents or lock-screen presentation.
struct AlarmRule: Codable {
  let id: String
  let revision: String
  let label: String
  let hour: Int
  let minute: Int
  let days: [Int]
  let next: Int64
  let overrideAt: Int64?
  let travel: Bool
  let challenge: Bool
  let quietSeconds: Int
  var muteSeconds: Int? = nil
  let backup: Bool
  let snoozeMinutes: Int
  let snoozeLimit: Int
  let sound: String
  let kind: String

  private static let weekdays: [Locale.Weekday] = [
    .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday,
  ]
  var first: Date { Date(timeIntervalSince1970: Double(next) / 1000) }
  var repeats: Bool { !days.isEmpty }
  var hasBackup: Bool { challenge && backup }

  func validate() throws {
    guard !id.isEmpty, (0...23).contains(hour), (0...59).contains(minute),
          days.allSatisfy({ (1...7).contains($0) }), first > .now else {
      throw AlarmFailure("Choose a future alarm time.")
    }
    if overrideAt != nil && repeats && !travel {
      throw AlarmFailure("AlarmKit cannot skip just one weekday. Your weekly alarm is unchanged.")
    }
  }

  // Relative schedules follow local time. These dates are for matching a
  // backup or secondary action to its parent. AlarmKit owns the recurrence.
  func occurrence(from date: Date, direction: Calendar.SearchDirection,
                  calendar: Calendar = .current) -> Date? {
    guard repeats else { return first }
    let matches = days.compactMap { isoDay in
      calendar.nextDate(
        after: date,
        matching: DateComponents(hour: hour, minute: minute, second: 0, weekday: isoDay % 7 + 1),
        matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: direction)
    }
    return direction == .forward ? matches.min() : matches.max()
  }

  var schedule: Alarm.Schedule {
    if !repeats { return .fixed(first) }
    return .relative(.init(
      time: .init(hour: hour, minute: minute),
      repeats: .weekly(days.map { Self.weekdays[$0 - 1] })
    ))
  }

  func configuration(for token: UUID, isBackup: Bool = false,
                     snoozes: Int = 0, fire: Date? = nil) throws
    -> AlarmManager.AlarmConfiguration<DaybreakMetadata> {
    let name = label.isEmpty ? "Daybreak" : label
    let display = isBackup ? "\(name) · Backup" : name
    let title: LocalizedStringResource = "\(display)"
    let button: AlarmButton?
    let action: (any LiveActivityIntent)?
    if challenge {
      button = AlarmButton(text: "Start challenge", textColor: .white, systemImageName: "sunrise.fill")
      action = ChallengeIntent(token: token)
    } else if snoozes < snoozeLimit {
      button = AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz")
      action = SnoozeIntent(token: token)
    } else {
      button = nil
      action = nil
    }

    let alert: AlarmPresentation.Alert
    if #available(iOS 26.1, *) {
      alert = AlarmPresentation.Alert(
        title: title, secondaryButton: button,
        secondaryButtonBehavior: button == nil ? nil : .custom)
    } else {
      alert = AlarmPresentation.Alert(
        title: title,
        stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
        secondaryButton: button, secondaryButtonBehavior: button == nil ? nil : .custom)
    }

    let useTimer = snoozes > 0 || (kind == "nap" && !isBackup)
    let countdown: AlarmPresentation.Countdown? = useTimer ? .init(title: title) : nil
    let attributes = AlarmAttributes(
      presentation: AlarmPresentation(alert: alert, countdown: countdown),
      metadata: DaybreakMetadata(label: name, snoozed: snoozes > 0),
      tintColor: Color(red: 1, green: 0.72, blue: 0.57))
    let audio: AlertConfiguration.AlertSound
    if sound == "dawn" || sound == "pulse" {
      audio = .named("\(sound).wav")
    } else {
      audio = .default
    }
    let stop = AlarmStoppedIntent(token: token)
    if useTimer {
      let duration = (fire ?? first).timeIntervalSinceNow
      guard duration > 0 else { throw AlarmFailure("This countdown has expired.") }
      return .timer(duration: duration, attributes: attributes, stopIntent: stop,
                    secondaryIntent: action, sound: audio)
    }
    return .init(schedule: fire.map { .fixed($0) } ?? schedule, attributes: attributes,
                 stopIntent: stop, secondaryIntent: action, sound: audio)
  }
}

struct FollowUp: Codable {
  let token: UUID
  let original: Date
  let fire: Date
}

struct WakeSession: Codable {
  var occurrence = UUID().uuidString
  let original: Date
  var source: UUID
  var snoozes = 0
  var active = true
  var silent = false
  var muteUsed: Bool? = nil
  var opened = false
  var quietUntil: Date?
  var travel: Bool
  var backup: Bool
}

struct AlarmEntry: Codable {
  let rule: AlarmRule
  let primary: UUID
  var backup: FollowUp?
  var snooze: FollowUp?
  var session: WakeSession?

  var tokens: Set<UUID> { Set([primary, backup?.token, snooze?.token].compactMap { $0 }) }

  /// Waiting to ring again. A snooze near the backup leaves only the backup.
  /// Require a live registration so a lost alert can never lock the alarm.
  func snoozed(registered: Set<UUID>) -> Bool {
    guard let session, !session.active, session.snoozes > 0 else { return false }
    return [snooze, backup].compactMap { $0 }.contains {
      $0.original == session.original && registered.contains($0.token)
    }
  }

  mutating func muteOnce(now: Date = .now) -> Bool {
    let seconds = min(rule.muteSeconds ?? 60, 120)
    guard rule.challenge, seconds > 0, var current = session, current.active,
          !current.silent, current.muteUsed != true,
          (current.quietUntil ?? .distantPast) <= now else { return false }
    current.opened = true
    current.muteUsed = true
    current.quietUntil = now.addingTimeInterval(TimeInterval(seconds))
    session = current
    return true
  }

  mutating func beginChallenge() {
    guard var current = session else { return }
    current.opened = true
    let seconds = rule.quietSeconds
    if current.quietUntil == nil && seconds > 0 {
      current.quietUntil = Date.now.addingTimeInterval(TimeInterval(seconds))
    }
    session = current
  }

  mutating func activate(_ token: UUID, now: Date = .now) {
    let isBackup = token == backup?.token
    let original: Date
    if let next = [backup, snooze].compactMap({ $0 }).first(where: { $0.token == token }) {
      original = next.original
    } else {
      original = rule.occurrence(from: now.addingTimeInterval(1), direction: .backward) ?? rule.first
    }
    if session == nil || session?.original != original {
      session = WakeSession(original: original, source: token,
                            travel: rule.travel && abs(original.timeIntervalSince(rule.first)) < 1,
                            backup: isBackup)
    }
    if session?.source != token {
      if let end = session?.quietUntil, end > now { session?.quietUntil = now }
      session?.silent = false
      session?.opened = false
    }
    session?.source = token
    session?.active = true
    session?.backup = isBackup
  }
}
