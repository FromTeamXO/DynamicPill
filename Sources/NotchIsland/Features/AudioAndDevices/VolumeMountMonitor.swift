import AppKit
import Combine
import Foundation

struct MountedVolume: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let url: URL
    let isRemovable: Bool
    let isDiskImage: Bool
}

@MainActor
final class VolumeMountMonitor: ObservableObject {
    @Published private(set) var latestAlert: MountedVolume?
    @Published private(set) var isMonitoring = false

    private let center: NotificationCenter
    nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []
    private var dismissTask: Task<Void, Never>?

    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.center = center
    }

    deinit {
        for token in tokens {
            center.removeObserver(token)
        }
        dismissTask?.cancel()
    }

    func setMonitoringEnabled(_ enabled: Bool) {
        guard enabled != isMonitoring else { return }
        isMonitoring = enabled
        if enabled {
            startObserving()
        } else {
            stopObserving()
            dismissAlert()
        }
    }

    func dismissAlert() {
        dismissTask?.cancel()
        dismissTask = nil
        latestAlert = nil
    }

    func eject(_ volume: MountedVolume, completion: (@MainActor (Bool, String) -> Void)? = nil) {
        let url = volume.url
        Task { [weak self] in
            let result: (Bool, String) = await Task.detached(priority: .userInitiated) {
                do {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                    return (true, "Ejected \(volume.name)")
                } catch {
                    return (false, error.localizedDescription)
                }
            }.value
            guard let self else { return }
            if result.0 && self.latestAlert?.id == volume.id {
                self.dismissAlert()
            }
            completion?(result.0, result.1)
        }
    }

    private func startObserving() {
        guard tokens.isEmpty else { return }
        let mountToken = center.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            Task { @MainActor [weak self] in
                self?.handleMount(url)
            }
        }
        let unmountToken = center.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            Task { @MainActor [weak self] in
                if self?.latestAlert?.url == url {
                    self?.dismissAlert()
                }
            }
        }
        tokens = [mountToken, unmountToken]
    }

    private func stopObserving() {
        for token in tokens {
            center.removeObserver(token)
        }
        tokens.removeAll()
    }

    private func handleMount(_ url: URL) {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsInternalKey,
            .volumeIsLocalKey
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else { return }
        let isRemovable = values.volumeIsRemovable ?? false
        let isEjectable = values.volumeIsEjectable ?? false
        let isInternal = values.volumeIsInternal ?? true
        let isLocal = values.volumeIsLocal ?? true

        guard isLocal && (isRemovable || isEjectable || !isInternal) else { return }
        let name = values.volumeName ?? url.lastPathComponent
        let volume = MountedVolume(
            id: url.path,
            name: name.isEmpty ? "External Volume" : name,
            url: url,
            isRemovable: isRemovable,
            isDiskImage: !isRemovable && isEjectable
        )
        latestAlert = volume
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            if self?.latestAlert?.id == volume.id {
                self?.latestAlert = nil
            }
        }
    }
}
