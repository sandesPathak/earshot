import SwiftUI
import WidgetKit

/// Control Center, lock screen and Action button control: opens Earshot and starts listening.
struct EarshotControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "EarshotStartListening") {
            ControlWidgetButton(action: StartListeningControlIntent()) {
                Label("Earshot", systemImage: "ear")
            }
        }
        .displayName("Earshot")
        .description("Opens Earshot and starts listening.")
    }
}
