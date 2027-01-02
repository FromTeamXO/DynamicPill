import SwiftUI
import SQLite3
import AppKit
import Foundation
import Testing
@testable import NotchIsland

@MainActor
struct ActivityTests {
    @Test func finderDropAndPasteIntoTray() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let tray = DropTrayManager(directory: root.appendingPathComponent("Tray"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
        let urls = ["First file.txt", "Second.txt"].map { root.appendingPathComponent($0) }
        for url in urls { try Data("Sample".utf8).write(to: url) }
        #expect(board.writeObjects(urls as [NSURL]))
        let files = DropTrayManager.files(in: board)
        #expect(files == urls)
        await tray.addFiles(urls: files + files).value
        #expect(tray.items.map(\.fileName) == ["First file.txt", "Second.txt"])
        #expect(!tray.importing)
        for item in tray.items {
            #expect(!urls.contains(item.url))
            #expect(try Data(contentsOf: item.url) == Data("Sample".utf8))
        }
        tray.clearAll()
        tray.pasteFromClipboard(board)
        for _ in 0..<100 where tray.importing { try await Task.sleep(for: .milliseconds(10)) }
        #expect(tray.items.count == 2)
        #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        board.clearContents()
        tray.pasteFromClipboard(board)
        #expect(tray.notice != nil && tray.items.count == 2)
    }

    @Test func timerDialKeepsItsCenterAndStroke() throws {
        for progress: CGFloat in [1, 0.999, 0.5, 0] {
            let renderer = ImageRenderer(content: TimerDial(fraction: progress).padding(4))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let bitmap = NSBitmapImageRep(cgImage: image)
            #expect(image.width == 96 && image.height == 96)
            // At 2x the 40-point dial is centered on (48, 48) with radius 40.
            for p in [7, 88] {
                #expect((bitmap.colorAt(x: p, y: 48)?.alphaComponent ?? 0) > 0.1)
                #expect((bitmap.colorAt(x: 48, y: p)?.alphaComponent ?? 0) > 0.1)
            }
            let glyph = (28..<68).flatMap { x in
                (28..<68).compactMap { y -> CGPoint? in
                    guard (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 else { return nil }
                    return CGPoint(x: x, y: y)
                }
            }
            let bounds = glyph.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: CGSize(width: 1, height: 1))) }
            #expect(abs(bounds.midX - 48) <= 3 && abs(bounds.midY - 48) <= 3)
        }
    }

    @Test func combinedPillProtectsTimerAndSensors() throws {
        let pill = PillState(title: String(repeating: "A long track ", count: 10), timer: "24:00",
                             mic: true, camera: true, transfer: true)
        #expect(pill.nameLimit < PillState(title: "Short").nameLimit)
        #expect(!pill.isIdle && pill.hasPrivacy && pill.timer == "24:00")
        let full = try #require(ActivityPill(state: pill, height: 20).image())
        #expect(full.size.width <= 230 && full.size.height == 20)
        let tight = ActivityPill(state: pill, height: 20).fitted(to: 117).state
        #expect(tight.timer == "24:00" && !tight.iconsOnly)
        #expect(tight.showMusic && tight.camera && tight.mic && tight.transfer)
        let crowded = ActivityPill(state: pill, height: 22).fitted(to: 94).state
        #expect(crowded.timer == "24:00" && !crowded.iconsOnly)
        var small = pill
        small.iconsOnly = true
        #expect(small.nameLimit == 0)
        let icons = try #require(ActivityPill(state: small, height: 20).image())
        #expect(icons.size.width < full.size.width)
        #expect(icons.size.width <= 112)
    }

    @Test func incomingAirDropMetadata() {
        #expect(ReceiptMetadata.isAirDrop("0081;acafe;sharingd;uuid"))
        #expect(ReceiptMetadata.isAirDrop("0081;acafe;AirDrop;uuid"))
        #expect(!ReceiptMetadata.isAirDrop("0081;acafe;Safari;AirDrop"))
        #expect(!ReceiptMetadata.isAirDrop("a file named AirDrop"))
    }

    @Test func watchNewFilesOnly() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let watcher = AirDropReceipts()
        let marked = directory.appendingPathComponent("photo.jpg")
        try Data().write(to: marked)
        let marker = "0081;acafe;sharingd;uuid"
        let status = marker.withCString { string in
            setxattr(marked.path, "com.apple.quarantine", string, strlen(string), 0, 0)
        }
        try #require(status == 0)
        watcher.start(in: directory)
        try Data().write(to: directory.appendingPathComponent("ordinary-download.txt"))
        try await Task.sleep(for: .milliseconds(800))
        #expect(watcher.latest == nil)
        let arrival = directory.appendingPathComponent("received.jpg")
        try FileManager.default.moveItem(at: marked, to: arrival)
        // Allow the file-system notification and debounced scan to run under TSan.
        let deadline = ContinuousClock.now + .seconds(5)
        while watcher.latest == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(watcher.latest?.lastPathComponent == "received.jpg")
        watcher.setEnabled(false)
        #expect(watcher.latest == nil && !watcher.enabled)
    }

    @Test func resumeAndSwitchTracks() async throws {
        let media = MediaRemoteController(observeSystem: false)
        func event(_ name: String, title: String = "First") {
            media.receiveMusicEvent(status: name, title: title, artist: "Artist", duration: 185)
        }
        event("Playing")
        #expect(media.state.isPlaying && media.state.hasMedia)
        try await Task.sleep(for: .milliseconds(120))
        event("Paused")
        let position = media.state.elapsedTime
        #expect(position > 0 && !media.state.isPlaying)
        event("Playing")
        try await Task.sleep(for: .milliseconds(120))
        media.updateLiveElapsed()
        #expect(media.state.elapsedTime > position)
        #expect(media.trackChangeToken == 2)
        event("Playing", title: "Next")
        #expect(media.state.title == "Next")
        #expect(media.state.elapsedTime == 0)
        #expect(media.trackChangeToken == 3)
        event("Stopped")
        #expect(!media.state.hasMedia)
    }

    @Test func playbackSyncAndScrub() {
        let media = MediaRemoteController(observeSystem: false)
        let track = MusicSnapshot(title: "Song", artist: "Artist", album: "", duration: 240,
                                  position: 100, playing: true, date: Date().addingTimeInterval(-2))
        media.receiveMusicSnapshot(.track(track))
        #expect(media.state.elapsedTime >= 102)
        #expect(media.state.progress > 0.42)
        media.beginScrubbing()
        media.updateScrubbing(progress: 0.75)
        media.receiveMusicSnapshot(.track(track))
        #expect(media.state.elapsedTime == 180)
        media.receiveMusicSnapshot(.denied)
        #expect(media.musicAccessDenied)
    }

    @Test func clockProgressAndCapsule() throws {
        #expect(ClockReading(seconds: 30, paused: true, duration: 120).fraction == 0.25)
        #expect(ClockReading(seconds: 20, paused: false, stopwatch: true).fraction == nil)
        var state = PillState(title: "Song")
        state.titleBudget = 0
        let image = try #require(ActivityPill(state: state, height: 24).image())
        print("Compact capsule", image.size)
        #expect((58...61).contains(image.size.width))
    }

    @Test func airDropRejectsMissingFiles() {
        let picker = AirDropController()
        picker.present([URL(fileURLWithPath: "/tmp/\(UUID())")])
        #expect(!picker.isPresenting && picker.message == "File unavailable")
    }
}

extension ActivityTests {
    @Test func micAndTimer() throws {
        #expect(!MicrophoneActivity.isClient(name: "corespeechd", identifier: "com.apple.corespeechd"))
        #expect(!MicrophoneActivity.isClient(name: "Siri", identifier: "com.apple.Siri"))
        #expect(MicrophoneActivity.isClient(name: "FaceTime", identifier: "com.apple.FaceTime"))
        let size = try #require(ActivityPill(state: PillState(timer: "0:14"), height: 24).image()).size
        print("Timer capsule", size)
        #expect((60...69).contains(size.width))
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        var db: OpaquePointer?
        defer { sqlite3_close(db); try? FileManager.default.removeItem(atPath: path) }
        #expect(sqlite3_open(path, &db) == SQLITE_OK)
        func execute(_ sql: String) {
            #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        }
        execute("CREATE TABLE ZMTCDTIMER (ZSTATE INTEGER, ZFIRETIME BLOB, ZLASTMODIFIEDDATE REAL, ZDURATION REAL, ZDISMISSEDDATE REAL)")
        func add(_ state: Int, _ key: String, _ value: Double) throws {
            let data = try PropertyListSerialization.data(fromPropertyList: ["$objects": [[key: value]]], format: .binary, options: 0)
            let hex = data.map { String(format: "%02x", $0) }.joined()
            execute("INSERT INTO ZMTCDTIMER VALUES (\(state),X'\(hex)',0,0,NULL)")
        }
        func read(_ time: Double) -> ClockReading? {
            ClockReading.read(path: path, now: Date(timeIntervalSinceReferenceDate: time))
        }
        try add(2, "MTTimerTimeInterval", 5)
        try add(3, "NS.time", 1014)
        #expect(read(1000)?.text == "0:14")
        #expect(read(1001)?.text == "0:13")
        #expect(read(1014) == ClockReading(seconds: 5, paused: true))
        execute("DELETE FROM ZMTCDTIMER")
        #expect(read(1014) == nil)
        try add(3, "NS.time", 819046324.579056)
        #expect(read(819046222.596308)?.text == "1:42")
        execute("DELETE FROM ZMTCDTIMER")
        try add(2, "MTTimerTimeInterval", 101.98335897922516)
        #expect(read(819046223.4) == ClockReading(seconds: 102, paused: true))
        execute("DELETE FROM ZMTCDTIMER")
        try add(3, "NS.time", 819046325.4874489)
        #expect(read(819046223.507572)?.text == "1:42")
        #expect(read(819046224.507572)?.text == "1:41")
    }
}

extension ActivityTests {
    @Test func respondsToMusic() {
        let levels = MusicLevels()
        var state = NowPlayingState(title: "Test", duration: 120, elapsedTime: 5, isPlaying: true)
        levels.tick(state, tempo: 0, now: 10)
        let initial = levels.bars
        levels.tick(state, tempo: 0, now: 10.15)
        #expect(levels.bars != initial)
        state.isPlaying = false
        levels.tick(state, tempo: 120)
        #expect(levels.bars.allSatisfy { $0 == 0 })
    }

    @Test func reversibleTitle() throws {
        let state = PillState(title: "A long track with a title")
        let widths = try (0...16).map { i in
            try #require(ActivityPill(state: state, reveal: CGFloat(i)/16).image()).size.width
        }
        #expect(widths == widths.sorted())
        #expect(zip(widths, widths.dropFirst()).allSatisfy { $1 - $0 < 8 })
    }
}

extension ActivityTests {
    @Test func unconfirmedStartNeverShowsAFakeCountdown() async throws {
        let clock = ClockActivity(home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let controls = ClockControls { _ in .failed }
        controls.perform(.start(25), clock: clock)
        #expect(clock.current == nil)
        for _ in 0..<100 where controls.busy { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!controls.busy && controls.message != nil && clock.current == nil)
    }

    @Test func clockWakeup() async throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = home.appendingPathComponent("Library/Group Containers/group.com.apple.mobiletimerd")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        var db: OpaquePointer?
        #expect(sqlite3_open(folder.appendingPathComponent("local.sqlite").path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func run(_ sql: String) {
            #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        }
        run("PRAGMA journal_mode=WAL")
        run("CREATE TABLE ZMTCDTIMER (ZSTATE INTEGER, ZFIRETIME BLOB, ZLASTMODIFIEDDATE REAL, ZDURATION REAL, ZDISMISSEDDATE REAL)")
        let clock = ClockActivity(home: home)
        try await Task.sleep(for: .milliseconds(70))
        let start = Date()
        run("INSERT INTO ZMTCDTIMER VALUES (3,NULL,\(start.timeIntervalSinceReferenceDate),300,NULL)")
        for _ in 0..<90 where clock.current == nil { try await Task.sleep(for: .milliseconds(10)) }
        print("Clock test latency ms", Int(Date().timeIntervalSince(start) * 1000))
        #expect(ClockCommand.start(5).confirmed(clock.current))
        var sent: [ClockCommand] = []
        let controls = ClockControls { command in
            sent.append(command)
            return .sent
        }
        func waitUntilReady() async throws {
            for _ in 0..<100 where controls.busy { try await Task.sleep(for: .milliseconds(20)) }
            #expect(!controls.busy && controls.message == nil)
        }
        controls.perform(.pause, clock: clock)
        controls.perform(.resume, clock: clock)
        try await Task.sleep(for: .milliseconds(250))
        #expect(controls.busy && clock.current?.paused == false)
        let data = try PropertyListSerialization.data(fromPropertyList: ["$objects": [["MTTimerTimeInterval": 295]]], format: .binary, options: 0)
        let hex = data.map { String(format: "%02x", $0) }.joined()
        run("UPDATE ZMTCDTIMER SET ZSTATE=2,ZFIRETIME=X'\(hex)'")
        try await waitUntilReady()
        #expect(clock.current?.paused == true)
        controls.perform(.resume, clock: clock)
        run("UPDATE ZMTCDTIMER SET ZSTATE=3,ZFIRETIME=NULL")
        try await waitUntilReady()
        #expect(clock.current?.paused == false)
        controls.perform(.reset, clock: clock)
        run("ALTER TABLE ZMTCDTIMER RENAME TO TEMP_TIMER")
        try await Task.sleep(for: .milliseconds(350))
        #expect(controls.busy && clock.current != nil)
        run("ALTER TABLE TEMP_TIMER RENAME TO ZMTCDTIMER")
        run("DELETE FROM ZMTCDTIMER")
        try await waitUntilReady()
        #expect(sent == [.pause, .resume, .reset])
        for _ in 0..<90 where clock.current != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(clock.current == nil)
    }
}

extension ActivityTests {
    @Test func tallerCapsule() throws {
        let timer = ActivityPill(state: PillState(timer: "24:41"), height: 26)
        let size = try #require(timer.image()).size
        #expect(size.height == 26 && size.width < 83)
        let title = PillState(title: "Music", timer: "24:41")
        let all = try #require(ActivityPill(state: title, height: 26, reveal: 0).image())
        #expect(all.size.height == 26)
        #expect(all.size.width <= 144)
    }

    @Test func clockCommandsAndOutlineModes() throws {
        let running = ClockReading(seconds: 180, paused: false, duration: 300)
        let paused = ClockReading(seconds: 180, paused: true, duration: 300)
        #expect(ClockCommand.pause.confirmed(paused))
        #expect(!ClockCommand.pause.confirmed(running))
        #expect(ClockCommand.resume.confirmed(running))
        #expect(!ClockCommand.resume.confirmed(paused))
        #expect(ClockCommand.reset.confirmed(nil))
        #expect(!ClockCommand.reset.confirmed(running))

        #expect(PillState().outlineMode == .none)
        #expect(PillState(powerConnected: true).outlineMode == .power)
        #expect(PillState(timer: "03:00", powerConnected: true).outlineMode == .clock)

        let greenPill = try #require(ActivityPill(state: PillState(title: "Track", powerConnected: true), height: 24, outlinePhase: 0.25).image())
        let orangePill = try #require(ActivityPill(state: PillState(timer: "03:00", powerConnected: true), height: 24, outlinePhase: 0.25).image())
        #expect(greenPill.size.height == 24 && orangePill.size.height == 24)

        let musicWithClock = PillState(title: "Song Title", timer: "03:00", mic: true, notice: BriefStatus(symbol: "bolt.fill", text: "85%", color: .green))
        #expect(musicWithClock.showBars)
        let fittedMusicClock = ActivityPill(state: PillState(title: "Song Title", timer: "03:00"), height: 24).fitted(to: 204).state
        #expect(fittedMusicClock.showBars && !fittedMusicClock.dense)
    }

    @Test func dynamicAlbumArtPillTint() throws {
        func swatch(_ color: NSColor) -> NSImage {
            let image = NSImage(size: NSSize(width: 24, height: 24))
            image.lockFocus()
            color.setFill()
            NSRect(x: 0, y: 0, width: 24, height: 24).fill()
            image.unlockFocus()
            return image
        }
        func centerPixel(_ image: NSImage) -> NSColor? {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let rep = NSBitmapImageRep(cgImage: cg)
            return rep.colorAt(x: cg.width / 2, y: cg.height / 2)?.usingColorSpace(.sRGB)
        }

        let redArt = swatch(.systemRed)
        let blueArt = swatch(.systemBlue)
        let redState = PillState(title: "Red Song", art: redArt, accent: ArtworkColorExtractor.extractAccent(from: redArt))
        let blueState = PillState(title: "Blue Song", art: blueArt, accent: ArtworkColorExtractor.extractAccent(from: blueArt))

        let redPill = try #require(ActivityPill(state: redState, height: 24, opaque: true, reveal: 0).image(scale: 2))
        let bluePill = try #require(ActivityPill(state: blueState, height: 24, opaque: true, reveal: 0).image(scale: 2))

        let redSample = try #require(centerPixel(redPill))
        let blueSample = try #require(centerPixel(bluePill))
        #expect(redSample.redComponent > redSample.blueComponent)
        #expect(blueSample.blueComponent > blueSample.redComponent)
    }

    private static func bitmapsMatch(_ lhs: NSImage, _ rhs: NSImage, tolerance: CGFloat = 1.0 / 255.0) -> Bool {
        guard lhs.size == rhs.size,
              let lCG = lhs.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let rCG = rhs.cgImage(forProposedRect: nil, context: nil, hints: nil),
              lCG.width == rCG.width, lCG.height == rCG.height else { return false }
        let lMeta = NSBitmapImageRep(cgImage: lCG)
        let rMeta = NSBitmapImageRep(cgImage: rCG)
        let width = lMeta.pixelsWide
        let height = lMeta.pixelsHigh
        guard width == rMeta.pixelsWide, height == rMeta.pixelsHigh, width > 0, height > 0 else { return false }
        func rgbaBytes(_ cg: CGImage) -> [UInt8]? {
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
                guard let base = ptr.baseAddress,
                      let ctx = CGContext(
                        data: base,
                        width: width,
                        height: height,
                        bitsPerComponent: 8,
                        bytesPerRow: width * 4,
                        space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      ) else { return false }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            return ok ? bytes : nil
        }
        guard let lBytes = rgbaBytes(lCG), let rBytes = rgbaBytes(rCG) else { return false }
        let maxDiff = max(0, Int((tolerance * 255.0).rounded()))
        return zip(lBytes, rBytes).allSatisfy { abs(Int($0) - Int($1)) <= maxDiff }
    }

    @Test func powerHoverAndFill() throws {
        for iconsOnly in [true, false] {
            var state = PillState(title: "Track", isCharging: true, iconsOnly: iconsOnly, batteryPercent: 9)
            func render(_ hover: CGFloat, banner: CGFloat = 0) throws -> NSImage {
                try #require(ActivityPill(state: state, height: 26, reveal: 0, batteryReveal: banner, powerHover: hover).image(scale: 2))
            }
            let nine = try render(0)
            state.batteryPercent = 100
            let full = try render(0)
            #expect(Self.bitmapsMatch(nine, full))
            #expect(state.containsPower(at: 12, expanded: false))
            #expect(!state.containsPower(at: 33, expanded: false))
            #expect(state.containsPower(at: 33, expanded: true))
            let widths = try [0.0, 0.25, 0.5, 0.75, 1].map { try render($0).size.width }
            #expect(widths == widths.sorted() && widths.last! - widths.first! >= 30)
            #expect(Self.bitmapsMatch(try render(0), full))
            for connected in [true, false] {
                state.isCharging = connected
                state.batteryBanner = BatteryBanner(kind: connected ? .connected : .disconnected, percentage: 50)
                let image = try render(0, banner: 1)
                let bitmap = NSBitmapImageRep(cgImage: try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil)))
                let start = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 4, y: 5)?.usingColorSpace(.sRGB))
                let end = try #require(bitmap.colorAt(x: 3 * bitmap.pixelsWide / 4, y: 5)?.usingColorSpace(.sRGB))
                #expect(start.greenComponent > end.greenComponent + 0.06)
                #expect((start.greenComponent - start.redComponent > 0.15) == connected)
                #expect(try render(0, banner: 0).size.width < image.size.width)
            }
        }
    }

    @Test func flipWaitsForArtAndIgnoresElapsedTicks() throws {
        let anim = CoverAnimator()
        let old = NSImage(size: NSSize(width: 24, height: 24))
        let new = NSImage(size: NSSize(width: 24, height: 24))
        var song = NowPlayingState(title: "One", artwork: old, isPlaying: true)
        anim.observe(song, reduced: false, now: 1)
        song.elapsedTime = 42
        anim.observe(song, reduced: false, now: 2)
        #expect(!anim.running)
        song.title = "Two"
        song.artwork = nil
        anim.observe(song, reduced: false, now: 3)
        anim.advance(at: 3.15)
        #expect(anim.face.art === old && anim.face.angle == 0)
        song.artwork = new
        anim.observe(song, reduced: false, now: 3.2)
        anim.advance(at: 3.4)
        #expect(anim.face.art === old && anim.face.angle > 45)
        anim.advance(at: 3.52)
        #expect(anim.face.art === new && anim.face.angle < -45)
        song.title = "Three"
        song.artwork = old
        anim.observe(song, reduced: false, now: 3.55)
        anim.advance(at: 4.15)
        #expect(anim.face.art === old && anim.face.angle == 0 && !anim.running)
        song.title = "Four"
        song.artwork = new
        anim.observe(song, reduced: true, now: 5)
        #expect(anim.face.art === new && !anim.running)
    }

    @Test func artworkTurnRendersBothSides() throws {
        func art(_ colors: [Color], _ symbol: String) throws -> NSImage {
            let view = LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(width: 100, height: 100)
                .overlay(Image(systemName: symbol).font(.system(size: 48)).foregroundStyle(.white))
            return try #require(ImageRenderer(content: view).nsImage)
        }
        let old = try art([.orange, .pink], "sun.max.fill")
        let new = try art([.indigo, .cyan], "moon.stars.fill")
        let frames = [0.0, 0.24, 0.40, 0.48, 0.58, 0.73, 1.0].map { CoverFace.turn(from: old, to: new, progress: $0) }
        func bitmap(_ face: CoverFace) throws -> NSBitmapImageRep {
            let renderer = ImageRenderer(content: CoverTile(face: face, side: 55, radius: 15, tint: .white, large: true))
            renderer.scale = 2
            return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        }
        let front = try bitmap(frames[0])
        let edge = try bitmap(frames[3])
        #expect((front.colorAt(x: 20, y: 50)?.alphaComponent ?? 0) > 0.8)
        #expect((edge.colorAt(x: 20, y: 50)?.alphaComponent ?? 1) < 0.1)
        if let path = ProcessInfo.processInfo.environment["MOTION_PREVIEW"] {
            let state = PillState(title: "Track", art: old, isCharging: true, batteryPercent: 78)
            var charging = state
            charging.batteryBanner = BatteryBanner(kind: .connected, percentage: 78)
            var unplugged = state
            unplugged.isCharging = false
            unplugged.batteryBanner = BatteryBanner(kind: .disconnected, percentage: 78)
            let view = VStack(spacing: 18) {
                HStack(spacing: 12) {
                    ActivityPill(state: state, height: 26, reveal: 0)
                    ActivityPill(state: state, height: 26, reveal: 0, powerHover: 1)
                    ActivityPill(state: charging, height: 26, reveal: 0)
                    ActivityPill(state: unplugged, height: 26, reveal: 0)
                }
                HStack(spacing: 14) {
                    ForEach(frames.indices, id: \.self) { i in
                        CoverTile(face: frames[i], side: 55, radius: 15, tint: .white, large: true)
                    }
                }
            }.padding(24).background(Color(red: 0.24, green: 0.36, blue: 0.46))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    @Test func panelGaugeUsesLiveFillAndWhiteBolt() throws {
        func bitmap(_ percent: Int, powered: Bool = true) throws -> NSBitmapImageRep {
            let renderer = ImageRenderer(content: BatteryGauge(percent: percent, powered: powered))
            renderer.scale = 6
            return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        }
        let half = try bitmap(50)
        let full = try bitmap(100)
        let empty = try bitmap(0, powered: false)
        let y = half.pixelsHigh / 2
        let green = try #require(half.colorAt(x: 30, y: y)?.usingColorSpace(.sRGB))
        #expect(green.greenComponent > green.redComponent + 0.3)
        let bolt = try #require(half.colorAt(x: 82, y: y)?.usingColorSpace(.sRGB))
        #expect(bolt.redComponent > 0.95 && bolt.greenComponent > 0.95 && bolt.blueComponent > 0.95)
        #expect((empty.colorAt(x: 82, y: y)?.alphaComponent ?? 1) < 0.05)
        #expect((half.colorAt(x: 135, y: y)?.alphaComponent ?? 1) < 0.05)
        #expect((full.colorAt(x: 135, y: y)?.alphaComponent ?? 0) > 0.9)
        if let path = ProcessInfo.processInfo.environment["BATTERY_PREVIEW"] {
            let panel = HStack(spacing: 6) {
                Text("Live Activities").font(.system(size: 15, weight: .semibold))
                Spacer()
                BatteryReadout(percent: 78, powered: true)
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                    .frame(width: 24, height: 24).background(.white.opacity(0.10), in: Circle())
            }
            .foregroundStyle(.white).padding(.horizontal, 18).frame(width: 358, height: 56)
            .background(Color(red: 0.09, green: 0.20, blue: 0.27), in: RoundedRectangle(cornerRadius: 28))
            let view = VStack(alignment: .trailing, spacing: 10) {
                ActivityPill(state: PillState(title: "Track", isCharging: true, batteryPercent: 78),
                             bars: [0.22, 0.55, 0.8, 0.35, 0.18], height: 26, reveal: 0)
                panel
            }.padding(16).background(Color(red: 0.33, green: 0.46, blue: 0.55))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    @Test func spectralBeatAnalyzerSeparatesBassAndTreble() {
        let sampleRate = 48_000.0
        let count = 1024
        func sine(frequency: Double) -> [Float] {
            (0..<count).map { i in
                Float(sin(2.0 * .pi * frequency * Double(i) / sampleRate)) * 0.8
            }
        }

        let bassAnalyzer = SpectralBeatAnalyzer()
        let bassBands = bassAnalyzer.analyze(samples: sine(frequency: 80), sampleRate: sampleRate)
        #expect(bassBands.count == 6)
        #expect(bassBands[0] > bassBands[4] + 0.3)

        let trebleAnalyzer = SpectralBeatAnalyzer()
        let trebleBands = trebleAnalyzer.analyze(samples: sine(frequency: 5000), sampleRate: sampleRate)
        #expect(trebleBands[4] > trebleBands[0] + 0.3)
    }

    @Test func chargingGreenThunderboltIconRenders() throws {
        let idlePlain = try #require(ActivityPill(state: PillState(), height: 24).image(scale: 2))
        let idleCharging = try #require(ActivityPill(state: PillState(isCharging: true), height: 24).image(scale: 2))
        #expect(idleCharging.size.width > idlePlain.size.width)

        let musicCharging = try #require(ActivityPill(state: PillState(title: "Track", isCharging: true), height: 24, reveal: 0).image(scale: 2))
        let musicPlain = try #require(ActivityPill(state: PillState(title: "Track"), height: 24, reveal: 0).image(scale: 2))
        #expect(musicCharging.size.width > musicPlain.size.width)
    }

    @Test func optimisticClockUpdatesAreImmediate() {
        let fm = FileManager.default
        let emptyHome = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let clock = ClockActivity(home: emptyHome)
        #expect(clock.current == nil)

        let base = Date()
        clock.applyOptimistic(.start(5), minutes: 5, now: base)
        #expect(clock.current == ClockReading(seconds: 300, paused: false, duration: 300))

        clock.applyOptimistic(.pause, minutes: 5, now: base)
        #expect(clock.current == ClockReading(seconds: 300, paused: true, duration: 300))

        clock.applyOptimistic(.resume, minutes: 5, now: base)
        #expect(clock.current == ClockReading(seconds: 300, paused: false, duration: 300))

        clock.applyOptimistic(.reset, minutes: 5, now: base)
        #expect(clock.current == nil)
    }
}

extension ActivityTests {
    @Test func crowdedMenuBarTitleFitsBesideTimer() throws {
        let state = PillState(title: "A long track title", timer: "24:00")
        var pill = ActivityPill(state: state, height: 26).fitted(to: 204)
        let expanded = try #require(pill.image()).size.width
        pill.reveal = 0
        let compact = try #require(pill.image()).size.width
        #expect(expanded > compact && expanded <= 204)
        #expect(pill.state.timer == "24:00" && !pill.state.iconsOnly)
    }

    @Test func fittedPreservesPrivacyOverTimerUnderTightWidth() {
        let state = PillState(
            title: "A long track title",
            timer: "24:00",
            mic: true,
            camera: true,
            transfer: true,
            isCharging: true,
            batteryPercent: 78
        )
        for available: CGFloat in [120, 100, 88, 72, 60, 48] {
            let fitted = ActivityPill(state: state, height: 26).fitted(to: available).state
            #expect(fitted.mic && fitted.camera)
            if fitted.timer != nil && !fitted.iconsOnly {
                #expect(fitted.mic && fitted.camera)
            }
        }
        let veryTight = ActivityPill(state: state, height: 26).fitted(to: 60).state
        #expect(veryTight.mic && veryTight.camera)
        #expect(veryTight.hideBars)
        #expect(veryTight.iconsOnly || veryTight.timer == nil)
        #expect(!veryTight.transfer && !veryTight.isCharging)
    }
}

extension ActivityTests {
    @Test func spaceUsesTrailingEdgeAndHysteresis() {
        let display = CGRect(x: -1500, y: 50, width: 1500, height: 900)
        let right = CGRect(x: -660, y: 912, width: 660, height: 38)
        func sample(_ free: CGFloat, width: CGFloat, y: CGFloat = 911) -> MenuBarSpace {
            let frame = CGRect(x: right.minX + 24 + free - width, y: y, width: width, height: 39)
            return MenuBarSpace(frame: frame, screen: display, rightArea: right)
        }
        #expect(sample(192, width: 160).prefersIcons(currentlyCompact: false))
        #expect(sample(192, width: 160) == sample(192, width: 44))
        #expect(sample(230, width: 44).prefersIcons(currentlyCompact: true))
        #expect(!sample(230, width: 44).prefersIcons(currentlyCompact: false))
        #expect(!sample(256, width: 44).prefersIcons(currentlyCompact: true))
        #expect(sample(300, width: 44, y: 600).displaced)
    }

    @Test func iconHoverKeepsActivitiesAndFits() throws {
        let model = PillState(title: "The very long song title", timer: "24:00", mic: true, camera: true)
        let base = ActivityPill(state: model, height: 26)
        var icons = base.iconLayout(available: 162)
        #expect(icons.state.timer == "24:00" && icons.state.hasPrivacy)
        #expect(icons.state.iconsOnly && !icons.state.showBars)
        let wide = try #require(icons.image()).size.width
        icons.reveal = 0
        let narrow = try #require(icons.image()).size.width
        #expect(wide <= 162 && wide >= narrow + 32)
        #expect(!model.iconsOnly)
        #expect(base.iconLayout(available: 52).titleLimit == 0)
    }

    @Test func restoringPillSizeIsContinuous() throws {
        let state = PillState(title: "Song", timer: "24:00")
        var pill = ActivityPill(state: state, height: 26, reveal: 0)
        pill.compactState = pill.iconLayout(available: 180).state
        let widths = try (0...20).map { step in
            pill.compression = CGFloat(step) / 20
            let size = try #require(pill.image()).size
            #expect(size.height == 26)
            return size.width
        }
        #expect(widths[0] > 120 && widths[20] <= 50)
        #expect(zip(widths, widths.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 < 7 })
    }
}

extension ActivityTests {
    @Test func hoverWithConcurrentActivities() throws {
        let model = PillState(title: "A long track title", timer: "24:00", mic: true, camera: true, transfer: true)
        var pill = ActivityPill(state: model, height: 26).fitted(to: 204)
        #expect(pill.state.nameLimit >= 28)
        let expanded = try #require(pill.image()).size.width
        pill.reveal = 0
        let base = try #require(pill.image()).size.width
        #expect(expanded > base && expanded <= 204)
        #expect(pill.state.timer == "24:00" && pill.state.hasPrivacy && pill.state.transfer)
    }
}

extension ActivityTests {
    @Test func pointerDwellAndCrossing() {
        var hover = PillHover()
        func sample(_ t: Double, _ inside: Bool, panel: Bool = false) -> PillHover.Action {
            hover.sample(at: t, inside: inside, inPanel: panel, held: false, inlineTitle: true)
        }
        #expect(sample(0, true) == .none)
        #expect(sample(0.05, false) == .none)
        #expect(sample(1, true) == .none)
        #expect(sample(1.10, true) == .expand)
        #expect(sample(1.14, false) == .none)
        #expect(sample(1.16, true) == .none)
        #expect(sample(1.80, true) == .present)
        #expect(sample(1.90, false) == .none)
        #expect(sample(2.00, false, panel: true) == .none)
        #expect(sample(2.8, false, panel: true) == .none)
        #expect(sample(2.92, false) == .none)
        #expect(sample(3.10, false) == .dismiss)
        #expect(sample(3.4, false) == .none)
    }

    @Test func hoverCancellationAndClickSuppression() {
        var hover = PillHover()
        func sample(_ t: Double, _ inside: Bool, held: Bool = false) -> PillHover.Action {
            hover.sample(at: t, inside: inside, inPanel: false, held: held, inlineTitle: false)
        }
        #expect(sample(1, true, held: true) == .none)
        #expect(sample(1.3, true) == .none)
        #expect(sample(1.41, true) == .expand)
        #expect(sample(1.51, false) == .retract)
        hover.suppressUntilExit()
        #expect(sample(2, true) == .none)
        #expect(sample(4, true) == .none)
        #expect(sample(5, false) == .none)
        #expect(sample(6, true) == .none)
        #expect(sample(6.2, true) == .expand)
        #expect(sample(6.4, true) == .present)
    }

    @Test func activityTransitionsDoNotRestartOnTicks() throws {
        let timer = PillState(title: "Track", timer: "10:30")
        #expect(!PillState(title: "Track", timer: "10:29").changesPresentation(from: timer))
        #expect(PillState(title: "Track", timer: "9:59").changesPresentation(from: timer))
        #expect(PillState(title: "New track", timer: "10:29").changesPresentation(from: timer))
        let original = try #require(ActivityPill(state: .init(), height: 26).image())
        var pill = ActivityPill(state: timer, height: 26, reveal: 0, outgoing: original)
        let widths = try (0...20).map { n in
            pill.transitionProgress = CGFloat(n)/20
            return try #require(pill.image()).size.width
        }
        #expect(widths[0] == original.size.width)
        #expect(widths.last! > widths[0])
        #expect(zip(widths, widths.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 7 })
    }
}

extension ActivityTests {
    @Test func waveformInterpolatesBetweenCollapsedPlayerUpdates() {
        let sparse = MusicLevels()
        let frequent = MusicLevels()
        var track = NowPlayingState(title: "Test", duration: 120, elapsedTime: 1, isPlaying: true)
        let initial = track
        for tick in 0..<30 {
            let t = Double(tick) / 30
            track.elapsedTime = 1 + t
            frequent.tick(track, tempo: 112, now: 10 + t)
            sparse.tick(initial, tempo: 112, now: 10 + t)
        }
        #expect(zip(sparse.bars, frequent.bars).allSatisfy { abs($0 - $1) < 0.001 })
    }

    @Test func waveformIsStableAtDifferentRefreshRates() {
        func response(_ rate: Int) -> [CGFloat] {
            let levels = MusicLevels()
            var track = NowPlayingState(title: "Test", duration: 120, elapsedTime: 1, isPlaying: true)
            for tick in 0...rate {
                let t = Double(tick) / Double(rate)
                track.elapsedTime = 1 + t
                levels.tick(track, tempo: 112, now: 10 + t)
            }
            return levels.bars
        }
        let slow = response(30)
        let fast = response(60)
        #expect(zip(slow, fast).allSatisfy { abs($0 - $1) < 0.08 })
        #expect(fast.contains { $0 > 0.2 })
    }
}

extension ActivityTests {
    @Test func circularActivityStates() throws {
        var timer = PillState(timer: "0:07", timerFraction: 0.7, timerDuration: 10, timerSample: 100)
        #expect(abs(timer.countdown(at: 100.5) - 0.65) < 0.0001)
        timer.paused = true
        #expect(timer.countdown(at: 101) == 0.7)
        let active = PillState(transfer: true)
        let done = PillState(transfer: true, transferStatus: .complete)
        let failed = PillState(transfer: true, transferStatus: .failed)
        let powered = PillState(isCharging: true, batteryPercent: 78)
        let running = PillState(timer: "0:07", timerFraction: 0.7, timerDuration: 10)
        let states = [powered, running, timer, active, done, failed]
        let images = try states.map { state in
            try #require(ActivityPill(state: state, height: 26).image(scale: 3))
        }
        #expect(images[1].size == images[2].size)
        #expect(images[3].size == images[4].size && images[4].size == images[5].size)
        #expect(images[3].tiffRepresentation != images[4].tiffRepresentation)
        let rotated = try #require(ActivityPill(state: active, height: 26, animationTime: 0.5).image(scale: 3))
        #expect(images[3].tiffRepresentation != rotated.tiffRepresentation)
        for percent in [0, 9, 78, 100] {
            let busy = PillState(title: "Track", timer: "24:00", mic: true, camera: true, transfer: true,
                                 isCharging: true, batteryPercent: percent, timerFraction: 0.96)
            let fitted = ActivityPill(state: busy, height: 26).fitted(to: 204)
            #expect(fitted.state.timer != nil && fitted.state.transfer && fitted.state.hasPrivacy)
            #expect(try #require(fitted.image()).size.width <= 204)
        }
        if let path = ProcessInfo.processInfo.environment["PILL_PREVIEW"] {
            let view = HStack(spacing: 10) {
                ForEach(states.indices, id: \.self) { i in ActivityPill(state: states[i], height: 26) }
            }.padding(16).background(Color(red: 0.39, green: 0.54, blue: 0.63))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}

extension ActivityTests {
    @Test func sharingResultsDriveTransferIcon() throws {
        let controller = AirDropController()
        let service = try #require(NSSharingService(named: .sendViaAirDrop))
        controller.sharingService(service, didShareItems: [])
        #expect(controller.status == .complete)
        controller.sharingService(service, didFailToShareItems: [], error: CocoaError(.fileReadUnknown))
        #expect(controller.status == .failed)
        controller.sharingService(service, didFailToShareItems: [], error: CocoaError(.userCancelled))
        #expect(controller.status == nil)
    }
}

extension ActivityTests {
    @Test func idleBatteryOnlyOnExternalPower() throws {
        func rgbaBytes(_ image: NSImage) throws -> Data {
            let tiff = try #require(image.tiffRepresentation)
            let rep = try #require(NSBitmapImageRep(data: tiff))
            guard let pixels = rep.bitmapData else { return tiff }
            return Data(bytes: pixels, count: rep.bytesPerRow * rep.pixelsHigh)
        }
        for percent in [0, 9, 20, 78, 100] {
            let unplugged = PillState(batteryPercent: percent)
            let charging = PillState(isCharging: true, batteryPercent: percent)
            let regular = try #require(ActivityPill(state: unplugged, height: 26, reveal: 0).image())
            let powered = try #require(ActivityPill(state: charging, height: 26, reveal: 0).image())
            #expect(unplugged.idleCharge == nil && charging.idleCharge == percent)
            let waveform = try #require(ActivityPill(state: PillState(), height: 26, reveal: 0).image())
            #expect(try regular.size == waveform.size && rgbaBytes(regular) == rgbaBytes(waveform))
            #expect(powered.size.width > 55 && powered.size.width < 96)
            #expect(try rgbaBytes(regular) != rgbaBytes(powered))
            #expect(!charging.containsPower(at: 12, expanded: false))
            let hover = try #require(ActivityPill(state: charging, height: 26, powerHover: 1).image())
            #expect(hover.size == powered.size)
            let tight = ActivityPill(state: charging, height: 26).fitted(to: 42)
            #expect(tight.state.isCharging && tight.state.iconsOnly)
            #expect(try #require(tight.image()).size.width <= 42)
        }
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        for available in [60, 90, 106, 120, 190] {
            let frame = CGRect(x: 500 + CGFloat(available) - 56, y: 762, width: 80, height: 38)
            let room = MenuBarSpace(frame: frame, screen: screen, rightArea: nil)
            #expect(room.prefersCompactBattery(currentlyCompact: false) == (available < 90))
            #expect(room.prefersCompactBattery(currentlyCompact: true) == (available < 108))
        }
        #expect(PillState().idleCharge == nil)
        for activity in [PillState(title: "Music"), .init(timer: "2:00"), .init(camera: true),
                         .init(mic: true), .init(transfer: true)] {
            var state = activity
            state.isCharging = true
            state.batteryPercent = 78
            #expect(state.idleCharge == nil && state.containsPower(at: 10, expanded: false))
        }
        if let path = ProcessInfo.processInfo.environment["IDLE_PREVIEW"] {
            let view = HStack(spacing: 14) {
                ActivityPill(state: PillState(batteryPercent: 78), height: 26, reveal: 0)
                ActivityPill(state: PillState(isCharging: true, batteryPercent: 78), height: 26, reveal: 0)
            }.padding(16).background(Color(red: 0.36, green: 0.5, blue: 0.58))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}

extension ActivityTests {
    @Test func inspectConnectedPowerSource() {
        let monitor = BatteryMonitor()
        print("Live power sample", monitor.percentage, "attached", monitor.isPluggedIn, "charging", monitor.isCharging, "bolt", monitor.onExternalPower)
        if monitor.hasBattery && monitor.isPluggedIn {
            #expect(PillState(isCharging: monitor.onExternalPower, batteryPercent: monitor.percentage).idleCharge == monitor.percentage)
        }
    }

    @Test func batteryPowerModeParsingAndStatus() {
        let pmAuto = "System-wide power settings:\n powermode            0\n"
        let pmLow = " powermode            1\n"
        let pmHigh = " powermode            2\n"
        let legacyLow = " lowpowermode         1\n"

        #expect(BatteryMonitor.parsePowerMode(from: pmAuto)?.mode == .automatic)
        #expect(BatteryMonitor.parsePowerMode(from: pmAuto)?.supportsHighPower == true)
        #expect(BatteryMonitor.parsePowerMode(from: pmLow)?.mode == .lowPower)
        #expect(BatteryMonitor.parsePowerMode(from: pmHigh)?.mode == .highPower)
        #expect(BatteryMonitor.parsePowerMode(from: legacyLow)?.mode == .lowPower)
        #expect(BatteryMonitor.parsePowerMode(from: legacyLow)?.supportsHighPower == false)

        #expect(BatteryMonitor.formatStatus(plugged: true, charging: false, percentage: 100, timeToFullMinutes: 0, timeToEmptyMinutes: 0) == "Fully Charged")
        #expect(BatteryMonitor.formatStatus(plugged: true, charging: true, percentage: 64, timeToFullMinutes: 45, timeToEmptyMinutes: 0) == "Charging · 45m until full")
        #expect(BatteryMonitor.formatStatus(plugged: false, charging: false, percentage: 50, timeToFullMinutes: 0, timeToEmptyMinutes: 150) == "2h 30m remaining")
    }

    @Test func browserAndExternalMediaSourcesAppearInPillAndCover() throws {
        let icon = NSImage(size: NSSize(width: 32, height: 32))
        let media = MediaRemoteController(observeSystem: false)
        media.receiveExternalMedia(
            title: "Live Lo-Fi Stream",
            artist: "",
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            appIcon: icon,
            playing: true
        )
        #expect(media.state.hasMedia && media.state.isPlaying)
        #expect(media.state.sourceBundleID == "com.google.Chrome")
        #expect(media.state.sourceAppName == "Google Chrome")

        let model = ActivityModel(defaults: nil, media: media)
        #expect(model.compact.title == "Live Lo-Fi Stream")
        #expect(model.compact.art === icon)
        media.cover.observe(media.state, reduced: true)
        #expect(media.cover.face.art === icon)

        // Paused background Apple Music must not hijack an active browser session.
        let pausedMusic = MusicSnapshot(title: "Old Song", artist: "Artist", album: "", duration: 180, position: 10, playing: false, date: Date())
        media.receiveMusicSnapshot(.track(pausedMusic))
        #expect(media.state.title == "Live Lo-Fi Stream")
        #expect(media.state.sourceBundleID == "com.google.Chrome")
    }
}

extension ActivityTests {
    @Test func idleBatteryPreference() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func makeModel() -> ActivityModel {
            ActivityModel(defaults: defaults, media: MediaRemoteController(observeSystem: false))
        }
        let model = makeModel()
        #expect(!model.alwaysShowBattery)
        model.setIdleBattery(true)
        #expect(makeModel().compact.alwaysShowBattery)
        var state = PillState(batteryPercent: 78, alwaysShowBattery: true)
        #expect(state.idleCharge == 78 && !state.isCharging)
        #expect(state.changesPresentation(from: PillState(batteryPercent: 78)))
        for percent in [0, 78, 100] {
            state.batteryPercent = percent
            let pill = ActivityPill(state: state, height: 26).fitted(to: 42)
            #expect(try #require(pill.image()).size.width <= 42)
        }
        state.title = "Playing"
        #expect(state.idleCharge == nil)
        state.title = ""
        state.timer = "1:00"
        #expect(state.idleCharge == nil)
        #expect(PillState(alwaysShowBattery: true).idleCharge == nil)
        model.setIdleBattery(false)
        #expect(!makeModel().alwaysShowBattery)
    }

    @Test func welcomeLayout() throws {
        let model = ActivityModel(defaults: nil, media: MediaRemoteController(observeSystem: false))
        let root = WelcomeView(model: model, receipts: model.receipts, media: model.media) {}
        let host = NSHostingView(rootView: root)
        host.safeAreaRegions = []
        let size = host.fittingSize
        #expect(size.width == 536 && size.height < 680 && size.height > 400)
        if let path = ProcessInfo.processInfo.environment["WELCOME_PREVIEW"] {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}

extension ActivityTests {
    @Test func horizontalTrackSwipes() {
        for natural in [true, false] {
            let right: CGFloat = natural ? 20 : -20
            var swipe = TrackSwipe()
            swipe.begin()
            #expect(swipe.move(dx: right, dy: 1, natural: natural) == nil)
            #expect(swipe.move(dx: right, dy: 2, natural: natural) == .next)
            #expect(swipe.move(dx: right * 4, dy: 0, natural: natural) == nil)
            swipe.begin()
            #expect(swipe.move(dx: -right * 3, dy: 1, natural: natural) == .previous)
            swipe.begin()
            #expect(swipe.move(dx: 4, dy: 20, natural: natural) == nil)
            #expect(swipe.move(dx: 90, dy: 0, natural: natural) == nil)
            swipe.begin()
            #expect(swipe.move(dx: 40, dy: 30, natural: natural) == nil)
            swipe.end()
            #expect(swipe.move(dx: 90, dy: 0, natural: natural) == nil)
        }
    }
}

extension ActivityTests {
    @Test func hostedMenuBarSwipe() {
        var pill = PillSwipe()
        func move(_ t: Double, _ phase: NSEvent.Phase, _ x: CGFloat, momentum: Bool = false) -> PillSwipe.Action? {
            pill.sample(time: t, phase: phase, momentum: momentum, dx: x, dy: 0, natural: true)
        }
        #expect(move(0, .changed, 22) == nil)
        #expect(move(0.02, .changed, 21) == .next)
        #expect(move(0.04, .changed, 60) == nil)
        #expect(move(0.05, .ended, 0) == nil)
        #expect(move(0.07, [], 100, momentum: true) == nil)
        #expect(move(1, [], -23) == nil)
        #expect(move(1.02, [], -20) == .previous)
        #expect(move(1.1, [], -60) == nil)
        #expect(move(2, [], 50) == .next)
    }
}

extension ActivityTests {
    @Test func volumeSwipeLocksDirectionAndIgnoresMomentum() {
        for natural in [true, false] {
            var pill = PillSwipe()
            func move(_ t: Double, _ dx: CGFloat, _ up: CGFloat, momentum: Bool = false) -> PillSwipe.Action? {
                pill.sample(time: t, phase: [], momentum: momentum, dx: dx,
                            dy: natural ? -up : up, natural: natural)
            }
            #expect(move(0, 0, 7) == nil)
            #expect(move(0.01, 1, 5) == .volume(0.02))
            #expect(move(0.02, 0, 24) == .volume(0.04))
            #expect(move(0.03, 80, 0) == nil)
            #expect(move(0.04, 0, -12) == .volume(-0.02))
            #expect(move(0.05, 0, 80, momentum: true) == nil)
            #expect(move(1, 24, 24) == nil)
            #expect(move(2, 52, 0) != nil)
            #expect(move(2.01, 0, 100) == nil)
            #expect(move(3, 0, -400) == .volume(-0.06))
        }
    }
}

extension ActivityTests {
    @Test func independentGesturePreferences() throws {
        let suite = UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        func read() -> GesturePreferences { GesturePreferences(store) }
        #expect(read().resolve(.next) == .next)
        #expect(read().resolve(.volume(0.02)) == .volume(0.02))
        store.set(true, forKey: GesturePreferences.reverseTracksKey)
        #expect(read().resolve(.next) == .previous)
        #expect(read().resolve(.previous) == .next)
        #expect(read().resolve(.volume(0.02)) == .volume(0.02))
        store.set(false, forKey: GesturePreferences.tracksKey)
        store.set(true, forKey: GesturePreferences.reverseVolumeKey)
        #expect(read().resolve(.next) == nil)
        #expect(read().resolve(.volume(-0.02)) == .volume(0.02))
        store.set(false, forKey: GesturePreferences.volumeKey)
        store.set(true, forKey: GesturePreferences.tracksKey)
        #expect(read().resolve(.volume(0.02)) == nil)
        #expect(read().resolve(.next) == .previous)
    }
}

extension ActivityTests {
    @Test func skipRevealExpandsAndRetracts() throws {
        let state = PillState(title: "Night Drive")
        let base = try #require(ActivityPill(state: state, height: 26).image())
        var frames: [NSImage] = []
        for direction in [TrackSwipe.Action.previous, .next] {
            let cue = SkipReveal(direction: direction, start: 0)
            let widths = try [0.0, 0.1, 0.25, 0.7, 0.9].map { t in
                let pill = ActivityPill(state: state, height: 26, skipDirection: direction,
                                        skipProgress: cue.progress(at: t, reduced: false))
                let image = try #require(pill.image())
                if t == 0.25 { frames.append(image) }
                return image.size.width
            }
            #expect(widths[0] == base.size.width && widths[4] == widths[0])
            #expect(widths[0] < widths[1] && widths[1] < widths[2])
            #expect(widths[2] > widths[3] && widths[3] > widths[4])
            #expect(cue.progress(at: 0.05, reduced: true) == 1)
            #expect(cue.progress(at: 0.6, reduced: true) == 0)
        }
        #expect(frames.first?.tiffRepresentation != frames.last?.tiffRepresentation)
    }
}

@MainActor @Test func artworkPaletteIgnoresSmallBrightMarks() throws {
    func sample(_ base: NSColor) throws -> NSColor {
        let image = NSImage(size: NSSize(width: 100, height: 100))
        image.lockFocus()
        base.setFill()
        NSRect(x: 0, y: 0, width: 100, height: 100).fill()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        image.unlockFocus()
        return try #require(NSColor(ArtworkColorExtractor.extractAccent(from: image)).usingColorSpace(.sRGB))
    }
    let blue = try sample(NSColor(srgbRed: 0.19, green: 0.31, blue: 0.45, alpha: 1))
    #expect(blue.blueComponent > blue.greenComponent && blue.greenComponent > blue.redComponent)
    let gray = try sample(.darkGray)
    #expect(abs(gray.redComponent - gray.blueComponent) < 0.02)
}
