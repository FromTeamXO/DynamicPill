import AppKit
import Combine

@MainActor
final class AirDropController: NSObject, ObservableObject, NSSharingServiceDelegate {
    @Published private(set) var isPresenting = false
    @Published private(set) var message: String?
    lazy var icon = NSSharingService(named: .sendViaAirDrop)?.image
    @Published private(set) var status: AirDropStatus?
    private var service: NSSharingService?
    private var clearTask: Task<Void, Never>?

    func present(_ urls: [URL]) {
        guard !isPresenting else { return }
        clearTask?.cancel()
        message = nil
        status = nil
        isPresenting = true
        if urls.isEmpty {
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.title = "Choose files for AirDrop"
            panel.prompt = "Choose"
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = true
            panel.begin { [weak self] response in
                MainActor.assumeIsolated {
                    guard response == .OK else { self?.finish(nil); return }
                    self?.share(panel.urls)
                }
            }
        } else {
            share(urls)
        }
    }

    private func share(_ urls: [URL]) {
        guard !urls.isEmpty, urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
            finish("File unavailable")
            return
        }
        guard let picker = NSSharingService(named: .sendViaAirDrop),
              picker.canPerform(withItems: urls) else {
            finish("AirDrop unavailable")
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        status = .active
        service = picker
        picker.delegate = self
        // macOS presents the destination picker. Only the user chooses a recipient.
        picker.perform(withItems: urls)
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish("AirDrop complete", success: true)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        finish((error as NSError).code == NSUserCancelledError ? nil : "AirDrop failed")
    }

    private func finish(_ status: String?, success: Bool = false) {
        service?.delegate = nil
        service = nil
        isPresenting = false
        self.status = status == nil ? nil : (success ? .complete : .failed)
        message = status
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.message = nil; self?.status = nil }
        }
    }
}
