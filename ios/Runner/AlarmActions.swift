import AppIntents
import Foundation

// LiveActivityIntent actions run in the app process, even if the Flutter engine
// hasn't attached yet. The store persists the result before notifying Dart.
struct ChallengeIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Start challenge"
  static var openAppWhenRun = true
  static var isDiscoverable = false

  @Parameter(title: "Alarm") var identifier: String

  init() { identifier = "" }
  init(token: UUID) { identifier = token.uuidString }

  func perform() async throws -> some IntentResult {
    try await AlarmStore.shared.handle(.challenge, identifier: identifier)
    return .result()
  }
}

struct SnoozeIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Snooze"
  static var isDiscoverable = false

  @Parameter(title: "Alarm") var identifier: String

  init() { identifier = "" }
  init(token: UUID) { identifier = token.uuidString }

  func perform() async throws -> some IntentResult {
    try await AlarmStore.shared.handle(.snooze, identifier: identifier)
    return .result()
  }
}

struct AlarmStoppedIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Stop"
  static var isDiscoverable = false

  @Parameter(title: "Alarm") var identifier: String

  init() { identifier = "" }
  init(token: UUID) { identifier = token.uuidString }

  func perform() async throws -> some IntentResult {
    try await AlarmStore.shared.handle(.stop, identifier: identifier)
    return .result()
  }
}
