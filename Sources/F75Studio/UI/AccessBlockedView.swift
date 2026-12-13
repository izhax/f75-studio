import SwiftUI

/// Shown when the F75 is plugged in but macOS refuses to let the app read or write it.
/// This almost always means Input Monitoring is off for this build of the app: every
/// rebuild changes the app's signature, and macOS then treats it as a new app.
struct AccessBlockedView: View {
    @EnvironmentObject var keyboard: KeyboardService
    var compact = false

    var body: some View {
        VStack(alignment: compact ? .leading : .center, spacing: 12) {
            if !compact {
                Image(systemName: "lock.shield")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(.orange)
                Text("F75 found, but macOS is blocking access")
                    .font(.title3.weight(.semibold))
            }
            Text("F75 Studio needs Input Monitoring to read and change the keyboard's settings. If F75 Studio is already in the list, remove it with the minus button and add it again. Rebuilding the app makes macOS treat it as a new app. Then quit and reopen F75 Studio.")
                .multilineTextAlignment(compact ? .leading : .center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: compact ? .infinity : 460)
            if let err = keyboard.readError {
                Text(err).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            HStack {
                Button("Open Input Monitoring settings") {
                    _ = CGRequestListenEventAccess()
                    Permissions.openSettings("Privacy_ListenEvent")
                }
                .buttonStyle(.borderedProminent)
                Button("Try again") { keyboard.reload() }
                    .disabled(keyboard.busy)
                Button("Quit and reopen") { relaunch() }
            }
        }
        .padding(compact ? 0 : 40)
        .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity, alignment: compact ? .leading : .center)
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.launchPath = "/bin/sh"
        task.arguments = ["-c", "sleep 1; open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
