import Foundation
import Testing
@testable import Runner

struct RunnerTests {
  private func rule(_ date: Date, days: [Int] = []) -> AlarmRule {
    AlarmRule(
      id: "wake", revision: "1", label: "Work", hour: 7, minute: 15, days: days,
      next: Int64(date.timeIntervalSince1970 * 1000), overrideAt: nil, travel: true,
      challenge: true, quietSeconds: 30, backup: true, snoozeMinutes: 5,
      snoozeLimit: 1, sound: "dawn", kind: "alarm")
  }

  @Test func timedMuteCannotBeRenewedAfterExpiryOrReload() throws {
    let now = Date()
    var alarm = rule(now)
    alarm.muteSeconds = 30
    let token = UUID()
    var entry = AlarmEntry(rule: alarm, primary: token)
    entry.activate(token, now: now)
    let muted = entry.muteOnce(now: now)
    #expect(muted)
    #expect(entry.session?.quietUntil == now.addingTimeInterval(30))
    let data = try JSONEncoder().encode(entry)
    var restored = try JSONDecoder().decode(AlarmEntry.self, from: data)
    let repeated = restored.muteOnce(now: now.addingTimeInterval(60))
    #expect(!repeated)
  }

  @Test func weekdaysWrapFromFridayToMonday() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let friday = try #require(calendar.date(
      from: DateComponents(year: 2026, month: 12, day: 25, hour: 7, minute: 15)))
    let alarm = rule(friday, days: [1, 2, 3, 4, 5])
    let monday = try #require(alarm.occurrence(from: friday, direction: .forward, calendar: calendar))
    #expect(monday.timeIntervalSince(friday) == 3 * 24 * 60 * 60)
    #expect(alarm.occurrence(from: monday, direction: .backward, calendar: calendar) == friday)
  }

  @Test func snoozeAndBackupShareAnOccurrenceAndCannotExtendQuietTime() throws {
    let time = Date(timeIntervalSince1970: 1_800_000_000)
    let primary = UUID()
    var entry = AlarmEntry(rule: rule(time), primary: primary)
    entry.activate(primary, now: time)
    entry.beginChallenge()
    let session = try #require(entry.session)
    #expect(session.travel && session.opened)
    #expect(session.quietUntil != nil)
    let snooze = FollowUp(token: UUID(), original: time, fire: time.addingTimeInterval(120))
    entry.snooze = snooze
    entry.session?.snoozes = 1
    entry.activate(snooze.token, now: snooze.fire)
    entry.beginChallenge()
    #expect(entry.session?.quietUntil == session.quietUntil)
    let backup = FollowUp(token: UUID(), original: time, fire: time.addingTimeInterval(300))
    entry.backup = backup
    let data = try JSONEncoder().encode(entry)
    var restored = try JSONDecoder().decode(AlarmEntry.self, from: data)
    restored.activate(backup.token, now: backup.fire)
    #expect(restored.session?.occurrence == session.occurrence)
    #expect(restored.session?.snoozes == 1)
    #expect(restored.session?.backup == true)
    #expect(restored.tokens == [primary, snooze.token, backup.token])
  }

  @Test func pendingSnoozeLocksOnlyWhileItsAlertIsRegistered() {
    let time = Date(timeIntervalSince1970: 1_800_000_000)
    let primary = UUID()
    var entry = AlarmEntry(rule: rule(time), primary: primary)
    let backup = FollowUp(token: UUID(), original: time, fire: time.addingTimeInterval(300))
    entry.backup = backup
    #expect(!entry.snoozed(registered: [primary, backup.token]))
    entry.activate(primary, now: time)
    #expect(!entry.snoozed(registered: [backup.token]))
    entry.session?.snoozes = 1
    entry.session?.active = false
    #expect(entry.snoozed(registered: [backup.token]))
    #expect(!entry.snoozed(registered: [primary]))
    let snooze = FollowUp(token: UUID(), original: time, fire: time.addingTimeInterval(120))
    entry.snooze = snooze
    #expect(entry.snoozed(registered: [snooze.token]))
    entry.activate(snooze.token, now: snooze.fire)
    #expect(!entry.snoozed(registered: [snooze.token, backup.token]))
  }

  @Test func newWeeklyFiringStartsWithNoPreviousProgress() throws {
    let calendar = Calendar.current
    let first = try #require(calendar.nextDate(
      after: .now, matching: DateComponents(hour: 7, minute: 15, second: 0), matchingPolicy: .nextTime))
    let weekday = (calendar.component(.weekday, from: first) + 5) % 7 + 1
    let alarm = rule(first, days: [weekday])
    let second = try #require(alarm.occurrence(from: first, direction: .forward))
    let token = UUID()
    var entry = AlarmEntry(rule: alarm, primary: token)
    entry.activate(token, now: first)
    let firstID = try #require(entry.session?.occurrence)
    entry.session?.snoozes = 1
    entry.beginChallenge()
    entry.activate(token, now: second)
    #expect(entry.session?.occurrence != firstID)
    #expect(entry.session?.travel == false)
    #expect(entry.session?.snoozes == 0)
    #expect(entry.session?.quietUntil == nil)
  }
}
