import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 5 — WhatsApp Media Detection")
struct WhatsAppMediaDetectionTests {
    @Test("Matches official WhatsApp desktop bundles and web.whatsapp.com while rejecting spoof hosts")
    func whatsappBundleAndHostDetection() {
        #expect(MediaPlatformTheme.isWhatsAppBundle("net.whatsapp.WhatsApp") == true)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.whatsapp.WhatsApp") == true)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.whatsapp.desktop") == true)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.spotify.client") == false)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.apple.Music") == false)

        let desktop = MediaPlatformTheme.detect(
            bundleID: "net.whatsapp.WhatsApp",
            appName: "WhatsApp",
            title: "WhatsApp",
            artist: "Status",
            album: "",
            host: nil
        )
        #expect(desktop?.displayName == "WhatsApp")

        let web = MediaPlatformTheme.detect(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            title: "Status",
            artist: "",
            album: "",
            host: "web.whatsapp.com"
        )
        #expect(web?.displayName == "WhatsApp")

        let spoof = MediaPlatformTheme.detect(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            title: "Video",
            artist: "",
            album: "",
            host: "evilwhatsapp.com"
        )
        #expect(spoof?.id != "whatsapp")
    }
}
