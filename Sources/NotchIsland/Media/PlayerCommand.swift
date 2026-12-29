import Foundation
import ApplicationServices

enum PlayerCommand {
    // Use the same fixed-script runner as Music. macOS attributes the
    // permission request to Dynamic Pill. No tab contents are requested.
    static func permission(for id: String) -> OSStatus {
        guard id == "com.apple.Safari" else { return -50 }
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
        case "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser":
            // Bind the request to one media element in the active tab. Avoid
            // global media keys and don't scan unrelated tabs or read URLs.
            let action = pause
                ? "const m=items.filter(v=>!v.paused&&!v.ended);if(m.length!==1||!m[0].currentSrc)return false;m[0].__dynamicPillPausedSource=m[0].currentSrc;m[0].pause();return true"
                : "const m=items.filter(v=>v.paused&&!v.ended&&Boolean(v.__dynamicPillPausedSource)&&v.__dynamicPillPausedSource===v.currentSrc);if(m.length!==1)return false;m[0].play();return true"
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

    static func failure(_ source: String, id: String) -> String? {
        let code = run(source)
        if code == 0 { return nil }
        if code == -1743 { return "Allow Dynamic Pill in Privacy & Security → Automation." }
        if code == 8 && id == "com.apple.Safari" {
            return "Safari blocked playback. Check Settings → Developer → Allow JavaScript from Apple Events."
        }
        if code != -600 { return "Player command failed (\(code)). Check app automation permissions." }
        return "Select the original media tab with one player and try again."
    }
}
