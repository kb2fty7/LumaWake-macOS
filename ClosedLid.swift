import Foundation
import Darwin

/// One optional closed-lid session. The app stays unprivileged and never sees a password.
@MainActor
final class ClosedLid {
    var onFailure: ((String) -> Void)?
    private typealias Callback = (Result<Void, Error>) -> Void
    private var process: Process?
    private var marker = ""
    private var readyTimer: Timer?
    private var startCallback: Callback?
    private var stopCallbacks: [Callback] = []
    private var stopping = false

    init() {}

    private func failure(_ text: String) -> Error {
        NSError(domain: "LumaWake.ClosedLid", code: 1,
                userInfo: [NSLocalizedDescriptionKey: text])
    }

    func start(completion: @escaping (Result<Void, Error>) -> Void) {
        guard process == nil else {
            completion(.failure(failure(L10n.lidBusy.text)))
            return
        }
        let token = UUID().uuidString
        marker = "/private/tmp/LumaWake-" + token
        guard mkdir(marker, 0o700) == 0 else {
            completion(.failure(failure(L10n.markerFailed.text)))
            return
        }

        let job = Process()
        let output = Pipe()
        job.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        job.arguments = ["-e", Self.authorize, Self.watcher, String(getpid()), token]
        job.standardInput = FileHandle.nullDevice
        job.standardOutput = output
        job.standardError = output
        job.terminationHandler = { [weak self] finished in
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let message = String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                self?.ended(finished, message: message)
            }
        }

        process = job
        startCallback = completion
        stopping = false
        do {
            try job.run()
        } catch {
            _ = rmdir(marker)
            process = nil
            startCallback = nil
            completion(.failure(failure(L10n.authFailed.text)))
            return
        }

        // The watchdog creates a separate, empty directory ONLY after verifying pmset.
        // Never write privileged output into a user-controlled file.
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.checkReady() }
        }
        readyTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func checkReady() {
        guard !stopping, let callback = startCallback, process?.isRunning == true else { return }
        var info = stat()
        guard lstat(marker + ".ready", &info) == 0, info.st_uid == 0,
              (info.st_mode & S_IFMT) == S_IFDIR else { return }
        readyTimer?.invalidate()
        readyTimer = nil
        startCallback = nil
        callback(.success(()))
    }

    func stop(completion: @escaping (Result<Void, Error>) -> Void) {
        guard let job = process else { completion(.success(())); return }
        stopCallbacks.append(completion)
        guard !stopping else { return }
        stopping = true
        readyTimer?.invalidate()
        readyTimer = nil
        _ = rmdir(marker)
        // Do not kill a running watchdog during its restore step.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak job] in
            guard let self, let job, self.process === job, self.stopping else { return }
            let callbacks = self.stopCallbacks
            self.stopCallbacks.removeAll()
            self.stopping = false
            let error = self.failure(L10n.stopTimeout.text)
            callbacks.forEach { $0(.failure(error)) }
        }
    }

    private func ended(_ job: Process, message: String) {
        guard process === job else { return }
        readyTimer?.invalidate()
        readyTimer = nil
        _ = rmdir(marker)
        let startup = startCallback
        let callbacks = stopCallbacks
        let requestedStop = stopping
        process = nil
        startCallback = nil
        stopCallbacks.removeAll()
        stopping = false

        let reason: String
        let restored = job.terminationStatus == 0 && message == "stopped"
        let restorationWarning = L10n.restoreFailed.text
        switch message {
        case "busy": reason = L10n.sleepBusy.text
        case "unavailable": reason = L10n.sleepUnavailable.text
        case "enable-failed": reason = L10n.enableFailed.text
        case "changed": reason = L10n.sleepChanged.text
        case "restore-failed": reason = restorationWarning
        case "stopped": reason = L10n.lidStopped.text
        default:
            if message.contains("(-128)") || message.contains("(-60006)") {
                reason = L10n.authCancelled.text
            } else if startup != nil && !FileManager.default.fileExists(atPath: marker + ".ready") {
                reason = L10n.lidFailed.text
            } else {
                reason = restorationWarning
            }
        }
        let error = failure(reason)
        if let startup { startup(.failure(error)) }
        if requestedStop {
            let untouched = startup != nil && ["busy", "unavailable", "enable-failed"].contains(message)
            callbacks.forEach { $0((restored || untouched) ? .success(()) : .failure(error)) }
        } else if startup == nil {
            onFailure?(reason)
        }
    }

    // AppleScript quotes every argument. Only a fixed script, a PID and a UUID cross
    // the privilege boundary. No executable or config from the user's home is loaded.
    private static let authorize = #"""
    on run argv
        set cmd to "exec /bin/bash -p -c " & quoted form of (item 1 of argv) & " LumaWake " & quoted form of (item 2 of argv) & " " & quoted form of (item 3 of argv)
        with timeout of 2147483 seconds
            return do shell script cmd with administrator privileges
        end timeout
    end run
    """#

    private static let watcher = #"""
    PATH=/usr/bin:/bin:/usr/sbin:/sbin
    export PATH
    umask 077
    parent=$1
    marker=/private/tmp/LumaWake-$2
    owned=0
    ready=0
    result=stopped
    active() { [[ -d "$marker" ]] && kill -0 "$parent" 2>/dev/null; }
    current() { /usr/bin/pmset -g | /usr/bin/awk '$1 == "SleepDisabled" {print $2; exit}'; }
    finish() {
        trap - EXIT
        trap '' INT TERM HUP
        if ((owned)); then
            for attempt in 1 2 3; do
                /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1
                [[ "$(current)" == 0 ]] && break
                /bin/sleep 0.25
            done
            [[ "$(current)" == 0 ]] || result=restore-failed
        fi
        if ((ready)); then /bin/rmdir "$marker.ready" 2>/dev/null; fi
        printf '%s\n' "$result"
        exit 0
    }
    trap finish EXIT
    trap 'exit 0' INT HUP TERM
    active || exit 0
    # Serialise check/set/restore across app instances, including different users.
    exec 9>>/private/var/run/lumawake-closed-lid.lock
    /usr/bin/lockf -s -t 0 9 || { result=busy; exit 0; }
    case "$(current)" in
        0) ;;
        1) result=busy; exit 0 ;;
        *) result=unavailable; exit 0 ;;
    esac
    active || exit 0
    owned=1
    /usr/bin/pmset -a disablesleep 1 >/dev/null 2>&1 || { result=enable-failed; exit 0; }
    [[ "$(current)" == 1 ]] || { result=enable-failed; exit 0; }
    active || exit 0
    /bin/mkdir "$marker.ready" 2>/dev/null || { result=enable-failed; exit 0; }
    ready=1
    ticks=0
    while active; do
        /bin/sleep 1
        if ((++ticks % 10 == 0)) && [[ "$(current)" != 1 ]]; then
            result=changed
            break
        fi
    done
    """#
}
