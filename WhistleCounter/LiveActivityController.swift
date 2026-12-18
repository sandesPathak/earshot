import ActivityKit
import Foundation

/// Keeps the lock screen / Dynamic Island in step with the app.
@MainActor
final class LiveActivityController {
    private var activity: Activity<ListenActivityAttributes>?

    func start(_ state: ListenActivityAttributes.ContentState) {
        endAll()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: ListenActivityAttributes(),
                                         content: ActivityContent(state: state, staleDate: state.staleDate()))
    }

    /// Updates the card already showing, or puts one up. iOS only lets an app put up a new
    /// card while it's open, so a scheduled session reuses the "waiting" card when it starts.
    func show(_ state: ListenActivityAttributes.ContentState) {
        if activity == nil { start(state) } else { update(state) }
    }

    /// Ends with a final card (the summary) that stays on the lock screen for a few hours.
    func end(showing state: ListenActivityAttributes.ContentState) {
        guard let activity else { return endAll() }
        self.activity = nil
        let content = ActivityContent(state: state, staleDate: nil)
        Task { await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(4 * 3600))) }
    }

    /// `alert` lights up the screen and plays a sound, used when an alarm goes off.
    func update(_ state: ListenActivityAttributes.ContentState, alert: String? = nil) {
        guard let activity else { return }
        let content = ActivityContent(state: state, staleDate: state.staleDate())
        let config = alert.map {
            AlertConfiguration(title: "Earshot", body: LocalizedStringResource(stringLiteral: $0), sound: .default)
        }
        Task { await activity.update(content, alertConfiguration: config) }
    }

    func endAll() {
        activity = nil
        for running in Activity<ListenActivityAttributes>.activities {
            Task { await running.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
