import AlarmKit

// Both targets need the same metadata for AlarmKit to identify the activity.
struct DaybreakMetadata: AlarmMetadata {
  let label: String
  let snoozed: Bool
}
