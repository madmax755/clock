import ActivityKit
import AlarmKit
import SwiftUI
import WidgetKit

@main
struct DaybreakCountdown: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: AlarmAttributes<DaybreakMetadata>.self) { context in
      HStack(spacing: 16) {
        Image(systemName: symbol(context)).font(.title).foregroundStyle(context.attributes.tintColor)
        VStack(alignment: .leading) {
          Text(context.attributes.metadata?.label ?? "Daybreak").font(.headline).lineLimit(1)
          Text(context.attributes.metadata?.snoozed == true ? "Snoozing" : "Quick nap")
            .font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 8)
        time(context.state).font(.system(.largeTitle, design: .rounded, weight: .medium))
          .frame(maxWidth: 160, alignment: .trailing)
      }
      .padding()
      .foregroundStyle(.white)
      .activityBackgroundTint(Color(red: 0.075, green: 0.078, blue: 0.13))
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(context.attributes.metadata?.label ?? "Daybreak", systemImage: symbol(context))
            .lineLimit(1)
        }
        DynamicIslandExpandedRegion(.trailing) {
          time(context.state).font(.title2).frame(maxWidth: 125)
        }
      } compactLeading: {
        Image(systemName: symbol(context)).foregroundStyle(context.attributes.tintColor)
      } compactTrailing: {
        time(context.state).frame(maxWidth: 58)
      } minimal: {
        Image(systemName: symbol(context)).foregroundStyle(context.attributes.tintColor)
      }
      .keylineTint(context.attributes.tintColor)
    }
  }

  private func symbol(_ context: ActivityViewContext<AlarmAttributes<DaybreakMetadata>>) -> String {
    context.attributes.metadata?.snoozed == true ? "zzz" : "moon.stars.fill"
  }

  @ViewBuilder private func time(_ state: AlarmPresentationState) -> some View {
    if case let .countdown(value) = state.mode {
      let end = value.fireDate
      Text(timerInterval: min(.now, end)...end, countsDown: true)
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    } else {
      Image(systemName: "alarm.fill")
    }
  }
}
