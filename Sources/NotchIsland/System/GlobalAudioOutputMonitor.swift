import CoreAudio
import Foundation

/// Event-driven global CoreAudio output activity monitor.
/// Uses ONLY public property listeners (`kAudioHardwarePropertyDefaultOutputDevice`,
/// `kAudioDevicePropertyDeviceIsRunningSomewhere`, `kAudioDevicePropertyMute`) —
/// ZERO microphone permission, ZERO ScreenCaptureKit, ZERO purple dot, ZERO polling timers.
@MainActor
final class GlobalAudioOutputMonitor: ObservableObject {
    nonisolated static let defaultOffDebounceSeconds: TimeInterval = 0.45

    @Published private(set) var isAudioOutputActive: Bool = false

    private let observeSystem: Bool
    private let offDebounceSeconds: TimeInterval
    private let listenerBox = AudioListenerBox()
    private var isStarted = false
    nonisolated(unsafe) private var offDebounceTask: Task<Void, Never>?

    init(
        observeSystem: Bool = true,
        offDebounceSeconds: TimeInterval = defaultOffDebounceSeconds
    ) {
        self.observeSystem = observeSystem
        self.offDebounceSeconds = max(0, offDebounceSeconds.isFinite ? offDebounceSeconds : Self.defaultOffDebounceSeconds)
    }

    deinit {
        offDebounceTask?.cancel()
        offDebounceTask = nil
        listenerBox.removeAll()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        guard observeSystem else { return }

        let defaultDeviceBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                self.rebindCurrentOutputDevice()
            }
        }
        listenerBox.registerDefaultDeviceListener(defaultDeviceBlock)
        rebindCurrentOutputDevice()
    }

    func stop() {
        isStarted = false
        offDebounceTask?.cancel()
        offDebounceTask = nil
        listenerBox.removeAll()
        if isAudioOutputActive {
            isAudioOutputActive = false
        }
    }

    func ingestRunningState(_ running: Bool, isMuted: Bool = false) {
        let effective = running && !isMuted
        if effective {
            offDebounceTask?.cancel()
            offDebounceTask = nil
            if !isAudioOutputActive {
                isAudioOutputActive = true
            }
            return
        }

        guard isAudioOutputActive else {
            offDebounceTask?.cancel()
            offDebounceTask = nil
            return
        }

        if offDebounceSeconds <= 0 {
            offDebounceTask?.cancel()
            offDebounceTask = nil
            isAudioOutputActive = false
            return
        }

        guard offDebounceTask == nil else { return }
        let delay = offDebounceSeconds
        offDebounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.offDebounceTask = nil
            if self.isAudioOutputActive {
                self.isAudioOutputActive = false
            }
        }
    }

    // MARK: - CoreAudio Binding

    private func rebindCurrentOutputDevice() {
        let deviceID = Self.defaultOutputDeviceID()
        listenerBox.replaceDeviceListeners(deviceID: deviceID) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                self.refreshCurrentDeviceState()
            }
        }
        refreshCurrentDeviceState()
    }

    private func refreshCurrentDeviceState() {
        guard let deviceID = listenerBox.currentDeviceID else {
            ingestRunningState(false, isMuted: false)
            return
        }
        let running = Self.isDeviceRunningSomewhere(deviceID)
        let muted = Self.isDeviceMuted(deviceID)
        ingestRunningState(running, isMuted: muted)
    }

    nonisolated private static func defaultOutputDeviceID() -> AudioObjectID {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : AudioObjectID(kAudioObjectUnknown)
    }

    nonisolated private static func isDeviceRunningSomewhere(_ deviceID: AudioObjectID) -> Bool {
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &running)
        return status == noErr && running != 0
    }

    nonisolated private static func isDeviceMuted(_ deviceID: AudioObjectID) -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var outputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &outputAddress),
           AudioObjectGetPropertyData(deviceID, &outputAddress, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        var globalAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &globalAddress),
           AudioObjectGetPropertyData(deviceID, &globalAddress, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return false
    }
}

/// Thread-safe holder for CoreAudio listener blocks so `deinit` and `stop()` remove every
/// registered listener cleanly under Swift 6 strict concurrency.
private final class AudioListenerBox: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.dynamicpill.global-audio-output", qos: .utility)
    private let lock = NSLock()
    private var defaultDeviceBlock: AudioObjectPropertyListenerBlock?
    private var deviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var runningBlock: AudioObjectPropertyListenerBlock?
    private var muteBlock: AudioObjectPropertyListenerBlock?
    private var muteScope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput

    var currentDeviceID: AudioObjectID? {
        lock.withLock {
            deviceID == AudioObjectID(kAudioObjectUnknown) ? nil : deviceID
        }
    }

    func registerDefaultDeviceListener(_ block: @escaping AudioObjectPropertyListenerBlock) {
        removeDefaultDeviceListener()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            queue,
            block
        )
        if status == noErr {
            lock.withLock {
                defaultDeviceBlock = block
            }
        }
    }

    func replaceDeviceListeners(deviceID newID: AudioObjectID, block: @escaping AudioObjectPropertyListenerBlock) {
        removeDeviceListeners()
        guard newID != AudioObjectID(kAudioObjectUnknown) else { return }

        var runningAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var addedRunning: AudioObjectPropertyListenerBlock?
        if AudioObjectHasProperty(newID, &runningAddr),
           AudioObjectAddPropertyListenerBlock(newID, &runningAddr, queue, block) == noErr {
            addedRunning = block
        }

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var addedMute: AudioObjectPropertyListenerBlock?
        var muteScope = kAudioDevicePropertyScopeOutput
        if AudioObjectHasProperty(newID, &muteAddr),
           AudioObjectAddPropertyListenerBlock(newID, &muteAddr, queue, block) == noErr {
            addedMute = block
        } else {
            var globalMuteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectHasProperty(newID, &globalMuteAddr),
               AudioObjectAddPropertyListenerBlock(newID, &globalMuteAddr, queue, block) == noErr {
                addedMute = block
                muteScope = kAudioObjectPropertyScopeGlobal
            }
        }

        lock.withLock {
            deviceID = newID
            runningBlock = addedRunning
            muteBlock = addedMute
            self.muteScope = muteScope
        }
    }

    func removeAll() {
        removeDeviceListeners()
        removeDefaultDeviceListener()
    }

    private func removeDefaultDeviceListener() {
        let block = lock.withLock { () -> AudioObjectPropertyListenerBlock? in
            let existing = defaultDeviceBlock
            defaultDeviceBlock = nil
            return existing
        }
        guard let block else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            queue,
            block
        )
    }

    private func removeDeviceListeners() {
        let snapshot = lock.withLock { () -> (AudioObjectID, AudioObjectPropertyListenerBlock?, AudioObjectPropertyListenerBlock?, AudioObjectPropertyScope) in
            let result = (deviceID, runningBlock, muteBlock, muteScope)
            deviceID = AudioObjectID(kAudioObjectUnknown)
            runningBlock = nil
            muteBlock = nil
            muteScope = kAudioDevicePropertyScopeOutput
            return result
        }
        guard snapshot.0 != AudioObjectID(kAudioObjectUnknown) else { return }

        if let runningBlock = snapshot.1 {
            var runningAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(snapshot.0, &runningAddr, queue, runningBlock)
        }
        if let muteBlock = snapshot.2 {
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: snapshot.3,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(snapshot.0, &muteAddr, queue, muteBlock)
        }
    }
}
