import AppKit
import CoreAudio

// Read Core Audio's input-usage flags. No capture session, tap or audio buffers.
enum MicrophoneActivity {
    private static func ids(_ selector: AudioObjectPropertySelector) -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        let stride = MemoryLayout<AudioObjectID>.stride
        guard size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return nil }
        return Array(list.prefix(Int(size) / stride))
    }

    private static func read(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    @MainActor
    static func currentUser() -> String? {
        if #available(macOS 14.2, *), let processes = ids(kAudioHardwarePropertyProcessObjectList) {
            var apps = Set<String>()
            for process in processes where read(process, kAudioProcessPropertyIsRunningInput) == 1 {
                guard let pid = read(process, kAudioProcessPropertyPID), pid > 0, pid <= UInt32(Int32.max) else { continue }
                let id = pid_t(bitPattern: pid)
                let app = NSRunningApplication(processIdentifier: id)
                var buffer = [CChar](repeating: 0, count: 256)
                let count = proc_name(id, &buffer, UInt32(buffer.count))
                let processName = count > 0 ? String(decoding: buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : ""
                let name = app?.localizedName ?? processName
                guard isClient(name: name, identifier: app?.bundleIdentifier ?? processName) else { continue }
                apps.insert(name)
            }
            return apps.isEmpty ? nil : apps.sorted().joined(separator: ", ")
        }
        return nil
    }

    static func isClient(name: String, identifier: String) -> Bool {
        let invisible: Set<Unicode.Scalar> = [
            "\u{200B}", "\u{200C}", "\u{200D}", "\u{200E}", "\u{200F}",
            "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}",
            "\u{2060}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}",
            "\u{FEFF}"
        ]
        let cleanedName = String(name.unicodeScalars.filter { !invisible.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty else { return false }
        guard identifier != "com.dev.NotchIsland",
              cleanedName != "NotchIsland",
              cleanedName != "Dynamic Pill" else {
            return false
        }
        let source = (cleanedName + " " + identifier).lowercased()
        let excluded = [
            "corespeech", "siri", "voicetrigger", "assistantd",
            "coreaudiod", "audiomxd", "speechrecognitiond", "soundanalysisd",
            "mediaremoteuiservice", "controlcenter", "windowserver", "replayd",
            "callservicesd", "telephonyutilities", "bluetoothd", "universalaccess",
            "audioaccessory", "loginwindow"
        ]
        return !excluded.contains(where: source.contains)
    }
}

// Output flags are independent of microphone activity. No audio capture or
// browser history is needed to discover an additional playing application.
extension MicrophoneActivity {
    private static let responsiblePID: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                                 "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    @MainActor static func musicOutputs(_ bundle: String) -> [AudioObjectID] {
        guard #available(macOS 14.2, *), [PlaybackDeck.music, PlaybackDeck.spotify].contains(bundle),
              let processes = ids(kAudioHardwarePropertyProcessObjectList) else { return [] }
        let players = NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
        return processes.filter { process in
            guard read(process, kAudioProcessPropertyIsRunningOutput) == 1,
                  let pid = read(process, kAudioProcessPropertyPID), pid > 0 else { return false }
            let client = pid_t(bitPattern: pid)
            return players.contains { $0.processIdentifier == client || responsiblePID?(client) == $0.processIdentifier }
        }.sorted()
    }

    @MainActor static func playbackApps() -> [String: NSRunningApplication]? {
        guard #available(macOS 14.2, *),
              let processes = ids(kAudioHardwarePropertyProcessObjectList) else { return nil }
        var result: [String: NSRunningApplication] = [:]
        // Resolving activationPolicy for every running app incurs a separate
        // Launch Services query per process. Only inspect actual output owners.
        var resolved = Set<UInt32>()
        for process in processes where read(process, kAudioProcessPropertyIsRunningOutput) == 1 {
            guard let pid = read(process, kAudioProcessPropertyPID), pid > 0, pid <= UInt32(Int32.max), resolved.insert(pid).inserted else { continue }
            let client = NSRunningApplication(processIdentifier: pid_t(bitPattern: pid))
            let bundle = client?.bundleIdentifier ?? ""
            var path = client?.bundleURL?.path ?? ""
            if path.isEmpty {
                var buffer = [CChar](repeating: 0, count: 4096)
                let length = proc_pidpath(pid_t(bitPattern: pid), &buffer, UInt32(buffer.count))
                if length > 0 { path = String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self) }
            }
            // Safari sends audio through a separate WebKit XPC process.
            // Resolve its responsible app, since other apps use WebKit too.
            if bundle.hasPrefix("com.apple.WebKit.") || path.contains("/WebKit.framework/"),
               let owner = responsiblePID?(pid_t(bitPattern: pid)),
               let browser = NSRunningApplication(processIdentifier: owner),
               browser.bundleIdentifier == "com.apple.Safari" {
                result["com.apple.Safari"] = browser
                continue
            }
            // Chromium runs audio in a nested helper process. Only associate
            // helpers with their owning app, never with an arbitrary browser.
            let app: NSRunningApplication
            if let client, client.activationPolicy == .regular {
                app = client
            } else {
                // Resolve nested helpers by their owning .app, without
                // enumerating unrelated applications on every poll.
                guard let range = path.range(of: ".app/Contents/"),
                      let ownerID = Bundle(path: String(path[..<range.lowerBound]) + ".app")?.bundleIdentifier,
                      let owner = NSRunningApplication.runningApplications(withBundleIdentifier: ownerID)
                        .first(where: { $0.activationPolicy == .regular }) else { continue }
                app = owner
            }
            guard let id = app.bundleIdentifier else { continue }
            let category = app.bundleURL.flatMap { Bundle(url: $0) }?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
            if ["public.app-category.music", "public.app-category.video", "public.app-category.entertainment"].contains(category)
                || ["com.apple.Music", "com.apple.TV", "com.apple.podcasts", "com.spotify.client",
                    "org.videolan.vlc", "com.colliderli.iina", "com.apple.QuickTimePlayerX",
                    "com.apple.Safari", "com.google.Chrome", "company.thebrowser.Browser",
                    "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser",
                    "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium",
                    "app.zen-browser.zen", "com.kagi.kagimacOS",
                    "com.hnc.Discord", "com.tinyspeck.slackmacgap", "us.zoom.xos",
                    "com.apple.FaceTime", "com.netflix.desktop", "com.linear.electron",
                    "ru.keepcoder.Telegram", "net.whatsapp.WhatsApp",
                    "com.whatsapp.WhatsApp", "com.whatsapp.desktop"].contains(id) {
                result[id] = app
            }
        }
        return result
    }
}
