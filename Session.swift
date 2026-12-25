import AppKit
import SwiftUI
import IOKit
import IOKit.pwr_mgt

enum DisplayMode: Int, CaseIterable {
    case bright, dark, system
    var title: String { [L10n.bright, .dark, .system][rawValue].text }
    var icon: String { ["sun.max", "moon", "timer"][rawValue] }
    var hint: String {
        switch self {
        case .bright: return L10n.brightHint.text
        case .dark: return L10n.darkHint.text
        case .system: return L10n.systemHint.text
        }
    }
}
enum Phase { case idle, starting, active, paused, stopping }
struct WakeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class PowerHold {
    private var systemID: IOPMAssertionID = 0
    private var displayID: IOPMAssertionID = 0
    private func acquire(_ type: CFString, _ name: String) throws -> IOPMAssertionID {
        var id: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name as CFString, &id)
        guard status == kIOReturnSuccess else { throw WakeError(message: L10n.holdFailed.format(String(status))) }
        return id
    }
    private func release(_ id: inout IOPMAssertionID) {
        if id != 0 { IOPMAssertionRelease(id); id = 0 }
    }
    func start(keepDisplay: Bool) throws {
        if systemID == 0 {
            systemID = try acquire(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, "LumaWake session")
        }
        try setDisplay(keepDisplay)
    }
    func setDisplay(_ bright: Bool) throws {
        if bright && displayID == 0 {
            displayID = try acquire(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, "LumaWake display")
        } else if !bright { release(&displayID) }
    }
    func stop() { release(&displayID); release(&systemID) }
    deinit { stop() }
    static func closed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString,
                     kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
    }
}

@MainActor final class Session: ObservableObject {
    @Published private(set) var phase: Phase = .idle
    @Published var closedAllowed = false
    @Published private(set) var display: DisplayMode = .system
    @Published var duration = 0
    @Published var message: String?
    @Published private(set) var seconds = 0
    @Published private(set) var finished = false
    let options = [
        (0, L10n.unlimited.text), (15, L10n.minutes15.text), (30, L10n.minutes30.text),
        (60, L10n.hours1.text), (120, L10n.hours2.text), (240, L10n.hours4.text),
        (480, L10n.hours8.text)
    ]
    var durationTitle: String { options.first(where: { $0.0 == duration })?.1 ?? L10n.unlimited.text }
    var isBusy: Bool { phase == .starting || phase == .stopping }
    var running: Bool { phase == .active || phase == .paused }
    var clock: String {
        let t = duration == 0 || finished ? seconds : max(0,duration*60 - seconds)
        return String(format:"%02d:%02d:%02d", t/3600, t/60 % 60, t%60)
    }
    var status: String {
        switch phase {
        case .idle: return finished ? L10n.elapsed.text : L10n.ready.text
        case .starting: return L10n.starting.text
        case .active: return duration == 0 ? L10n.awake.text : L10n.remaining.text
        case .paused: return L10n.paused.text
        case .stopping: return L10n.stopping.text
        }
    }
    private let guardLid = ClosedLid()
    private let hold = PowerHold()
    private var startTime = Date()
    private var ticker: Timer?
    private var activity: NSObjectProtocol?
    private var darkRequest: DispatchWorkItem?
    private var quitReply: (() -> Void)?
    var onChange: (() -> Void)?
    init() {
        guardLid.onFailure = { [weak self] text in
            guard let self = self, self.phase != .idle else { return }
            self.message = text
            if self.phase != .stopping { self.stop() }
        }
    }
    func chooseDuration(_ minutes: Int) {
        guard phase == .idle else { return }
        duration = minutes; seconds = 0; finished = false
    }
    func selectDisplay(_ value: DisplayMode) {
        guard !isBusy else { return }
        message = nil
        darkRequest?.cancel()
        if phase == .active {
            do { try hold.setDisplay(value == .bright) }
            catch { message = error.localizedDescription; return }
        }
        display = value
        if value == .dark && phase == .active { scheduleDark() }
    }
    private func scheduleDark() {
        darkRequest?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.phase == .active, self.display == .dark else { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["displaysleepnow"]
            p.terminationHandler = { [weak self] child in
                if child.terminationStatus != 0 {
                    DispatchQueue.main.async { [weak self] in
                        if self?.running == true { self?.message = L10n.displayFailed.text }
                    }
                }
            }
            self.display = .system
            do { try p.run() } catch { self.message = L10n.displayFailed.text }
        }
        darkRequest = item
        DispatchQueue.main.asyncAfter(deadline:.now()+0.65, execute:item)
    }
    func toggle() {
        if running { stop(); return }
        guard phase == .idle else { return }
        message = nil; finished = false; seconds = 0
        phase = .starting
        if closedAllowed {
            guardLid.start { [weak self] result in
                guard let self = self, self.phase == .starting else { return }
                switch result {
                case .success: self.begin()
                case .failure(let error):
                    self.message = error.localizedDescription
                    self.phase = .idle; self.finishQuit()
                }
            }
        } else { begin() }
    }
    private func begin() {
        do { try hold.start(keepDisplay: display == .bright) }
        catch { message = error.localizedDescription; stop(); return }
        activity = ProcessInfo.processInfo.beginActivity(options:[.userInitiatedAllowingIdleSystemSleep],reason:"LumaWake")
        phase = .active; startTime = Date()
        let timer = Timer(timeInterval:1, repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        ticker = timer
        RunLoop.main.add(timer, forMode:.common)
        tick()
        if display == .dark && phase == .active { scheduleDark() }
        onChange?()
    }
    func tick() {
        guard running else { return }
        seconds = max(0,Int(Date().timeIntervalSince(startTime)))
        if duration > 0 && seconds >= duration*60 { stop(); return }
        if !closedAllowed {
            if PowerHold.closed() {
                if phase == .active {
                    hold.stop(); darkRequest?.cancel()
                    if display == .dark { display = .system }
                    phase = .paused; onChange?()
                }
            } else if phase == .paused {
                do { try hold.start(keepDisplay: display == .bright) }
                catch { message = error.localizedDescription; stop(); return }
                phase = .active
                if display == .dark { scheduleDark() }
                onChange?()
            }
        }
    }
    func stop() {
        guard phase != .idle && phase != .stopping else { return }
        if running { seconds = max(0,Int(Date().timeIntervalSince(startTime))) }
        phase = .stopping
        darkRequest?.cancel(); darkRequest = nil
        ticker?.invalidate(); ticker = nil
        hold.stop()
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
        let finish: (Result<Void,Error>) -> Void = { [weak self] result in
            guard let self = self else { return }
            if case .failure(let error) = result { self.message = error.localizedDescription }
            self.finished = true; self.phase = .idle
            self.onChange?(); self.finishQuit()
        }
        if closedAllowed { guardLid.stop(completion:finish) }
        else { finish(.success(())) }
    }
    func stopForQuit(_ reply: @escaping () -> Void) {
        quitReply = reply
        if phase == .idle { finishQuit() } else if phase != .stopping { stop() }
    }
    private func finishQuit() {
        guard let reply = quitReply else { return }
        quitReply = nil; reply()
    }
}
