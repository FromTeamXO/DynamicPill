import AppKit
import SwiftUI

struct NotificationDropdownPayload: Equatable {
    let id: String
    let iconName: String
    let iconColor: Color
    let title: String
    let badgeText: String?
    let badgeColor: Color
    let isSymbolProgress: Bool

    init(
        id: String,
        iconName: String,
        iconColor: Color = .white,
        title: String,
        badgeText: String? = nil,
        badgeColor: Color = .secondary,
        isSymbolProgress: Bool = false
    ) {
        self.id = id
        self.iconName = iconName
        self.iconColor = iconColor
        self.title = title
        self.badgeText = badgeText
        self.badgeColor = badgeColor
        self.isSymbolProgress = isSymbolProgress
    }
}

@MainActor
final class NotificationDropdownState: ObservableObject {
    @Published var payload: NotificationDropdownPayload?
    @Published var isPresented: Bool = false
    var onTap: (() -> Void)?
}

@MainActor
final class NotificationDropdownOverlayController {
    private var panel: NSPanel?
    private let state = NotificationDropdownState()
    private var hideWorkItem: DispatchWorkItem?
    private var orderOutWorkItem: DispatchWorkItem?
    private(set) var currentPayloadID: String?
    private(set) var isVisible: Bool = false

    func show(
        payload: NotificationDropdownPayload,
        on screen: NSScreen,
        capsuleRect: CGRect,
        autoHideAfter duration: TimeInterval? = 2.6,
        onTap: (() -> Void)? = nil
    ) {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        orderOutWorkItem?.cancel()
        orderOutWorkItem = nil

        let cardWidth: CGFloat = 280
        let cardHeight: CGFloat = 54
        let spacing: CGFloat = 8
        let topPadding: CGFloat = 18

        let originX = min(
            max(capsuleRect.midX - cardWidth / 2, screen.frame.minX + 12),
            screen.frame.maxX - cardWidth - 12
        )
        let originY = capsuleRect.minY - cardHeight - spacing
        let frame = CGRect(x: originX, y: originY, width: cardWidth, height: cardHeight + topPadding)

        state.payload = payload
        state.onTap = onTap

        if let panel {
            panel.setFrame(frame, display: true)
            if !isVisible {
                panel.orderFrontRegardless()
            }
        } else {
            let p = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = false
            p.hidesOnDeactivate = false

            let host = NSHostingView(rootView: NotificationDropdownHostView(state: state))
            host.frame = CGRect(origin: .zero, size: frame.size)
            p.contentView = host
            p.orderFrontRegardless()
            self.panel = p
        }

        currentPayloadID = payload.id
        isVisible = true

        DispatchQueue.main.async { [weak self] in
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                self?.state.isPresented = true
            }
        }

        if let duration, duration > 0 {
            let work = DispatchWorkItem { [weak self] in
                self?.hide()
            }
            hideWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    func hide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        currentPayloadID = nil
        guard isVisible else { return }
        isVisible = false

        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            state.isPresented = false
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isVisible else { return }
            self.panel?.orderOut(nil)
        }
        orderOutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: work)
    }
}

private struct NotificationDropdownHostView: View {
    @ObservedObject var state: NotificationDropdownState

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if let payload = state.payload {
                NotificationDropdownCardView(
                    payload: payload,
                    onTap: { state.onTap?() }
                )
                .frame(height: 54)
                .scaleEffect(state.isPresented ? 1.0 : 0.86, anchor: .top)
                .offset(y: state.isPresented ? 0 : -16)
                .opacity(state.isPresented ? 1.0 : 0.0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct NotificationDropdownCardView: View {
    let payload: NotificationDropdownPayload
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    payload.iconColor.opacity(0.24),
                                    payload.iconColor.opacity(0.10)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 36, height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(payload.iconColor.opacity(0.42), lineWidth: 1)
                        )
                    Image(systemName: payload.iconName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(payload.iconColor)
                }

                Text(payload.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let badge = payload.badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(payload.badgeColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(payload.badgeColor.opacity(0.16))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .stroke(payload.badgeColor.opacity(0.35), lineWidth: 0.75)
                                )
                        )
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(red: 0.05, green: 0.06, blue: 0.08).opacity(0.96))
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.09),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    payload.iconColor.opacity(isHovered ? 0.50 : 0.36),
                                    Color.white.opacity(isHovered ? 0.22 : 0.10)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
