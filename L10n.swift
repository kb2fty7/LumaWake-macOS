import Foundation

enum L10n: String, CaseIterable {
    case menuAbout, menuHide, menuQuit, menuWindow, menuMinimize, menuClose, menuOpen
    case menuSleepDisplay, stop, start, ok, about
    case mode, openLid, always, openHint, alwaysHint, display, bright, dark, system
    case brightHint, darkHint, systemHint, time, duration, unlimited
    case minutes15, minutes30, hours1, hours2, hours4, hours8
    case elapsed, ready, starting, awake, remaining, paused, stopping
    case holdFailed, displayFailed, lidBusy, markerFailed, authFailed, stopTimeout
    case restoreFailed, sleepBusy, sleepUnavailable, enableFailed, sleepChanged
    case lidStopped, authCancelled, lidFailed

    var text: String {
        Bundle.main.localizedString(forKey: rawValue, value: nil, table: nil)
    }

    func format(_ argument: String) -> String {
        String(format: text, argument)
    }
}
