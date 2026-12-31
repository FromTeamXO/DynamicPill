import AppKit
import SwiftUI

struct BriefStatus: Equatable {
    let symbol: String
    let text: String
    let color: Color
}

// A single status item. Shorten track names first and then fall back to
// icons in very narrow spaces. Never draw only part of a countdown.
enum PillOutlineMode: Equatable {
    case none
    case power
    case clock
}

struct BatteryBanner: Equatable {
    enum Kind: Equatable {
        case connected
        case disconnected
    }

    let kind: Kind
    let percentage: Int

    var fraction: CGFloat { CGFloat(min(100, max(0, percentage))) / 100 }
    var isConnected: Bool { kind == .connected }
}

struct PillState: Equatable {
    var title: String = ""
    var art: NSImage?
    var accent = ArtworkColorExtractor.defaultAccent
    var timer: String?
    var paused = false
    var stopwatch = false
    var mic = false
    var camera = false
    var transfer = false
    var powerConnected = false
    var isCharging = false
    var batteryBanner: BatteryBanner?
    var notice: BriefStatus?
    var iconsOnly = false
    var dense = false
    var hideBars = false
    var titleBudget: CGFloat = 90
    var batteryPercent: Int?
    var alwaysShowBattery = false
    var playerCount = 0
    var headphone: HeadphoneConnection?
    var transferStatus = AirDropStatus.active
    var timerFraction: CGFloat?
    var timerDuration: Double = 0
    var timerSample: TimeInterval = 0

    func countdown(at now: TimeInterval) -> CGFloat {
        guard let timerFraction else { return 1 }
        guard !paused, timerDuration > 0 else { return timerFraction }
        return max(0, timerFraction - min(1, max(0, now - timerSample)) / timerDuration)
    }

    // Countdown ticks and volume repeats should not restart layout transitions.
    func changesPresentation(from old: Self) -> Bool {
        headphone != old.headphone || title != old.title || hasAlbumColor != old.hasAlbumColor || accent != old.accent
            || timer?.count != old.timer?.count || paused != old.paused || stopwatch != old.stopwatch
            || mic != old.mic || camera != old.camera || transfer != old.transfer || transferStatus != old.transferStatus
            || isCharging != old.isCharging || (idleCharge == nil) != (old.idleCharge == nil)
            || (notice == nil) != (old.notice == nil)
    }

    var outlineMode: PillOutlineMode {
        if timer != nil { return .clock }
        if powerConnected || batteryBanner?.isConnected == true { return .power }
        return .none
    }

    var hasAlbumColor: Bool {
        showMusic && art != nil
    }
    var tight: Bool { dense || iconsOnly }
    var titleInset: CGFloat { tight || hasPrivacy || transfer ? 4 : 10 }

    var showMusic: Bool { !title.isEmpty }
    var hasPrivacy: Bool { mic || camera }
    // External power alone is not a foreground activity.
    var isIdle: Bool { headphone == nil && !showMusic && timer == nil && !hasPrivacy && !transfer && notice == nil }
    var idleCharge: Int? { isIdle && (isCharging || alwaysShowBattery) ? batteryPercent : nil }
    var showBars: Bool { showMusic && !hideBars }
    var nameLimit: CGFloat {
        if iconsOnly { return 0 }
        if dense { return titleBudget }
        if notice != nil && timer != nil { return 0 }
        let companions = [mic, camera, transfer, timer != nil, notice != nil, isCharging].filter { $0 }.count
        return min(titleBudget, [90, 74, 58, 40, 12, 10, 8, 8][companions])
    }
}

struct AirDropMark: View {
    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                let size = CGFloat(5 + i * 4)
                Circle().trim(from: 0.092, to: 0.908)
                    .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                    .rotationEffect(.degrees(90))
                    .frame(width: size, height: size)
            }
            Image(systemName: "triangle.fill")
                .font(.system(size: 5, weight: .bold)).offset(y: 5)
        }
        .frame(width: 15, height: 16)
        .foregroundStyle(Color(red: 0.28, green: 0.73, blue: 1))
        .accessibilityLabel("AirDrop")
    }
}

struct SkipReveal {
    let direction: TrackSwipe.Action
    let start: TimeInterval

    func progress(at now: TimeInterval, reduced: Bool) -> CGFloat {
        let elapsed = now - start
        guard elapsed >= 0, elapsed < 0.86 else { return 0 }
        if reduced { return elapsed < 0.48 ? 1 : 0 }
        let t = min(1, elapsed / 0.19, (0.86 - elapsed) / 0.29)
        return t * t * (3 - 2 * t)
    }
}

struct ActivityPill: View {
    var state: PillState
    var bars: [CGFloat] = [0,0,0,0,0]
    var height: CGFloat = 23
    var dropReveal: CGFloat = 0
    var opaque = false
    var reveal: CGFloat = 1
    var batteryReveal: CGFloat = 1
    var outlinePhase: Double = 0
    var compactState: PillState?
    var compression: CGFloat = 0
    var hoverTitleLimit: CGFloat?
    var outgoing: NSImage?
    var transitionProgress: CGFloat = 1
    var hoverPadding: CGFloat = 0
    var animationTime: TimeInterval = 0
    var titleExpandTime: TimeInterval = 0
    var powerHover: CGFloat = 0
    var coverFace: CoverFace?
    var skipDirection: TrackSwipe.Action?
    var skipProgress: CGFloat = 0
    var separateBars = false
    private var barPadding: CGFloat { state.tight ? 4 : (state.hasPrivacy || state.transfer ? 6 : 10) }
    private var coverSide: CGFloat { min(state.tight ? 14 : 18, height - 4) }
    var restingBarsX: CGFloat { (state.tight ? 5 : 8) + coverSide + barPadding }

    private var chargeReveal: CGFloat {
        max(state.isCharging ? powerHover : 0, state.batteryBanner == nil ? 0 : smoothBatteryReveal)
    }
    private var titleReveal: CGFloat { reveal * (1 - chargeReveal) }
    var titleLimit: CGFloat { state.iconsOnly ? (hoverTitleLimit ?? 0) : state.nameLimit }

    // Keep the user's Icons only setting independent of automatic crowding.
    // A deliberate hover can borrow spare room for the track in either mode.
    @MainActor func iconLayout(available: CGFloat) -> ActivityPill {
        var result = self
        result.state.iconsOnly = true
        result.state.hideBars = true
        result = result.fitted(to: available)
        guard result.state.showMusic, let width = result.image()?.size.width else { return result }
        let spare = floor(available - width - result.state.titleInset)
        result.hoverTitleLimit = spare >= 32 ? min(110, spare) : 0
        return result
    }

    private var smoothReveal: CGFloat {
        let t = min(1, max(0, reveal))
        return t * t * (3 - 2 * t)
    }

    private var smoothBatteryReveal: CGFloat {
        let t = min(1, max(0, batteryReveal))
        return t * t * (3 - 2 * t)
    }

    private var contents: some View {
        let innerBody = HStack(spacing: 0) {
            HStack(spacing: state.tight ? 3 : 7) {
                if let device = state.headphone {
                    HeadphoneBadge(device: device, compact: state.iconsOnly, dense: state.dense, progress: transitionProgress)
                } else if let percent = state.idleCharge {
                    if state.iconsOnly && state.alwaysShowBattery {
                        Text("\(percent)%").font(.system(size: 10, weight: .semibold).monospacedDigit())
                    } else if state.iconsOnly {
                        BatteryGauge(percent: percent, powered: state.isCharging)
                    } else {
                        BatteryReadout(percent: percent, powered: state.isCharging)
                    }
                } else if state.isIdle && !state.isCharging {
                    Image(systemName: "waveform")
                        .font(.system(size: state.tight ? 12 : 13.5, weight: .semibold))
                        .frame(width: 16 * (1 - chargeReveal))
                        .clipped()
                        .opacity(1 - chargeReveal)
                }
                if state.showMusic {
                    HStack(spacing: 0) {
                        let side = coverSide
                        CoverTile(face: coverFace ?? CoverFace(art: state.art), side: side,
                                  radius: min(6, side * 0.34), tint: state.accent)
                            .overlay(alignment: .bottomTrailing) {
                                if state.playerCount > 1 {
                                    Text(String(min(99, state.playerCount)))
                                        .font(.system(size: 8, weight: .bold, design: .rounded))
                                        .foregroundStyle(.black)
                                        .frame(minWidth: 11, minHeight: 11)
                                        .background(.white, in: Capsule())
                                        .offset(x: 3, y: 2)
                                }
                            }
                        if titleLimit > 0 && titleReveal > 0 {
                            let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
                            let natural = ceil((state.title as NSString).size(withAttributes: [.font: font]).width) + 1
                            let width = min(titleLimit, natural)
                            let revealedWidth = round(width * titleReveal * 2) / 2
                            let padLead = round(state.titleInset * titleReveal * 2) / 2
                            let overflow = max(0, natural - width)
                            let rollOffset = pillRollOffset(overflow: overflow)
                            let edgeFade = rollOffset < -0.5 ? 0.08 : 0.0
                            Text(state.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .offset(x: rollOffset - 10 * (1 - smoothReveal))
                                .frame(width: width, alignment: .leading)
                                .frame(width: revealedWidth, alignment: .leading)
                                .clipped()
                                .mask(LinearGradient(stops: [
                                    .init(color: .white.opacity(edgeFade > 0 ? 0 : 1), location: 0),
                                    .init(color: .white, location: edgeFade),
                                    .init(color: .white, location: 0.78),
                                    .init(color: .white.opacity(overflow > 0 && titleReveal > 0.9 ? 0.15 : pow(smoothReveal, 3)), location: 1)
                                ], startPoint: .leading, endPoint: .trailing))
                                .opacity(0.98 * smoothReveal * (1 - chargeReveal))
                                .padding(.leading, padLead)
                        }
                        if state.showBars {
                            WaveformView(bars: bars, compact: true, height: 13, width: 1.6)
                                .opacity(separateBars ? 0 : 1)
                                .padding(.leading, barPadding)
                        }
                    }
                }
                if let timer = state.timer {
                    if state.showMusic && !state.tight { rule }
                    HStack(spacing: state.tight ? 2 : 5) {
                        if state.stopwatch || state.timerFraction == nil {
                            Image(systemName: state.paused ? "pause.circle.fill" : state.stopwatch ? "stopwatch" : "timer")
                                .font(.system(size: state.tight ? 12 : 13.5, weight: .semibold))
                        } else {
                            CountdownMark(fraction: state.countdown(at: animationTime), paused: state.paused, small: state.tight)
                        }
                        if !state.iconsOnly {
                            Text(timer)
                                .font(.system(size: state.tight ? 11 : 13.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .fixedSize()
                        }
                    }
                    .foregroundStyle(Color(red: 1, green: 0.61, blue: 0.055))
                }
                if state.hasPrivacy || state.transfer {
                    if !state.tight && (state.showMusic || state.timer != nil) { rule }
                    HStack(spacing: state.tight ? 3 : 6) {
                        if state.mic {
                            Image(systemName: "mic.fill").font(.system(size: state.tight ? 10 : 13.5, weight: .semibold))
                                .foregroundStyle(Color(red: 1, green: 0.61, blue: 0.17))
                        }
                        if state.camera {
                            Image(systemName: "video.fill").font(.system(size: state.tight ? 10 : 12.5, weight: .semibold))
                                .foregroundStyle(Color(red: 0.17, green: 0.87, blue: 0.43))
                        }
                        if state.transfer {
                            TransferMark(status: state.transferStatus,
                                         phase: (animationTime / 1.25).truncatingRemainder(dividingBy: 1),
                                         compact: state.tight || (state.hasPrivacy && state.timer != nil && state.showMusic))
                        }
                    }
                }
                if let notice = state.notice {
                    HStack(spacing: 4) {
                        Image(systemName: notice.symbol)
                        if !state.iconsOnly && !notice.text.isEmpty { Text(notice.text).monospacedDigit() }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(notice.color)
                }
            }
            if state.idleCharge == nil && (state.isCharging || chargeReveal > 0) {
                let hasActivity = !state.isIdle
                let spacing = state.isCharging ? 1 : chargeReveal
                if hasActivity && !state.tight {
                    rule.padding(.horizontal, 7 * spacing).opacity(spacing)
                } else if hasActivity {
                    Color.clear.frame(width: 3 * spacing, height: 1)
                }
                if chargeReveal > 0, let percent = state.batteryBanner?.percentage ?? state.batteryPercent {
                    let label = "\(percent)%"
                    let size: CGFloat = state.tight ? 11 : 12.5
                    let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
                    let width = ceil((label as NSString).size(withAttributes: [.font: font]).width) + 1
                    Text(label).font(.system(size: size, weight: .semibold).monospacedDigit())
                        .fixedSize().foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.55), radius: 1, y: 0.5)
                        .frame(width: width * chargeReveal, alignment: .trailing)
                        .clipped().opacity(chargeReveal)
                        .padding(.trailing, state.isCharging ? chargeReveal * 3 : 0)
                }
                if state.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: state.tight ? 11 : 13, weight: .semibold))
                        .foregroundStyle(state.batteryBanner != nil && chargeReveal > 0.5 ? Color.white : Color(red: 0.24, green: 0.92, blue: 0.50))
                        .frame(width: hasActivity ? (state.tight ? 11 : 13) : 18)
                        .accessibilityLabel("Power connected")
                }
            }
        }
        return innerBody
            .foregroundStyle(.white)
            .padding(.leading, state.tight ? 5 : 8)
            .padding(.trailing, state.tight ? 5 : 8)
            .frame(height: height)
            .fixedSize()
    }

    @ViewBuilder private var presentation: some View {
        if let compactState, compression > 0 {
            let icons = ActivityPill(state: compactState, bars: bars, height: height,
                                     reveal: reveal, batteryReveal: batteryReveal,
                                     hoverTitleLimit: hoverTitleLimit, animationTime: animationTime,
                                     powerHover: powerHover, coverFace: coverFace)
            if compression >= 1 {
                icons.contents
            } else {
                PillWidthTransition(progress: compression) {
                    contents.opacity(max(0, 1 - compression * 1.7))
                    icons.contents.opacity(min(1, compression * 1.3))
                }
                .clipped()
            }
        } else {
            contents
        }
    }

    @ViewBuilder private var changingContents: some View {
        if let outgoing, transitionProgress < 1 {
            PillWidthTransition(progress: transitionProgress) {
                Image(nsImage: outgoing).fixedSize().opacity(1 - transitionProgress)
                presentation.opacity(transitionProgress)
            }
            .clipShape(Capsule())
        } else {
            presentation
        }
    }

    private func skipButton(_ direction: TrackSwipe.Action) -> some View {
        let diameter = max(14, height - 6)
        return Image(systemName: direction == .next ? "forward.fill" : "backward.fill")
            .font(.system(size: diameter * 0.48, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: diameter, height: diameter)
            .background(.white.opacity(0.95), in: Circle())
            .scaleEffect(0.68 + 0.32 * skipProgress)
            .opacity(skipProgress)
            .frame(width: (diameter + 5) * skipProgress)
            .clipped()
    }

    var body: some View {
        HStack(spacing: 0) {
            if skipDirection == .previous && skipProgress > 0 { skipButton(.previous) }
            changingContents
                .padding(.horizontal, hoverPadding * smoothReveal)
            if skipDirection == .next && skipProgress > 0 { skipButton(.next) }
        }
        .fixedSize()
            .background {
                let colors = pillColors
                Capsule().fill(colors.base
                    .opacity(opaque ? 1 : (state.hasAlbumColor ? 0.90 - 0.08 * reveal : 0.80 - 0.10 * reveal)))
                if let glow = colors.glow {
                    Capsule().fill(LinearGradient(
                        colors: [glow.opacity(0.62 + 0.08 * reveal), glow.opacity(0.19), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                }
                if let battery = state.batteryBanner, smoothBatteryReveal > 0 {
                    GeometryReader { box in
                        let width = box.size.width * battery.fraction * smoothBatteryReveal
                        let top = battery.isConnected ? Color(red: 0.12, green: 0.72, blue: 0.35) : Color(white: 0.48)
                        let bottom = battery.isConnected ? Color(red: 0.04, green: 0.48, blue: 0.23) : Color(white: 0.30)
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color(white: 0.20))
                            Rectangle().fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
                                .frame(width: width)
                        }
                        .clipShape(Capsule())
                        .opacity(smoothBatteryReveal)
                    }
                }
                Capsule().fill(LinearGradient(colors: [.white.opacity(0.045 + 0.045 * smoothReveal), .clear],
                                               startPoint: .top, endPoint: .bottom))
            }
            .overlay { outlineOverlay }
            .overlay {
                Capsule().fill(.cyan.opacity(0.22 * dropReveal))
                    .overlay(Capsule().strokeBorder(.cyan.opacity(0.96 * dropReveal), lineWidth: 1.5))
            }
            .environment(\.colorScheme, .dark)
    }

    private var pillColors: (base: Color, glow: Color?) {
        guard state.hasAlbumColor,
              let srgb = NSColor(state.accent).usingColorSpace(.sRGB) else {
            return (Color(red: 0.025, green: 0.048, blue: 0.067), nil)
        }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        srgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let saturation = min(0.86, Double(s) * 0.98)
        let base = Color(hue: Double(h), saturation: saturation * 0.78, brightness: 0.155)
        let glow = Color(hue: Double(h), saturation: saturation, brightness: 0.42 + Double(b) * 0.10)
        return (base, glow)
    }

    @ViewBuilder
    private var outlineOverlay: some View {
        switch state.outlineMode {
        case .none:
            let tint = state.hasAlbumColor
                ? state.accent.opacity(0.28 + 0.10 * reveal)
                : .white.opacity(0.15 + 0.11 * reveal)
            Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.32), tint, .white.opacity(0.09), tint],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7)
        case .power, .clock:
            let accent = state.outlineMode == .clock
                ? Color(red: 1.0, green: 0.60, blue: 0.12)
                : Color(red: 0.22, green: 0.84, blue: 0.48)
            let pulse = 0.5 + 0.5 * sin(outlinePhase * 2 * .pi)
            ZStack {
                Capsule()
                    .strokeBorder(accent.opacity(0.24 + 0.14 * pulse), lineWidth: 0.85)
                Capsule()
                    .strokeBorder(
                        AngularGradient(
                            gradient: Gradient(stops: [
                                .init(color: accent.opacity(0.06), location: 0.0),
                                .init(color: accent.opacity(0.54), location: 0.20),
                                .init(color: accent.opacity(0.66), location: 0.26),
                                .init(color: accent.opacity(0.54), location: 0.32),
                                .init(color: accent.opacity(0.06), location: 0.52),
                                .init(color: accent.opacity(0.06), location: 1.0)
                            ]),
                            center: .center,
                            angle: .degrees(outlinePhase * 360)
                        ),
                        lineWidth: 0.95
                    )
            }
        }
    }

    private func pillRollOffset(overflow: CGFloat) -> CGFloat {
        guard overflow > 1, animationTime > 0, titleReveal >= 0.85 else { return 0 }
        let elapsed = max(0, animationTime - titleExpandTime)
        let hold = 0.65
        let travel = max(0.8, Double(overflow) / 28.0)
        let cycle = hold * 2 + travel * 2
        let t = elapsed.truncatingRemainder(dividingBy: cycle)
        let ease: (Double) -> CGFloat = { u in
            let c = min(1, max(0, u))
            return CGFloat(c * c * (3 - 2 * c))
        }
        if t < hold { return 0 }
        if t < hold + travel { return -overflow * ease((t - hold) / travel) }
        if t < hold * 2 + travel { return -overflow }
        return -overflow * (1 - ease((t - hold * 2 - travel) / travel))
    }

    private var rule: some View {
        Capsule().fill(.white.opacity(0.25)).frame(width: 0.75, height: 11)
    }

    // Resolve the actual SF font widths once when the activities or available
    // space change. Never crop text or draw a partial countdown under the camera.
    @MainActor func fitted(to available: CGFloat) -> ActivityPill {
        var candidate = self
        func width() -> CGFloat { candidate.image()?.size.width ?? 0 }
        if state.idleCharge != nil {
            if width() > available { candidate.state.iconsOnly = true }
            return candidate
        }
        let needsTitle = state.showMusic && !state.iconsOnly && state.titleBudget > 0 && state.nameLimit < 28
        if !needsTitle && width() <= available { return candidate }
        // Trim or fold the expandable song title before tightening padding or dropping elements.
        if state.showMusic && !state.iconsOnly && state.titleBudget > 0 {
            candidate.state.titleBudget = 0
            let baseWidth = width()
            let spare = available - baseWidth - state.titleInset
            if spare >= 28 && !needsTitle {
                candidate.state.titleBudget = min(90, floor(spare))
                if width() <= available { return candidate }
                candidate.state.titleBudget = 0
            }
            // Tightening the spacing frees room for the hover label even
            // when timer, privacy indicators and a transfer are all present.
            candidate.state.dense = true
            let denseSpare = floor(available - width() - candidate.state.titleInset)
            if denseSpare >= 28 {
                candidate.state.titleBudget = min(state.titleBudget, denseSpare)
                if width() <= available { return candidate }
                candidate.state.titleBudget = 0
            }
        }
        candidate.state.dense = true
        if width() <= available { return candidate }
        candidate.state.notice = nil
        // Keep active privacy indicators ahead of timer digits and secondary crowding.
        if candidate.state.timer != nil && !state.iconsOnly {
            if candidate.state.hasPrivacy || candidate.state.transfer {
                if width() * 0.90 > available { candidate.state.hideBars = true }
            }
            if width() * 0.90 > available { candidate.state.transfer = false }
            if width() * 0.90 > available { candidate.state.isCharging = false }
            if width() * 0.90 > available { candidate.state.hideBars = true }
            if width() * 0.90 > available && candidate.state.hasPrivacy { candidate.state.title = "" }
        }
        if width() * 0.90 > available { candidate.state.iconsOnly = true }
        if width() * 0.90 > available { candidate.state.hideBars = true }
        // Extremely narrow spaces show a single activity or a privacy cluster.
        // The accessible label and the panel always include the complete list.
        if width() * 0.90 > available && candidate.state.hasPrivacy {
            candidate.state.title = ""
            candidate.state.timer = nil
        }
        if width() * 0.90 > available { candidate.state.transfer = false }
        if width() * 0.90 > available { candidate.state.isCharging = false }
        if width() * 0.90 > available { candidate.state.title = "" }
        return candidate
    }

    @MainActor func image(scale: CGFloat = 2) -> NSImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = scale
        guard let cg = renderer.cgImage else { return nil }
        let result = NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
        result.isTemplate = false
        return result
    }
}

extension PillState {
    func containsPower(at trailingDistance: CGFloat, expanded: Bool) -> Bool {
        guard isCharging && batteryPercent != nil else { return false }
        // The idle readout already shows the number. Let normal panel hover run.
        guard !isIdle else { return false }
        let edge: CGFloat = tight ? 18 : 25
        let extra: CGFloat = expanded ? (batteryPercent == 100 ? 40 : 32) : 0
        return trailingDistance >= -2 && trailingDistance <= edge + extra
    }
}

private struct HeadphoneBadge: View {
    let device: HeadphoneConnection
    let compact: Bool
    let dense: Bool
    let progress: CGFloat

    var body: some View {
        HStack(spacing: compact ? 3 : 6) {
            Image(systemName: device.symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: compact ? 13 : 15, weight: .medium))
                .foregroundStyle(.white)
                .scaleEffect(0.86 + progress * 0.14)
                .frame(width: compact ? 17 : 21)
            if !compact {
                Text(verbatim: device.name)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: dense ? 65 : 108, alignment: .leading)
            }
            if let percent = device.battery {
                let tint: Color = device.lowBattery ? .red : percent <= 30 ? .orange : .green
                if !compact {
                    Text("\(percent)%").monospacedDigit().foregroundStyle(tint)
                }
                ZStack {
                    Circle().stroke(tint.opacity(0.25), lineWidth: 2)
                    Circle().trim(from: 0, to: CGFloat(percent)/100 * progress)
                        .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }.frame(width: 12, height: 12)
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .accessibilityLabel(device.label)
    }
}
