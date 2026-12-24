import ActivityKit
import SwiftUI
import WidgetKit

@main
struct CaseWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CaseAttributes.self) { context in
            HStack {
                VStack(alignment: .leading) {
                    Label("Case \(context.state.number)", systemImage: "waveform.path.ecg")
                        .font(.headline)
                    Text("Started \(context.state.start, style: .time)")
                        .font(.subheadline)
                }
                Spacer()
                Text(context.state.start, style: .timer)
                    .font(.title.bold().monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.mint)
            }
            .padding()
            .foregroundStyle(.white)
            .activityBackgroundTint(Color(red: 0.04, green: 0.16, blue: 0.23))
            .widgetURL(URL(string: "anespaylab://case"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Case \(context.state.number)", systemImage: "waveform.path.ecg")
                        .foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.start, style: .timer)
                        .font(.headline.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Started \(context.state.start, style: .time)")
                        .font(.subheadline)
                }
            } compactLeading: {
                Text("Case \(context.state.number)").font(.caption.bold()).foregroundStyle(.mint)
            } compactTrailing: {
                Text(context.state.start, style: .timer)
                    .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 67)
            } minimal: {
                Image(systemName: "waveform.path.ecg").foregroundStyle(.mint)
            }
            .widgetURL(URL(string: "anespaylab://case"))
        }
    }
}
