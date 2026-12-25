import Foundation

@main @MainActor
struct SessionTest {
    static func main() {
        do {
            try checkLocalizations()
            try run()
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }

    static func checkLocalizations() throws {
        let url = URL(fileURLWithPath: "build/LumaWake.app", isDirectory: true)
        guard let app = Bundle(url: url), let resources = app.resourceURL,
              app.developmentLocalization == "en" else {
            throw WakeError(message: "Build LumaWake.app before running the checks.")
        }
        let languages: Set<String> = [
            "en", "de", "es", "fr", "it", "pl", "pt", "ru", "tr", "uk", "ja", "ko", "zh-Hans", "zh-Hant"
        ]
        guard Set(app.localizations) == languages else {
            throw WakeError(message: "Unexpected set of bundled localizations.")
        }
        let installerKeys = ["welcomeIntro", "welcomeTitle", "welcomePath", "welcomeSafety"]
        let keys = Set(L10n.allCases.map(\.rawValue) + installerKeys)
        for language in languages.sorted() {
            let table = resources.appendingPathComponent("\(language).lproj/Localizable.strings")
            let data = try Data(contentsOf: table)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            guard let strings = plist as? [String: String], Set(strings.keys) == keys else {
                throw WakeError(message: "Missing or extra translations in \(language).")
            }
            for (key, value) in strings {
                let arguments = ["time", "holdFailed"].contains(key) ? 1 : 0
                guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      value.components(separatedBy: "%@").count == arguments + 1,
                      !value.replacingOccurrences(of: "%@", with: "").contains("%") else {
                    throw WakeError(message: "Incorrect string in \(language) for \(key).")
                }
            }
        }
        print("\(languages.count) localizations OK")
    }

    static func run() throws {
        let session = Session()
        defer { session.stop() }

        func check(_ stage: String, system: Bool, display: Bool) throws {
            let command = Process()
            command.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            command.arguments = ["-g", "assertions"]
            let pipe = Pipe()
            command.standardOutput = pipe
            try command.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            command.waitUntilExit()
            guard command.terminationStatus == 0 else {
                throw WakeError(message: "pmset failed")
            }
            let processID = "pid \(ProcessInfo.processInfo.processIdentifier)("
            let holds = String(decoding: data, as: UTF8.self).split(separator: "\n")
                .filter { $0.contains(processID) }
            guard holds.contains(where: { $0.contains("PreventUserIdleSystemSleep") }) == system,
                  holds.contains(where: { $0.contains("PreventUserIdleDisplaySleep") }) == display else {
                throw WakeError(message: "\(stage) — unexpected sleep assertions")
            }
            print("\(stage) OK")
        }

        session.chooseDuration(15)
        session.selectDisplay(.bright)
        session.toggle()
        RunLoop.main.run(until: Date() + 1.1)
        try check("Keep display awake", system: true, display: true)

        session.selectDisplay(.system)
        RunLoop.main.run(until: Date() + 1.1)
        try check("Use display timer", system: true, display: false)

        session.stop()
        try check("Stop", system: false, display: false)

        session.chooseDuration(0)
        session.toggle()
        try check("Unlimited session", system: true, display: false)
        var replied = false
        session.stopForQuit { replied = true }
        guard replied, session.phase == .idle else { throw WakeError(message: "Quit failed") }
        try check("Quit", system: false, display: false)
    }
}
