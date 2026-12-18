import SwiftUI

/// The Settings row that opens "Alerts to another phone".
struct RemoteAlertsRow: View {
    private var alerter: RemoteAlerter { .shared }

    var body: some View {
        Section {
            NavigationLink {
                RemoteAlertsView()
            } label: {
                LabeledContent("Alerts to another phone",
                               value: alerter.settings.isEnabled ? alerter.settings.service.name : "Off")
            }
        } footer: {
            Text("Off by default. Sends a short text, never audio, to someone else's phone.")
        }
    }
}

/// Set up alerts to another person's phone through ntfy, Telegram or a webhook.
struct RemoteAlertsView: View {
    @Bindable private var alerter = RemoteAlerter.shared

    var body: some View {
        Form {
            Section {
                Toggle("Send alerts", isOn: $alerter.settings.isEnabled)
            } footer: {
                Text("Off by default. Only a short text like “Earshot heard: smoke alarm, at 2:13 AM” is sent, never audio. It goes through the service you pick below.")
            }

            Section("Send with") {
                Picker("Service", selection: $alerter.settings.service) {
                    ForEach(AlertService.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            switch alerter.settings.service {
            case .ntfy: ntfySection
            case .telegram: telegramSection
            case .webhook: webhookSection
            }

            Section {
                Toggle("Alarms", isOn: $alerter.settings.sendAlarms)
                Toggle("Every counted sound", isOn: $alerter.settings.sendTrackedEvents)
                Toggle("Safety sounds", isOn: $alerter.settings.sendSafetySounds)
            } header: {
                Text("What to send")
            } footer: {
                Text("Safety sounds are smoke alarms, glass breaking and sirens, whether or not you count them. The same sound is sent at most every 30 seconds; alarms always go.")
            }

            Section {
                Button {
                    Task { await alerter.sendTest() }
                } label: {
                    HStack {
                        Text("Send test")
                        if alerter.isSendingTest { Spacer(); ProgressView() }
                    }
                }
                .disabled(alerter.isSendingTest)
            } footer: {
                if let status = alerter.status { Text(status) }
            }
        }
        .navigationTitle("Alerts to another phone")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var ntfySection: some View {
        Section {
            TextField("Server", text: $alerter.settings.ntfyServer)
                .textContentType(.URL).keyboardType(.URL)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            HStack {
                TextField("Topic", text: $alerter.settings.ntfyTopic)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Suggest") { alerter.settings.ntfyTopic = Self.randomTopic() }
                    .font(.subheadline.weight(.semibold))
            }
        } header: {
            Text("ntfy")
        } footer: {
            Text("On the other phone, install the free ntfy app and subscribe to the same topic. Anyone who knows the topic can read the alerts, so use a hard-to-guess one, like the suggestion.")
        }
    }

    private var telegramSection: some View {
        Section {
            SecureField("Bot token", text: $alerter.telegramToken)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Chat ID", text: $alerter.settings.telegramChatID)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        } header: {
            Text("Telegram")
        } footer: {
            Text("Make a bot with @BotFather in Telegram and paste its token here. The token is kept in this phone's Keychain. The other person sends the bot a message, then their chat ID can be found with a bot like @userinfobot.")
        }
    }

    private var webhookSection: some View {
        Section {
            TextField("https://", text: $alerter.settings.webhookURL)
                .textContentType(.URL).keyboardType(.URL)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        } header: {
            Text("Webhook")
        } footer: {
            Text("Earshot sends a POST with a small JSON body (event, sound, message, time). Works with Home Assistant webhooks and most automation tools.")
        }
    }

    /// "earshot-k7m2-x9qa-4fzt": long enough that nobody stumbles on it.
    static func randomTopic() -> String {
        let letters = Array("abcdefghijkmnpqrstuvwxyz23456789")
        let groups = (0..<3).map { _ in String((0..<4).map { _ in letters.randomElement()! }) }
        return "earshot-" + groups.joined(separator: "-")
    }
}
