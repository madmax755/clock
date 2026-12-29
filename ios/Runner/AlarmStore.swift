import AlarmKit
import Foundation
import UIKit

/// LiveActivityIntent actions and Flutter can arrive concurrently (including
/// during a suspension inside schedule). Process whole transactions in order.
@MainActor
final class AlarmStore {
  static let shared = AlarmStore()
  private let manager = AlarmManager.shared
  private let key = "daybreak.native.1"
  private var entries: [String: AlarmEntry] = [:]
  private var pending: Task<Void, Never>?
  private var observer: Task<Void, Never>?
  private var warning: String?
  let audio = ChallengeAudio()
  var changed: (() -> Void)?

  private init() {
    if let data = UserDefaults.standard.data(forKey: key) {
      do {
        entries = try JSONDecoder().decode([String: AlarmEntry].self, from: data)
      } catch {
        warning = "Saved alarms could not be read. Check alarm registrations."
      }
    }
  }

  func observe() {
    observer?.cancel()
    observer = Task {
      for await _ in manager.alarmUpdates {
        guard !Task.isCancelled else { return }
        changed?()
      }
    }
  }

  private func serial<T>(_ body: @escaping @MainActor () async throws -> T) async throws -> T {
    let previous = pending
    let task = Task { @MainActor in
      await previous?.value
      return try await body()
    }
    pending = Task { _ = await task.result }
    return try await task.value
  }

  private func updateAudio() {
    let active = entries.values.filter { $0.session?.active == true }
    audio.update(for: active.min {
      ($0.session?.original ?? .distantFuture) < ($1.session?.original ?? .distantFuture)
    })
  }

  private func persist() throws {
    updateAudio()
    UserDefaults.standard.set(try JSONEncoder().encode(entries), forKey: key)
  }

  // AlarmKit only manages alarms registered by this app. If the process
  // stops between native scheduling and committing a revision, remove only
  // staged or retired IDs. Never infer orphanhood from missing local data.
  private var retiring: Set<UUID> {
    get {
      Set((UserDefaults.standard.stringArray(forKey: "daybreak.retiring") ?? [])
        .compactMap { UUID(uuidString: $0) })
    }
    set {
      UserDefaults.standard.set(newValue.map(\.uuidString), forKey: "daybreak.retiring")
    }
  }

  private func cleanup() throws {
    guard !retiring.isEmpty else { return }
    let owned = Set(entries.values.flatMap(\.tokens))
    let obsolete = retiring.subtracting(owned)
    if !obsolete.isEmpty {
      for alarm in try manager.alarms where obsolete.contains(alarm.id) {
        try manager.cancel(id: alarm.id)
      }
    }
    retiring = []
  }

  private func registerBackup(for entry: AlarmEntry, at original: Date) async throws -> FollowUp {
    let followUp = FollowUp(token: UUID(), original: original, fire: original.addingTimeInterval(300))
    retiring.insert(followUp.token)
    let configuration = try entry.rule.configuration(
      for: followUp.token, isBackup: true, fire: followUp.fire)
    _ = try await manager.schedule(id: followUp.token, configuration: configuration)
    return followUp
  }

  /// Snoozing must not open a way around the wake-up task.
  private func requireUnlocked(_ id: String) throws {
    guard let entry = entries[id] else { return }
    let alarms = try manager.alarms
    let alerting = alarms.contains { entry.tokens.contains($0.id) && $0.state == .alerting }
    if alerting || entry.session?.active == true {
      throw AlarmFailure("Finish the ringing alarm before changing it.")
    }
    if entry.snoozed(registered: Set(alarms.map(\.id))) {
      throw AlarmFailure("This alarm is snoozed. Finish it when it rings again before changing it.")
    }
  }

  private func replace(_ rule: AlarmRule) async throws {
    try rule.validate()
    guard manager.authorizationState == .authorized else {
      throw AlarmFailure("Allow Daybreak to schedule alarms in Settings.")
    }
    try requireUnlocked(rule.id)
    var entry = AlarmEntry(rule: rule, primary: UUID())
    let old = entries[rule.id]
    // Register both new alerts before touching a working routine. This also
    // makes an AlarmKit limit failure safe during edits.
    retiring.insert(entry.primary)
    do {
      _ = try await manager.schedule(id: entry.primary, configuration: rule.configuration(for: entry.primary))
      if rule.hasBackup {
        entry.backup = try await registerBackup(for: entry, at: rule.first)
      }
      if let old { retiring.formUnion(old.tokens) }
      entries[rule.id] = entry
      try persist()
    } catch {
      entries[rule.id] = old
      try? cleanup()
      throw error
    }
    try cleanup()
    warning = nil
  }

  private func cancel(_ id: String) throws {
    guard let entry = entries[id] else { return }
    try requireUnlocked(id)
    for alarm in try manager.alarms where entry.tokens.contains(alarm.id) {
      try manager.cancel(id: alarm.id)
    }
    entries.removeValue(forKey: id)
    try persist()
  }

  /// A weekly primary lives in AlarmKit indefinitely. Each backup belongs
  /// to just one firing so finishing today never cancels tomorrow's alarm.
  private func refreshBackup(_ id: String, registered: Set<UUID>) async throws {
    guard var entry = entries[id], entry.rule.hasBackup, entry.rule.repeats,
          registered.contains(entry.primary) else { return }
    if let backup = entry.backup, backup.original <= .now {
      // AlarmKit may remove an alert moments before delivering its intent.
      // Avoid losing the ID of a backup the user just tapped.
      if registered.contains(backup.token) || abs(backup.fire.timeIntervalSinceNow) < 120 { return }
    }
    guard let date = entry.rule.occurrence(from: .now, direction: .forward) else { return }
    if let backup = entry.backup, registered.contains(backup.token), backup.original == date { return }
    let old = entry.backup
    entry.backup = try await registerBackup(for: entry, at: date)
    if let old { retiring.insert(old.token) }
    entries[id] = entry
    try persist()
    try cleanup()
  }

  private func stopAlert(_ token: UUID) throws {
    if try manager.alarms.contains(where: { $0.id == token && $0.state == .alerting }) {
      try manager.stop(id: token)
    }
  }

  private func finish(_ entry: AlarmEntry) async throws {
    guard let session = entry.session else { return }
    var updated = entry
    try stopAlert(session.source)
    if session.source != entry.primary,
       entry.rule.occurrence(from: .now.addingTimeInterval(1), direction: .backward) == session.original {
      try stopAlert(entry.primary)
    }
    let ids = Set(try manager.alarms.map(\.id))
    if let backup = entry.backup, backup.original == session.original {
      if ids.contains(backup.token) { try manager.cancel(id: backup.token) }
      updated.backup = nil
    }
    if let snooze = entry.snooze, snooze.original == session.original {
      if ids.contains(snooze.token) { try manager.cancel(id: snooze.token) }
      updated.snooze = nil
    }
    updated.session = nil
    entries[entry.rule.id] = entry.rule.repeats ? updated : nil
    try persist()
    // The current firing is already complete, regardless of whether a
    // future backup can be re-registered. Report that separately in status.
    do {
      try await refreshBackup(entry.rule.id, registered: ids)
    } catch {
      warning = "Couldn’t rearm the next backup for \(entry.rule.label). Check alarm access."
    }
  }

  private func snooze(_ entry: AlarmEntry) async throws {
    guard var session = entry.session, session.active,
          session.snoozes < entry.rule.snoozeLimit else {
      throw AlarmFailure("No snoozes remain for this alarm.")
    }
    var updated = entry
    let target = Date.now.addingTimeInterval(TimeInterval(entry.rule.snoozeMinutes * 60))
    let backupWillRing = try manager.alarms.contains { alarm in
      guard let backup = entry.backup, alarm.id == backup.token else { return false }
      return backup.original == session.original && backup.fire > .now && backup.fire <= target
    }
    session.snoozes += 1
    session.active = false
    updated.session = session
    if backupWillRing {
      // The opted-in backup is a hard deadline. Never add a second alarm at
      // 07:05 if the existing 07:05 alert will already wake the user.
      updated.snooze = nil
    } else {
      let follow = FollowUp(token: UUID(), original: session.original, fire: target)
      retiring.insert(follow.token)
      let configuration = try entry.rule.configuration(
        for: follow.token, snoozes: session.snoozes, fire: target)
      _ = try await manager.schedule(id: follow.token, configuration: configuration)
      updated.snooze = follow
    }
    try stopAlert(session.source)
    entries[entry.rule.id] = updated
    try persist()
    try cleanup()
  }

  enum Action { case challenge, stop, snooze }

  func handle(_ action: Action, identifier: String) async throws {
    try await serial { [self] in
      guard let token = UUID(uuidString: identifier),
            var entry = entries.values.first(where: { $0.tokens.contains(token) }) else { return }
      let id = entry.rule.id
      // A delayed stop callback for the previous alert must not dismiss a
      // new snooze or a challenge already opened from that same alert.
      if let session = entry.session {
        let current = entry.rule.occurrence(from: .now.addingTimeInterval(1), direction: .backward)
        if token != entry.primary || session.original == current {
          if session.source == token && (!session.active || (action == .stop && session.opened)) {
            return
          }
          if token == entry.primary && session.source != token { return }
        }
      }
      entry.activate(token)
      switch action {
      case .challenge:
        entry.beginChallenge()
        try stopAlert(token)
        entries[id] = entry
        try persist()
      case .snooze:
        try await snooze(entry)
      case .stop:
        if let backup = entry.backup, entry.rule.challenge,
           token != backup.token && backup.original == entry.session?.original {
          // Respect system Stop. Never force-launch Flutter, but if the user
          // opens Daybreak they can still complete before the backup rings.
          entry.session?.silent = true
          entries[id] = entry
          try persist()
        } else {
          try await finish(entry)
        }
      }
      changed?()
    }
  }

  func call(_ method: String, args: [String: Any]) async throws -> Any? {
    try await serial { [self] () async throws -> Any? in
      switch method {
      case "request":
        return try await manager.requestAuthorization() == .authorized
      case "status":
        return try await snapshot()
      case "schedule":
        let data = try JSONSerialization.data(withJSONObject: args)
        try await replace(JSONDecoder().decode(AlarmRule.self, from: data))
      case "cancel":
        if let id = args["id"] as? String { try cancel(id) }
      default:
        guard let id = args["id"] as? String, var entry = entries[id],
              let session = entry.session, session.active,
              session.occurrence == args["occurrence"] as? String else { return nil }
        switch method {
        case "finish":
          try await finish(entry)
        case "snooze":
          try await snooze(entry)
        case "quiet", "silence":
          if method == "quiet" {
            entry.beginChallenge()
          } else if !entry.muteOnce() {
            return nil
          }
          try stopAlert(session.source)
          entries[id] = entry
          try persist()
        default:
          throw AlarmFailure("Unsupported alarm action.")
        }
      }
      return nil
    }
  }

  private func snapshot() async throws -> [String: Any] {
    let authorized = manager.authorizationState == .authorized
    var result: [String: Any] = [
      "authorized": authorized, "notifications": authorized,
      "fullScreen": authorized, "audible": authorized,
    ]
    var scheduled = [String]()
    var revisions = [String: String]()
    var nextTimes = [String: Int64]()
    var active = [(Date, [String: Any])]()
    var snoozed = [String]()
    var problem = warning
    if authorized {
      do {
        try cleanup()
        let ids = Set(try manager.alarms.map(\.id))
        for id in Array(entries.keys) {
          try await refreshBackup(id, registered: ids)
        }
        warning = nil
      } catch {
        problem = "Check your alarms. A backup or previous schedule could not be reconciled."
      }
    }
    let alarms: [Alarm] = authorized ? try manager.alarms : []
    let ids = Set(alarms.map(\.id))
    let foreground = UIApplication.shared.applicationState == .active
    var dirty = false
    for (id, var entry) in entries {
      let tokens = entry.tokens
      if foreground, let alarm = alarms.first(where: { tokens.contains($0.id) && $0.state == .alerting }) {
        if entry.session?.source != alarm.id || entry.session?.active != true ||
           (alarm.id == entry.primary && entry.session?.original != entry.rule.occurrence(
            from: .now.addingTimeInterval(1), direction: .backward)) {
          entry.activate(alarm.id)
          entries[id] = entry
          dirty = true
        }
      }
      if let session = entry.session, session.active {
        var details: [String: Any] = [
          "id": id, "occurrence": session.occurrence, "snoozes": session.snoozes,
          "silent": session.silent, "muteUsed": session.muteUsed ?? false, "travel": session.travel, "backup": session.backup,
        ]
        if let quiet = session.quietUntil {
          details["quietUntil"] = Int64(quiet.timeIntervalSince1970 * 1000)
        }
        active.append((session.original, details))
      }
      if entry.snoozed(registered: ids) { snoozed.append(id) }
      let primaryRegistered = ids.contains(entry.primary)
      if primaryRegistered || (!entry.rule.repeats && !tokens.isDisjoint(with: ids)) {
        scheduled.append(id)
        revisions[id] = entry.rule.revision
      }
      let due = [entry.snooze, entry.backup].compactMap { $0 }
        .filter { ids.contains($0.token) && $0.original <= .now && $0.fire > .now }
        .map(\.fire).min()
      if let due { nextTimes[id] = Int64(due.timeIntervalSince1970 * 1000) }
    }
    if dirty { try persist() } else { updateAudio() }
    result["scheduled"] = scheduled
    result["revisions"] = revisions
    result["nextTimes"] = nextTimes
    result["active"] = active.sorted { $0.0 < $1.0 }.map { $0.1 }
    result["snoozed"] = snoozed
    result["warning"] = problem
    return result
  }
}
