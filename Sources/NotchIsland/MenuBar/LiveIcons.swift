import SwiftUI

// Draw the dialog gauge in the reference's 90 × 46 coordinate space.
// The transparent gap around the bolt works over any frosted background.
struct BatteryGauge: View {
    let percent: Int
    let powered: Bool

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 90, y: size.height / 46)
            let shell = Path(roundedRect: CGRect(x: 2, y: 4, width: 78, height: 37),
                             cornerRadius: 10, style: .continuous)
            let silver = GraphicsContext.Shading.color(.white.opacity(0.56))
            context.stroke(shell, with: silver, lineWidth: 3.6)
            var cap = Path()
            cap.move(to: CGPoint(x: 85, y: 15.5))
            cap.addCurve(to: CGPoint(x: 85, y: 29.5),
                         control1: CGPoint(x: 91.6, y: 17), control2: CGPoint(x: 91.6, y: 28))
            cap.closeSubpath()
            context.fill(cap, with: silver)

            let charge = min(100, max(0, percent))
            let width = CGFloat(charge) * 0.68
            let tint: Color = powered ? Color(red: 0.18, green: 0.84, blue: 0.40)
                                      : (charge <= 20 ? .red : .white.opacity(0.9))
            let fill = Path(roundedRect: CGRect(x: 7, y: 9, width: width, height: 27),
                            cornerRadius: min(5.5, width / 2), style: .continuous)
            context.fill(fill, with: .color(tint))
            guard powered else { return }
            let bolt = Self.bolt
            context.blendMode = .destinationOut
            context.stroke(bolt, with: .color(.white),
                           style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            context.blendMode = .normal
            context.fill(bolt, with: .color(.white))
        }
        .frame(width: 30, height: 15.5)
        .accessibilityLabel(powered ? "Power connected" : "On battery")
    }

    private static let bolt: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 45.5, y: 1.7))
        path.addQuadCurve(to: CGPoint(x: 48.1, y: 3.1), control: CGPoint(x: 49.5, y: -1.8))
        path.addLine(to: CGPoint(x: 43.3, y: 18.3))
        path.addLine(to: CGPoint(x: 53.6, y: 18.3))
        path.addQuadCurve(to: CGPoint(x: 54.6, y: 21.1), control: CGPoint(x: 56.4, y: 18.3))
        path.addLine(to: CGPoint(x: 35.5, y: 43.8))
        path.addQuadCurve(to: CGPoint(x: 32.9, y: 42.4), control: CGPoint(x: 31.5, y: 47.5))
        path.addLine(to: CGPoint(x: 37.8, y: 27.2))
        path.addLine(to: CGPoint(x: 27.5, y: 27.2))
        path.addQuadCurve(to: CGPoint(x: 26.5, y: 24.4), control: CGPoint(x: 24.7, y: 27.2))
        path.closeSubpath()
        return path
    }()
}

struct BatteryReadout: View {
    let percent: Int
    let powered: Bool

    var body: some View {
        HStack(spacing: 5) {
            Text("\(percent)%").monospacedDigit()
            BatteryGauge(percent: percent, powered: powered)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.78))
        .accessibilityElement(children: .combine)
    }
}

struct CountdownMark: View {
    let fraction: CGFloat
    let paused: Bool
    var small = false

    var body: some View {
        let side: CGFloat = small ? 11 : 13
        let angle = Double(fraction) * 360
        ZStack {
            Circle().stroke(.orange.opacity(0.25), lineWidth: 1.8)
            Circle().trim(from: 0, to: fraction)
                .stroke(.orange, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if paused {
                Image(systemName: "pause.fill").font(.system(size: side * 0.58, weight: .bold))
            } else {
                Capsule().fill(.orange).frame(width: 1.6, height: side * 0.37)
                    .offset(y: -side * 0.14).rotationEffect(.degrees(angle))
                Circle().fill(.orange).frame(width: 2.5, height: 2.5)
            }
        }
        .frame(width: side, height: side).padding(1)
        .foregroundStyle(.orange)
        .accessibilityLabel(paused ? "Timer paused" : "Timer running")
    }
}

enum AirDropStatus: Equatable {
    case active, complete, failed
    var label: String {
        switch self {
        case .active: "AirDrop active"
        case .complete: "AirDrop complete"
        case .failed: "AirDrop failed"
        }
    }
}

struct TransferMark: View {
    let status: AirDropStatus
    let phase: Double
    var compact = false

    var body: some View {
        HStack(spacing: 7) {
            if !compact { AirDropMark() }
            ZStack {
                switch status {
                case .active:
                    Circle().stroke(.blue.opacity(0.3), lineWidth: 1.8)
                    Circle().trim(from: 0, to: 0.29)
                        .stroke(.blue, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                        .rotationEffect(.degrees(360 * phase - 90))
                    if compact { AirDropMark().scaleEffect(0.62) }
                case .complete, .failed:
                    Image(systemName: status == .complete ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(status == .complete ? Color.white : .red)
                }
            }.frame(width: 13, height: 13).padding(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.label)
    }
}
