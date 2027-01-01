import AppKit
import ApplicationServices
import Foundation

enum PlayerCommand {
    // Use the same fixed-script runner as Music. macOS attributes the
    // permission request to Dynamic Pill. No tab contents are requested.
    static func permission(for id: String) -> OSStatus {
        guard hasTransport(id) else { return -50 }
        if id != "com.apple.Safari" {
            let target = NSAppleEventDescriptor(bundleIdentifier: id)
            return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
        }
        return run("""
        if application id "com.apple.Safari" is not running then return false
        tell application id "com.apple.Safari" to count windows
        return true
        """, timeout: 5)
    }

    static func parseErrorCode(from errorText: String) -> OSStatus {
        guard let match = errorText.firstMatch(of: /\((-?\d+)\)\s*$/),
              let code = Int32(match.1) else {
            return -1
        }
        return code
    }

    private static func run(_ source: String, timeout: TimeInterval = 15) -> OSStatus {
        guard let output = try? ProcessRunner.run(
            "/usr/bin/osascript",
            arguments: ["-e", source],
            timeout: timeout,
            maxOutputBytes: 1 * 1024 * 1024
        ) else {
            return -1
        }
        if output.exitCode == 0 {
            let result = String(decoding: output.stdout, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return result == "true" ? 0 : -600
        }
        let stderrText = String(decoding: output.stderr, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let errorText = stderrText.isEmpty
            ? String(decoding: output.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            : stderrText
        return parseErrorCode(from: errorText)
    }

    static func script(id: String, pause: Bool) -> String? {
        switch id {
        case _ where webPlayers.contains(id):
            // Bind the request to one media element in the active tab. Avoid
            // global media keys and don't scan unrelated tabs or read URLs.
            let action = pause
                ? "const m=items.filter(v=>!v.paused&&!v.ended);if(m.length!==1||!m[0].currentSrc)return false;m[0].__dynamicPillPausedSource=m[0].currentSrc;m[0].pause();return true"
                : "const m=items.filter(v=>v.paused&&!v.ended&&v.currentSrc&&(Boolean(v.__dynamicPillPausedSource)?v.__dynamicPillPausedSource===v.currentSrc:v.currentTime>0));if(m.length!==1||items.some(v=>!v.paused&&!v.ended))return false;m[0].__dynamicPillPausedSource=m[0].currentSrc;m[0].play();return true"
            let prefix = "(()=>{const items=Array.from(document.querySelectorAll('video,audio'));"
            let check = "return items.some(v=>Boolean(v.__dynamicPillPausedSource)&&v.__dynamicPillPausedSource===v.currentSrc&&!v.ended&&v.paused===\(pause))"
            func command(_ body: String) -> String {
                let js = prefix + body + "})()"
                return id == "com.apple.Safari"
                    ? "do JavaScript \"\(js)\" in mediaTab"
                    : "execute mediaTab javascript \"\(js)\""
            }
            let tab = id == "com.apple.Safari" ? "current tab" : "active tab"
            return """
            if application id "\(id)" is not running then return false
            tell application id "\(id)"
              if (count of windows) is 0 then return false
              set mediaTab to \(tab) of front window
              set didFind to \(command(action))
              if didFind is not true then return false
              delay 0.25
              return \(command(check))
            end tell
            """
        case "com.spotify.client":
            return """
            if application id "com.spotify.client" is not running then return false
            tell application "Spotify"
              \(pause ? "pause" : "play")
              delay 0.25
              return (player state is \(pause ? "paused" : "playing"))
            end tell
            """
        case "org.videolan.vlc":
            return """
            if application id "org.videolan.vlc" is not running then return false
            tell application "VLC"
              if playing is \(pause) then play
              delay 0.25
              return (playing is \(!pause))
            end tell
            """
        default: return nil
        }
    }

    static func playbackRateScript(id: String, rate: Double) -> String? {
        guard webPlayers.contains(id), rate.isFinite, rate >= 0.5, rate <= 2.5 else {
            return nil
        }
        let formatted = String(format: "%.2f", rate)
        let js = "(()=>{const items=Array.from(document.querySelectorAll('video,audio'));const v=items.find(m=>!m.paused&&!m.ended)||items.find(m=>m.currentSrc);if(!v)return false;v.playbackRate=\(formatted);return Math.abs(v.playbackRate-\(formatted))<0.01})()"
        let invoke = id == "com.apple.Safari"
            ? "do JavaScript \"\(js)\" in mediaTab"
            : "execute mediaTab javascript \"\(js)\""
        let tab = id == "com.apple.Safari" ? "current tab" : "active tab"
        return """
        if application id "\(id)" is not running then return false
        tell application id "\(id)"
          if (count of windows) is 0 then return false
          set mediaTab to \(tab) of front window
          return \(invoke)
        end tell
        """
    }

    enum MediaKey: Int32, Sendable {
        case playPause = 16
        case next = 17
        case previous = 18
    }

    /// Posts a standard macOS HID system media key event (no private frameworks).
    static func postMediaKey(_ key: MediaKey) {
        let down = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: 0xA00),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: Int((key.rawValue << 16) | 0x0A00),
            data2: -1
        )
        let up = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: 0xB00),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: Int((key.rawValue << 16) | 0x0B00),
            data2: -1
        )
        down?.cgEvent?.post(tap: .cghidEventTap)
        up?.cgEvent?.post(tap: .cghidEventTap)
    }

    static func friendlyErrorMessage(code: OSStatus, id: String) -> String {
        if code == -1743 {
            return "Allow Dynamic Pill in Privacy & Security → Automation."
        }
        if code == 8 && id == "com.apple.Safari" {
            return "Safari blocked playback. Check Settings → Developer → Allow JavaScript from Apple Events."
        }
        if code == 12 && webPlayers.contains(id) && id != "com.apple.Safari" {
            return "Enable View → Developer → Allow JavaScript from Apple Events in the browser."
        }
        if code != -600 {
            return "Player command failed (\(code)). Check app automation permissions."
        }
        if webPlayers.contains(id) {
            return "Control unavailable for this browser tab (Next/Previous needs a playlist)."
        }
        return "Open the player and check its playback queue."
    }

    static func failureCode(_ source: String, id: String) -> (code: OSStatus, message: String?) {
        let code = run(source)
        if code == 0 { return (0, nil) }
        return (code, friendlyErrorMessage(code: code, id: id))
    }

    static func failure(_ source: String, id: String) -> String? {
        failureCode(source, id: id).message
    }
}

extension PlayerCommand {
    enum Transport: Sendable {
        case next, previous, seek(Double), jump(Double)
    }

    static let webPlayers: Set<String> = ["com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "company.thebrowser.Browser", "org.chromium.Chromium"]
    static func isBrowser(_ id: String) -> Bool {
        webPlayers.contains(id) || id == "org.mozilla.firefox" || id == "app.zen-browser.zen" || id == "com.kagi.kagimacOS"
    }

    /// Privacy-strict helper: extracts ONLY the lowercase domain host from a raw URL string
    /// and discards path, query, fragment, and credentials.
    static func hostOnly(from rawURL: String) -> String? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let host = components.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else {
            return nil
        }
        return host
    }

    /// Reads ONLY the frontmost/active tab's domain host (full URL discarded immediately)
    /// and title (never HTML, queries, paths, or unrelated tabs).
    static func activeTabHostAndTitle(for id: String) -> (host: String?, title: String?) {
        let separator = "||DP_TAB||"
        let source: String
        if id == "com.apple.Safari" {
            source = """
            if application id "com.apple.Safari" is not running then return ""
            tell application id "com.apple.Safari"
              if (count of windows) is 0 then return ""
              set tabURL to ""
              set tabName to ""
              try
                set tabURL to (URL of current tab of front window) as text
              end try
              try
                set tabName to (name of current tab of front window) as text
              end try
              return tabURL & "\(separator)" & tabName
            end tell
            """
        } else if webPlayers.contains(id) {
            source = """
            if application id "\(id)" is not running then return ""
            tell application id "\(id)"
              if (count of windows) is 0 then return ""
              set tabURL to ""
              set tabTitle to ""
              try
                set tabURL to (URL of active tab of front window) as text
              end try
              try
                set tabTitle to (title of active tab of front window) as text
              end try
              return tabURL & "\(separator)" & tabTitle
            end tell
            """
        } else {
            return (nil, nil)
        }
        guard let output = try? ProcessRunner.run(
            "/usr/bin/osascript",
            arguments: ["-e", source],
            timeout: 2.0,
            maxOutputBytes: 64 * 1024
        ), output.exitCode == 0 else {
            return (nil, nil)
        }
        let raw = String(decoding: output.stdout, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return (nil, nil) }
        let parts = raw.components(separatedBy: separator)
        let host = parts.first.flatMap { hostOnly(from: $0) }
        let titleRaw = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return (host, titleRaw.isEmpty ? nil : titleRaw)
    }

    /// Reads ONLY the frontmost/active tab's title (never URLs, HTML, or unrelated tabs).
    static func activeTabTitle(for id: String) -> String? {
        activeTabHostAndTitle(for: id).title
    }

    static func hasTransport(_ id: String) -> Bool {
        id == "com.spotify.client" || id == "org.videolan.vlc" || webPlayers.contains(id)
    }

    static func webScript(id: String, body: String) -> String? {
        guard webPlayers.contains(id) else { return nil }
        let safari = id == "com.apple.Safari"
        let js = "(()=>{const items=Array.from(document.querySelectorAll('video,audio'));" + body + "})()"
        let command = safari ? "do JavaScript \"\(js)\" in mediaTab" : "execute mediaTab javascript \"\(js)\""
        return """
        if application id "\(id)" is not running then return false
        tell application id "\(id)"
          if (count of windows) is 0 then return false
          set mediaTab to \(safari ? "current tab" : "active tab") of front window
          return \(command)
        end tell
        """
    }

    static func transport(_ action: Transport, id: String) -> String? {
        guard hasTransport(id) else { return nil }
        let spotify = id == "com.spotify.client"
        let position = spotify ? "player position" : "current time"
        let command: String
        let body: String
        switch action {
        case .next, .previous:
            let direction: String
            if case .next = action { direction = "next" } else { direction = "previous" }
            command = direction + (spotify ? " track" : "")
            let selector = direction == "next" ? ".ytp-next-button" : ".ytp-prev-button"
            body = "const b=v.closest('.html5-video-player')?.querySelector('\(selector)');if(!b||!b.offsetWidth||b.disabled||b.getAttribute('aria-disabled')==='true')return false;b.click();return true"
        case .seek(let time), .jump(let time):
            guard time.isFinite, abs(time) <= Double(Int32.max) else { return nil }
            let value = String(time)
            let target: String
            if case .jump = action {
                target = "(\(position) + (\(value)))"
                body = "if(!(v.duration>0||v.seekable.length>0))return false;const maxT=Number.isFinite(v.duration)&&v.duration>0?v.duration:Infinity;v.currentTime=Math.min(maxT,Math.max(0,v.currentTime+(\(value))));return true"
            } else {
                guard time >= 0 else { return nil }
                target = value
                body = "if(!(v.duration>0||v.seekable.length>0))return false;const maxT=Number.isFinite(v.duration)&&v.duration>0?v.duration:Infinity;v.currentTime=Math.min(maxT,Math.max(0,\(value)));return true"
            }
            command = "set targetTime to \(target)\nif targetTime < 0 then set targetTime to 0\nset \(position) to targetTime"
        }
        if webPlayers.contains(id) {
            let select = "const m=items.filter(v=>!v.ended&&(!v.paused||(v.__dynamicPillPausedSource&&v.__dynamicPillPausedSource===v.currentSrc)));const cands=m.length?m:items.filter(v=>!v.ended&&v.duration>0&&v.readyState>0);if(!cands.length)return false;const v=cands.sort((a,b)=>(b.clientWidth*b.clientHeight)-(a.clientWidth*a.clientHeight))[0];"
            return webScript(id: id, body: select + body)
        }
        return """
        if application id "\(id)" is not running then return false
        tell application id "\(id)"
            \(command)
            return true
        end tell
        """
    }

    // Passive checks must never open a permission prompt. Only inspect the
    // selected tab and return numeric playback state, never URLs or page text.
    static func authorized(_ id: String) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, false) == noErr
    }

    struct Timing: Sendable {
        let position: Double
        let duration: Double
        let playing: Bool
    }

    static func timingScript(_ id: String) -> String? {
        guard hasTransport(id) else { return nil }
        let source: String
        if let script = webScript(id: id, body: "const m=items.filter(v=>!v.paused&&!v.ended&&!v.muted&&v.volume>0&&v.readyState>=2);if(m.length!==1)return '0|0|0';const v=m[0];return [v.currentTime,Number.isFinite(v.duration)?v.duration:0,1].join('|')") {
            source = script
        } else {
            let fields = id == "com.spotify.client"
                ? "(get player position), (get duration of current track), (player state is playing) as integer"
                : "(get current time), (get duration of current item), (get playing) as integer"
            source = """
            if application id "\(id)" is not running then return false
            tell application id "\(id)"
                set AppleScript's text item delimiters to "|"
                return {\(fields)} as text
            end tell
            """
        }
        return source
    }

    static func timing(_ id: String) -> Timing? {
        guard let source = timingScript(id), authorized(id) else { return nil }
        guard let result = try? ProcessRunner.run("/usr/bin/osascript", arguments: ["-e",source], timeout: 2, maxOutputBytes: 512), result.exitCode == 0 else { return nil }
        let text = String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "false" { return Timing(position: 0, duration: 0, playing: false) }
        let parts = text.replacingOccurrences(of: ",", with: ".").split(separator: "|")
        guard parts.count == 3, let position = Double(parts[0]), let duration = Double(parts[1]),
              position.isFinite, duration.isFinite, position >= 0, duration >= 0,
              position < 1e9, duration < 1e9, parts[2] == "1" || parts[2] == "0" else { return nil }
        let seconds = id == "com.spotify.client" && duration > 10000 ? duration / 1000 : duration
        return Timing(position: position, duration: seconds, playing: parts[2] == "1")
    }
}
