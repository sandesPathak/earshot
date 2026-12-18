import ActivityKit
import SwiftUI
import WidgetKit

@main
struct EarshotWidgetBundle: WidgetBundle {
    var body: some Widget {
        EarshotLiveActivity()
        EarshotStatusWidget()
        EarshotControl()
    }
}

typealias Heard = ListenActivityAttributes.Heard
typealias Item = ListenActivityAttributes.Item
typealias State = ListenActivityAttributes.ContentState

/// Lock screen and Dynamic Island: what's happening around you, then what happened recently.
struct EarshotLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListenActivityAttributes.self) { context in
            Group {
                if let alarm = context.state.alarm {
                    AlarmBanner(alarm: alarm, cooker: context.state.cooker)
                        .activityBackgroundTint(Color(hex: alarm.tint))
                } else if let summary = context.state.summary {
                    SummaryCard(summary: summary)
                } else if let start = context.state.waitingUntil {
                    WaitingCard(start: start, end: context.state.endsAt)
                } else if context.isStale {
                    StaleCard(state: context.state)
                } else {
                    LockScreen(state: context.state)
                }
            }
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let state = context.state
            let lead = state.now.first
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    icon(leadSymbol(state), lead?.tint ?? 0x34C759, size: 44).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let counter = state.items.first(where: { $0.target != nil }) {
                        CounterRing(item: counter, size: 44).padding(.trailing, 4)
                    } else if state.alarm == nil, state.summary == nil, let lead, lead.sure > 0 {
                        VStack(spacing: 0) {
                            Text("\(lead.sure)%").font(.system(size: 24, weight: .bold, design: .rounded))
                            Text("sure").font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(.trailing, 6)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.isStale ? "Not updating" : islandTitle(state)).font(.headline)
                        Text(context.isStale ? "Open Earshot. It may have stopped listening." : islandDetail(state))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if state.alarm != nil {
                        HStack {
                            Button(intent: StopAlarmIntent()) {
                                Text("Stop alarm").font(.headline).frame(maxWidth: .infinity)
                            }
                            .tint(.red)
                            if let minutes = state.cooker?.timerMinutes, minutes > 0 { CookerTimerButton(minutes: minutes) }
                        }
                    } else if let cooker = state.cooker, state.summary == nil {
                        CookerStrip(info: cooker)
                    } else if state.summary == nil, state.waitingUntil == nil {
                        VStack(alignment: .leading, spacing: 6) {
                            if state.now.count > 1 { AlsoLine(others: Array(state.now.dropFirst())) }
                            RecentLine(recent: state.recent)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: leadSymbol(state))
                    .foregroundStyle(Color(hex: state.alarm?.tint ?? lead?.tint ?? 0x34C759))
            } compactTrailing: {
                if state.alarm == nil, let start = state.cooker?.timerStartedAt, let end = state.cooker?.timerEndsAt {
                    CookerCountdown(start: start, end: end)
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange).frame(maxWidth: 52)
                } else {
                HStack(spacing: 3) {
                    Text(compactText(state)).lineLimit(1)
                    if state.alarm == nil, state.summary == nil, let sure = lead?.sure, sure > 0 {
                        Text("\(sure)%").foregroundStyle(.secondary).fixedSize()
                    }
                }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: 96)
                }
            } minimal: {
                Image(systemName: leadSymbol(state))
                    .foregroundStyle(Color(hex: state.alarm?.tint ?? lead?.tint ?? 0x34C759))
            }
            .keylineTint(Color(hex: lead?.tint ?? 0x34C759))
        }
    }

    private func leadSymbol(_ state: State) -> String {
        if let alarm = state.alarm { return alarm.symbol }
        if state.summary != nil { return "checkmark.circle.fill" }
        if state.waitingUntil != nil { return "clock.fill" }
        return state.now.first?.symbol ?? "ear"
    }

    private func islandTitle(_ state: State) -> String {
        if let alarm = state.alarm { return state.cooker?.alarmTitle ?? alarm.name }
        if state.summary != nil { return "Finished listening" }
        if let start = state.waitingUntil { return "Starts at \(start.formatted(date: .omitted, time: .shortened))" }
        return state.now.first?.name ?? "Quiet around you"
    }

    private func islandDetail(_ state: State) -> String {
        if let alarm = state.alarm { return state.cooker?.alarmDetail ?? countLine(alarm) }
        if let summary = state.summary { return summary.headline }
        if state.waitingUntil != nil, let end = state.endsAt {
            return "Listens until \(end.formatted(date: .omitted, time: .shortened))"
        }
        guard let lead = state.now.first else { return "Listening for anything new" }
        return leadLine(lead)
    }

    private func compactText(_ state: State) -> String {
        if state.summary != nil { return "Done" }
        if let start = state.waitingUntil { return start.formatted(date: .omitted, time: .shortened) }
        if let alarm = state.alarm { return alarm.target.map { "\(alarm.count)/\($0)" } ?? "\(alarm.count)" }
        if let lead = state.now.first { return lead.name }
        if let counter = state.items.first(where: { $0.target != nil }) {
            return "\(counter.count)/\(counter.target!)"
        }
        return "Quiet"
    }
}

/// "Engine idling, 84% sure, phone speaker"
private func leadLine(_ heard: Heard) -> String {
    let line = [heard.sureLine, heard.detail].filter { !$0.isEmpty }.joined(separator: ", ")
    return line.isEmpty ? "Happening now" : line
}

private func countLine(_ item: Item) -> String {
    if let target = item.target { return "\(item.count) of \(target) \(item.unit)" }
    return item.count == 0 ? "Not heard yet" : "\(item.count) \(item.unit)"
}

private func icon(_ symbol: String, _ tint: UInt32, size: CGFloat) -> some View {
    SoundIcon(symbol: symbol, tint: tint, size: size)
}

private struct LockScreen: View {
    let state: State

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: 0x34C759)).frame(width: 7, height: 7)
                Text("Earshot").font(.caption.weight(.semibold))
                HeartbeatLabel(state: state)
                Spacer()
                if let end = state.endsAt {
                    Text("Until \(end.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                } else {
                    Text(timerInterval: state.startedAt...Date.distantFuture, countsDown: false)
                        .font(.caption.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(width: 64, alignment: .trailing)
                }
            }
            .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                if let lead = state.now.first {
                    icon(lead.symbol, lead.tint, size: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(lead.name).font(.title3.weight(.bold)).lineLimit(1)
                        Text(leadLine(lead))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else {
                    icon("moon.zzz.fill", 0x8E8E93, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quiet around you").font(.title3.weight(.bold))
                        Text("Listening for anything new").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let counter = state.items.first(where: { $0.target != nil }) {
                    CounterRing(item: counter, size: 46)
                }
            }

            if let cooker = state.cooker {
                CookerStrip(info: cooker)
            } else {
            if state.now.count > 1 { AlsoLine(others: Array(state.now.dropFirst())) }
            if !state.recent.isEmpty { RecentLine(recent: state.recent) }
            }
        }
        .padding(16)
    }
}

/// "Also  🗨 Someone talking 72%   📺 TV 41%": other sounds in the room right now.
private struct AlsoLine: View {
    let others: [Heard]

    var body: some View {
        HStack(spacing: 12) {
            Text("Also").foregroundStyle(.secondary)
            ForEach(others.prefix(2), id: \.self) { heard in
                HStack(spacing: 4) {
                    Image(systemName: heard.symbol).foregroundStyle(Color(hex: heard.tint))
                    Text(heard.name).lineLimit(1)
                    if heard.sure > 0 { Text("\(heard.sure)%").foregroundStyle(.secondary) }
                }
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
    }
}

/// "Earlier  🐕 Dog barking ×3 12:03   🔔 Doorbell 11:58"
private struct RecentLine: View {
    let recent: [Heard]

    var body: some View {
        HStack(spacing: 12) {
            Text("Earlier").foregroundStyle(.secondary)
            if recent.isEmpty {
                Text("Nothing yet").foregroundStyle(.secondary)
            }
            ForEach(recent.prefix(2), id: \.self) { heard in
                HStack(spacing: 4) {
                    Image(systemName: heard.symbol).foregroundStyle(Color(hex: heard.tint))
                    Text(heard.name).lineLimit(1)
                    Text(heard.at, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
    }
}

private struct CounterRing: View {
    let item: Item
    let size: CGFloat

    var body: some View {
        ZStack {
            CountRing(count: item.count, target: item.target ?? 1, tint: Color(hex: item.tint), lineWidth: 4.5)
            Image(systemName: item.symbol)
                .font(.system(size: size * 0.3, weight: .semibold))
                .foregroundStyle(Color(hex: item.tint))
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottom) {
            Text("\(item.count)/\(item.target ?? 0)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .offset(y: 12)
        }
        .padding(.bottom, 8)
    }
}

private struct AlarmBanner: View {
    let alarm: Item
    var cooker: CookerActivityInfo?

    var body: some View {
        VStack(spacing: 10) {
        HStack(spacing: 14) {
            Image(systemName: alarm.symbol).font(.title.weight(.bold))
            VStack(alignment: .leading, spacing: 2) {
                Text(cooker?.alarmTitle ?? alarm.name).font(.title3.weight(.bold))
                Text(cooker?.alarmDetail ?? countLine(alarm)).font(.subheadline.weight(.medium)).opacity(0.9)
            }
            Spacer()
            Button(intent: StopAlarmIntent()) {
                Text("Stop alarm").font(.subheadline.weight(.bold))
            }
            .tint(.white)
        }
            if let minutes = cooker?.timerMinutes, minutes > 0 { CookerTimerButton(minutes: minutes) }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}


/// A scheduled session that hasn't started: when it starts and stops.
private struct WaitingCard: View {
    let start: Date
    let end: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle().fill(Color.orange).frame(width: 7, height: 7)
                Text("Earshot").font(.caption.weight(.semibold))
                Spacer()
                Text("Scheduled").font(.caption)
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                icon("clock.fill", 0x007AFF, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Starts at \(start.formatted(date: .omitted, time: .shortened))").font(.title3.weight(.bold))
                    if let end {
                        Text("Listens until \(end.formatted(date: .omitted, time: .shortened)), then sums up what it heard")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
    }
}

/// Left on the lock screen after listening stops.
private struct SummaryCard: View {
    let summary: ListenActivityAttributes.Wrap

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x34C759))
                Text("Earshot summary").font(.caption.weight(.semibold))
                Spacer()
                Text(summary.span).font(.caption).lineLimit(1)
            }
            .foregroundStyle(.secondary)
            if summary.top.isEmpty {
                Text(summary.headline).font(.headline)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(summary.top, id: \.self) { heard in
                        VStack(alignment: .leading, spacing: 6) {
                            icon(heard.symbol, heard.tint, size: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(heard.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(heard.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
    }
}
