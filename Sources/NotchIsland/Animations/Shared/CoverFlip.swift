import SwiftUI
import QuartzCore

struct CoverFace {
    let art: NSImage?
    var angle: Double = 0

    static func turn(from: NSImage?, to: NSImage?, progress: Double) -> Self {
        let t = min(1, max(0, progress))
        let degrees = 180 * t * t * (3 - 2 * t)
        return t < 0.5 ? Self(art: from, angle: degrees) : Self(art: to, angle: degrees - 180)
    }
}

// One display-link clock drives the menu bar, preview and full-size player.
@MainActor
final class CoverAnimator: ObservableObject {
    @Published private(set) var face = CoverFace(art: nil)
    @Published private(set) var running = false
    private var track: [String] = []
    private var previous: NSImage?
    private var incoming: NSImage?
    private var start = 0.0
    private var waiting = false

    func observe(_ state: NowPlayingState, reduced: Bool, now: Double = CACurrentMediaTime()) {
        let next = state.hasMedia ? [state.sourceBundleID, state.title, state.artist] : []
        let resolvedArtwork = state.artwork ?? state.sourceAppIcon
        let changed = track != next
        guard changed || incoming !== resolvedArtwork || (running && reduced) else { return }
        let turn = changed && !track.isEmpty && !next.isEmpty
        track = next
        incoming = resolvedArtwork
        if reduced || next.isEmpty || (changed && !turn) {
            finish()
        } else if turn {
            previous = face.art
            // Music often announces a title before returning its cover.
            waiting = incoming == nil && previous != nil
            start = now + (waiting ? 0.40 : 0)
            face = CoverFace(art: previous)
            running = true
        } else if running {
            if waiting && incoming != nil {
                start = min(start, now)
                waiting = false
            }
        } else {
            finish()
        }
    }

    func advance(at now: Double) {
        guard running, now >= start else { return }
        waiting = false
        let t = (now - start) / 0.52
        if t >= 1 { finish(); return }
        face = .turn(from: previous, to: incoming, progress: t)
    }

    func finish() {
        previous = nil
        waiting = false
        face = CoverFace(art: incoming)
        if running { running = false }
    }
}

struct CoverTile: View {
    let face: CoverFace
    let side: CGFloat
    let radius: CGFloat
    let tint: Color
    var large = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if let image = face.art {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                if large { shape.fill(.white.opacity(0.14)) }
                Image(systemName: "music.note").font(.system(size: large ? side / 2 : 11, weight: .semibold))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { if large { shape.strokeBorder(.white.opacity(0.12)) } }
        .brightness(-0.18 * abs(face.angle) / 90)
        .rotation3DEffect(.degrees(face.angle), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
        .transaction { $0.animation = nil }
    }
}

struct PlayerCover: View {
    @ObservedObject var animator: CoverAnimator
    var body: some View {
        CoverTile(face: animator.face, side: 55, radius: 15, tint: .white.opacity(0.7), large: true)
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }
}
