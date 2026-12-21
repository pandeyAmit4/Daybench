import SwiftUI

/// Top-bar bell: shows whether Daybench may notify you and fixes it in one click.
struct NotificationBell: View {
    @State private var tools = ToolsStore.shared

    var body: some View {
        let on = tools.notificationsAllowed == true
        Button { tools.enableNotifications() } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: on ? "bell" : "bell.slash").frame(width: 18, height: 18)
                Circle().fill(on ? Category.connect.color : Category.social.color)
                    .frame(width: 7, height: 7)
                    .offset(x: 4, y: -3)
            }
        }
        .softButton()
        .help(on ? "Notifications are on. Click to send a test." : "Allow notifications from Daybench")
    }
}

/// A full-width row with status and the right action for the current state.
struct NotificationStatusRow: View {
    @State private var tools = ToolsStore.shared
    var body: some View {
        let state = tools.notificationsAllowed
        HStack(spacing: 10) {
            Image(systemName: state == true ? "bell.badge" : "bell.slash")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(state == true ? Category.connect.color : Category.social.color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(state == true ? "Notifications are on" : "Notifications are off")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.c)
                Text(state == true ? "Limits, breaks, focus and shield alerts will appear."
                                   : (state == false ? "macOS is blocking Daybench's alerts. The button opens Daybench's settings page."
                                                     : "Daybench hasn't asked yet. The button shows the macOS prompt."))
                    .font(.system(size: 11)).foregroundStyle(Ink.o(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if state == true {
                Button("Send test") { tools.sendTestNotification() }.softButton(compact: true)
            } else {
                Button("Allow notifications") { tools.enableNotifications() }.accentButton(compact: true)
            }
        }
    }
}
