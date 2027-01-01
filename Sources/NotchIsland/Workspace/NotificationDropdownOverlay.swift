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
final class NotificationDropdownOverlayController {
    private var panel: NSPanel?
    private var hosting: NSHostingView<NotificationDropdownCardView>?
    private var hideWorkItem: DispatchWorkItem?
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

        let cardWidth: CGFloat = 264
        let cardHeight: CGFloat = 52
        let spacing: CGFloat = 8

        let originX = min(
            max(capsuleRect.midX - cardWidth / 2, screen.frame.minX + 12),
            screen.frame.maxX - cardWidth - 12
        )
        let originY = capsuleRect.minY - cardHeight - spacing
        let frame = CGRect(x: originX, y: originY, width: cardWidth, height: cardHeight)

        let view = NotificationDropdownCardView(
            payload: payload,
            onTap: {
                onTap?()
            }
        )

        if let panel, let hosting {
            hosting.rootView = view
            panel.setFrame(frame, display: true)
            if !isVisible {
                panel.alphaValue = 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.22
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1
                }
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

            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: frame.size)
            p.contentView = host
            p.alphaValue = 0
            p.orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                p.animator().alphaValue = 1
            }

            self.panel = p
            self.hosting = host
        }

        currentPayloadID = payload.id
        isVisible = true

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
        guard isVisible, let panel else { return }
        isVisible = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isVisible else { return }
                self.panel?.orderOut(nil)
            }
        })
    }
}

struct NotificationDropdownCardView: View {
    let payload: NotificationDropdownPayload
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(payload.iconColor.opacity(0.16))
                        .frame(width: 34, height: 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(payload.iconColor.opacity(0.32), lineWidth: 1)
                        )
                    Image(systemName: payload.iconName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(payload.iconColor)
                }

                Text(payload.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let badge = payload.badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(payload.badgeColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(payload.badgeColor.opacity(0.16))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .stroke(payload.badgeColor.opacity(0.3), lineWidth: 0.75)
                                )
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.95))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(isHovered ? 0.30 : 0.18),
                                        Color.white.opacity(0.06)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
