import AppKit
import Common
import PrivateApi

/// macOS doesn't notify about every closed window. E.g. on macOS 27, kAXUIElementDestroyedNotification isn't delivered for
/// regular apps. Without a notification, the closed window occupies its space until some unrelated event happens.
///
/// That's why we additionally watch for the windows that disappear from the screen. It's up to the refresh session to decide
/// whether the disappeared windows are closed
@MainActor func initDisappearedWindowsObserver() {
    Task.startUnstructured { @MainActor in
        var state = DisappearedWindows()
        while true {
            try await Task.sleep(for: .milliseconds(250))
            if !TrayMenuModel.shared.isEnabled { continue }
            let onScreen = await getOnScreenWindowIds()
            let known = MacWindow.allWindows.compactMap { $0.macApp.nativeWindowId(of: $0.windowId) }.toSet()
            if state.update(known: known, onScreen: onScreen) {
                scheduleCancellableCompleteRefreshSession(.windowDisappeared)
            }
        }
    }
}

struct DisappearedWindows {
    private var prevOnScreen: Set<UInt32> = []
    /// Window id to the number of updates since the window disappeared
    private var disappeared: [UInt32: Int] = [:]

    /// - Returns: true if it's time to check whether the disappeared windows are closed
    mutating func update(known: Set<UInt32>, onScreen: Set<UInt32>) -> Bool {
        disappeared = disappeared
            .filter { known.contains($0.key) && !onScreen.contains($0.key) }
            .mapValues { $0 + 1 }
        for id in prevOnScreen where known.contains(id) && !onScreen.contains(id) {
            disappeared[id] = 0
        }
        prevOnScreen = onScreen
        // The first check might be too early if the app is slow. But don't retry forever because the window
        // might be alive (e.g. it's minimized, or it's on another macOS Space)
        let result = disappeared.values.contains { [0, 1, 3, 7].contains($0) }
        disappeared = disappeared.filter { $0.value < 7 }
        return result
    }
}

@concurrent private func getOnScreenWindowIds() async -> Set<UInt32> {
    var buffer = [UInt32](repeating: 0, count: 1024)
    let count = unsafe PrivateApi.getOnScreenWindowIds(&buffer, buffer.count)
    return buffer.prefix(count).toSet()
}
