import Foundation
import ApplicationServices

enum PlayerCommand {
    // This call can block while the user responds. Run it off the main actor.
    static func permission(for id: String) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
    }

    static func script(id: String, pause: Bool) -> String? {
        switch id {
        case "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser":
            // Bind the request to one media element in the active tab. Avoid
            // global media keys and don't scan unrelated tabs or read URLs.
            let action = pause
                ? "const m=items.filter(v=>!v.paused&&!v.ended);if(m.length!==1)return false;m[0].__dynamicPillPausedSource=m[0].currentSrc;m[0].pause();return true"
                : "const m=items.filter(v=>v.paused&&!v.ended&&v.__dynamicPillPausedSource===v.currentSrc);if(m.length!==1)return false;m[0].play();return true"
            let prefix = "(()=>{const items=Array.from(document.querySelectorAll('video,audio'));"
            let check = "return items.some(v=>v.__dynamicPillPausedSource===v.currentSrc&&!v.ended&&v.paused===\(pause))"
            func command(_ body: String) -> String {
                let js = prefix + body + "})()"
                return id == "com.apple.Safari"
                    ? "do JavaScript \"\(js)\" in mediaTab"
                    : "execute mediaTab javascript \"\(js)\""
            }
            let tab = id == "com.apple.Safari" ? "current tab" : "active tab"
            return """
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
            tell application "Spotify"
              \(pause ? "pause" : "play")
              delay 0.25
              return (player state is \(pause ? "paused" : "playing"))
            end tell
            """
        case "org.videolan.vlc":
            return """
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
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error == nil && result?.booleanValue == true { return nil }
        let code = error?[NSAppleScript.errorNumber] as? Int
        if code == -1743 { return "Allow Dynamic Pill in Privacy & Security → Automation." }
        if code == 8 && id == "com.apple.Safari" {
            return "Safari blocked playback. Check Settings → Developer → Allow JavaScript from Apple Events."
        }
        if let code { return "Player command failed (\(code)). Check app automation permissions." }
        return "Select the original media tab with one player and try again."
    }
}
