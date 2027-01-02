import AppKit
import AVFoundation
import Foundation

enum CameraPermissionState: String, Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
}

private final class CameraSessionWorker: @unchecked Sendable {
    nonisolated(unsafe) let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.dynamicpill.camera-mirror.session", qos: .userInitiated)
    private let stateLock = NSLock()
    private var desiredGeneration: UInt64 = 0

    init() {}

    func setDesiredGeneration(_ generation: UInt64) {
        stateLock.withLock {
            desiredGeneration = generation
        }
    }

    private func isCurrent(_ generation: UInt64) -> Bool {
        stateLock.withLock {
            desiredGeneration == generation
        }
    }

    func start(
        generation: UInt64,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.isCurrent(generation) else {
                self.teardownSessionLockedOnQueue()
                return
            }

            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)
                ?? AVCaptureDevice.default(for: .video)

            guard let device else {
                let err = NSError(
                    domain: "CameraMirror",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "No camera device available."]
                )
                completion(.failure(err))
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: device)
                guard self.isCurrent(generation) else {
                    self.teardownSessionLockedOnQueue()
                    return
                }

                self.session.beginConfiguration()
                if self.session.canSetSessionPreset(.medium) {
                    self.session.sessionPreset = .medium
                }
                for existing in self.session.inputs {
                    self.session.removeInput(existing)
                }
                guard self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    let err = NSError(
                        domain: "CameraMirror",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Unable to attach camera input."]
                    )
                    completion(.failure(err))
                    return
                }
                self.session.addInput(input)
                self.session.commitConfiguration()

                guard self.isCurrent(generation) else {
                    self.teardownSessionLockedOnQueue()
                    return
                }

                if !self.session.isRunning {
                    self.session.startRunning()
                }
                completion(.success(()))
            } catch {
                self.teardownSessionLockedOnQueue()
                completion(.failure(error))
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.teardownSessionLockedOnQueue()
        }
    }

    private func teardownSessionLockedOnQueue() {
        if session.isRunning {
            session.stopRunning()
        }
        if !session.inputs.isEmpty {
            session.beginConfiguration()
            for existing in session.inputs {
                session.removeInput(existing)
            }
            session.commitConfiguration()
        }
    }
}

/// Manages an opt-in pre-call camera mirror session with instantaneous LED teardown on close/sleep.
/// Never opens the camera or requests permission on init; 0% idle CPU when closed.
@MainActor
final class CameraMirrorController: ObservableObject {
    @Published private(set) var isOpen: Bool = false
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var permissionState: CameraPermissionState = .notDetermined
    @Published private(set) var errorMessage: String?

    var session: AVCaptureSession {
        worker.session
    }

    private let authStatusProvider: () -> CameraPermissionState
    private let startHardware: Bool
    private let worker = CameraSessionWorker()
    private var generation: UInt64 = 0
    nonisolated(unsafe) private var sleepObserver: NSObjectProtocol?

    init(
        authStatusProvider: @escaping () -> CameraPermissionState = CameraMirrorController.systemAuthStatus,
        startHardware: Bool = true
    ) {
        self.authStatusProvider = authStatusProvider
        self.startHardware = startHardware
        self.permissionState = authStatusProvider()
    }

    deinit {
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        worker.setDesiredGeneration(0)
        worker.stop()
    }

    nonisolated static func systemAuthStatus() -> CameraPermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        @unknown default:
            return .denied
        }
    }

    func toggle() {
        if isOpen {
            close()
        } else {
            open()
        }
    }

    func open() {
        guard !isOpen else { return }
        generation &+= 1
        let activeGeneration = generation
        errorMessage = nil

        let current = authStatusProvider()
        permissionState = current
        isOpen = true
        installSleepObserverIfNeeded()

        switch current {
        case .denied:
            isRunning = false
        case .authorized:
            beginCapture(generation: activeGeneration)
        case .notDetermined:
            guard startHardware else {
                isRunning = false
                return
            }
            Task { @MainActor [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, self.isOpen, self.generation == activeGeneration else { return }
                self.permissionState = granted ? .authorized : .denied
                if granted {
                    self.beginCapture(generation: activeGeneration)
                } else {
                    self.isRunning = false
                }
            }
        }
    }

    func close() {
        guard isOpen || isRunning else { return }
        generation &+= 1
        worker.setDesiredGeneration(generation)
        removeSleepObserver()
        isOpen = false
        isRunning = false
        errorMessage = nil
        worker.stop()
    }

    func openCameraSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func beginCapture(generation activeGeneration: UInt64) {
        guard startHardware else {
            isRunning = true
            return
        }
        worker.setDesiredGeneration(activeGeneration)
        worker.start(generation: activeGeneration) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self, self.isOpen, self.generation == activeGeneration else { return }
                switch result {
                case .success:
                    self.isRunning = true
                    self.errorMessage = nil
                case .failure(let error):
                    self.isRunning = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func installSleepObserverIfNeeded() {
        guard sleepObserver == nil else { return }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.close()
            }
        }
    }

    private func removeSleepObserver() {
        guard let sleepObserver else { return }
        NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        self.sleepObserver = nil
    }
}
