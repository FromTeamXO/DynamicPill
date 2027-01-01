import Foundation
import SwiftUI

struct MediaPlatformTheme: Equatable, Sendable {
    let id: String
    let displayName: String
    let symbol: String
    let primaryColorHex: UInt32
    let secondaryColorHex: UInt32

    static let supportedSpeeds: [Double] = [0.5, 1.0, 1.25, 1.5, 2.0]

    var primaryColor: Color {
        Self.color(hex: primaryColorHex)
    }

    var secondaryColor: Color {
        Self.color(hex: secondaryColorHex)
    }

    static func color(hex: UInt32) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    private static let dedicatedMusicBundles: Set<String> = [
        "com.apple.Music",
        "com.spotify.client",
        "org.videolan.vlc",
        "com.apple.podcasts"
    ]

    /// Detects a browser or social media platform theme from bundle/app/metadata.
    /// Returns `nil` for dedicated music apps so they keep album-artwork styling and Favorites.
    static func detect(
        bundleID: String,
        appName: String,
        title: String,
        artist: String,
        album: String
    ) -> MediaPlatformTheme? {
        let normalizedBundle = bundleID.lowercased()

        // Explicit social desktop apps (e.g. Discord).
        if normalizedBundle.contains("discord") {
            return MediaPlatformTheme(
                id: "discord",
                displayName: "Discord",
                symbol: "headphones",
                primaryColorHex: 0x5865F2,
                secondaryColorHex: 0x404EED
            )
        }

        // Dedicated audio apps never receive browser/social themes.
        if dedicatedMusicBundles.contains(bundleID) {
            return nil
        }

        let haystack = [appName, title, artist, album, bundleID]
            .joined(separator: " ")
            .lowercased()

        if haystack.contains("youtube music") || haystack.contains("music.youtube") {
            return MediaPlatformTheme(
                id: "youtube_music",
                displayName: "YouTube Music",
                symbol: "music.note",
                primaryColorHex: 0xFF0033,
                secondaryColorHex: 0x282828
            )
        }
        if haystack.contains("youtube") || haystack.contains("youtu.be") {
            return MediaPlatformTheme(
                id: "youtube",
                displayName: "YouTube",
                symbol: "play.rectangle.fill",
                primaryColorHex: 0xFF0000,
                secondaryColorHex: 0xB91C1C
            )
        }
        if haystack.contains("twitter") || haystack.contains("x.com") || appName.caseInsensitiveCompare("X") == .orderedSame {
            return MediaPlatformTheme(
                id: "x",
                displayName: "X",
                symbol: "bubble.left.and.text.bubble.right.fill",
                primaryColorHex: 0x1D9BF0,
                secondaryColorHex: 0x0F1419
            )
        }
        if haystack.contains("linkedin") {
            return MediaPlatformTheme(
                id: "linkedin",
                displayName: "LinkedIn",
                symbol: "briefcase.fill",
                primaryColorHex: 0x0A66C2,
                secondaryColorHex: 0x004182
            )
        }
        if haystack.contains("instagram") {
            return MediaPlatformTheme(
                id: "instagram",
                displayName: "Instagram",
                symbol: "camera.fill",
                primaryColorHex: 0xE1306C,
                secondaryColorHex: 0xF77737
            )
        }
        if haystack.contains("tiktok") {
            return MediaPlatformTheme(
                id: "tiktok",
                displayName: "TikTok",
                symbol: "play.fill",
                primaryColorHex: 0xFE2C55,
                secondaryColorHex: 0x25F4EE
            )
        }
        if haystack.contains("twitch") {
            return MediaPlatformTheme(
                id: "twitch",
                displayName: "Twitch",
                symbol: "tv.fill",
                primaryColorHex: 0x9146FF,
                secondaryColorHex: 0x6441A5
            )
        }
        if haystack.contains("netflix") {
            return MediaPlatformTheme(
                id: "netflix",
                displayName: "Netflix",
                symbol: "film.fill",
                primaryColorHex: 0xE50914,
                secondaryColorHex: 0x831010
            )
        }
        if haystack.contains("reddit") {
            return MediaPlatformTheme(
                id: "reddit",
                displayName: "Reddit",
                symbol: "globe",
                primaryColorHex: 0xFF4500,
                secondaryColorHex: 0xC2410C
            )
        }
        if haystack.contains("facebook") {
            return MediaPlatformTheme(
                id: "facebook",
                displayName: "Facebook",
                symbol: "globe",
                primaryColorHex: 0x1877F2,
                secondaryColorHex: 0x0C4A6E
            )
        }
        if haystack.contains("vimeo") {
            return MediaPlatformTheme(
                id: "vimeo",
                displayName: "Vimeo",
                symbol: "play.circle.fill",
                primaryColorHex: 0x1AB7EA,
                secondaryColorHex: 0x0284C7
            )
        }

        if PlayerCommand.isBrowser(bundleID) {
            return MediaPlatformTheme(
                id: "browser",
                displayName: appName.isEmpty ? "Browser" : appName,
                symbol: "globe",
                primaryColorHex: 0x3B82F6,
                secondaryColorHex: 0x1D4ED8
            )
        }

        return nil
    }
}
