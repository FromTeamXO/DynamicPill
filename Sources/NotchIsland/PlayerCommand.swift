import Foundation

enum PlayerCommand {
    static func script(id: String, pause: Bool) -> String? {
        switch id {
        case "com.apple.Safari":
            // Only operate on the current tab. Never send a global space key.
            let action = pause
                ? "const m=items.filter(v=>!v.paused&&!v.ended&&!v.muted);if(m.length!==1)return false;m[0].pause();m[0].__dynamicPillPausedSource=m[0].currentSrc;return m[0].paused"
                : "const m=items.filter(v=>v.paused&&!v.ended&&v.__dynamicPillPausedSource===v.currentSrc);if(m.length!==1)return false;m[0].play();return !m[0].paused"
            return """
            tell application "Safari"
              if (count of windows) is 0 then return false
              return do JavaScript "(()=>{const items=Array.from(document.querySelectorAll('video,audio'));\(action)})()" in current tab of front window
            end tell
            """
        case "com.spotify.client":
            return """
            tell application "Spotify"
              \(pause ? "pause" : "play")
              return true
            end tell
            """
        case "org.videolan.vlc":
            return """
            tell application "VLC"
              if playing is \(pause ? "true" : "false") then play
              return true
            end tell
            """
        default: return nil
        }
    }

    static func run(_ source: String) -> Bool {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil && result?.booleanValue == true
    }
}
