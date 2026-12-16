import AppKit
import CoreAudio

// Read Core Audio's input-usage flags. No capture session, tap or audio buffers.
enum MicrophoneActivity {
    private static func ids(_ selector: AudioObjectPropertySelector) -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        let stride = MemoryLayout<AudioObjectID>.stride
        guard size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return nil }
        return Array(list.prefix(Int(size) / stride))
    }

    private static func read(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    @MainActor
    static func currentUser() -> String? {
        if #available(macOS 14.2, *), let processes = ids(kAudioHardwarePropertyProcessObjectList) {
            var apps = Set<String>()
            for process in processes where read(process, kAudioProcessPropertyIsRunningInput) == 1 {
                guard let pid = read(process, kAudioProcessPropertyPID), pid > 0 else { continue }
                let id = pid_t(bitPattern: pid)
                let app = NSRunningApplication(processIdentifier: id)
                var buffer = [CChar](repeating: 0, count: 256)
                let count = proc_name(id, &buffer, UInt32(buffer.count))
                let processName = count > 0 ? String(decoding: buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : ""
                let name = app?.localizedName ?? processName
                guard isClient(name: name, identifier: app?.bundleIdentifier ?? processName) else { continue }
                apps.insert(name)
            }
            return apps.isEmpty ? nil : apps.sorted().joined(separator: ", ")
        }
        return nil
    }

    static func isClient(name: String, identifier: String) -> Bool {
        let source = (name + " " + identifier).lowercased()
        return identifier != "com.dev.NotchIsland" && name != "NotchIsland" && name != "Dynamic Pill" && !name.isEmpty && !["corespeech", "siri", "voicetrigger", "assistantd",
            "coreaudiod", "audiomxd", "speechrecognitiond", "soundanalysisd"].contains(where: source.contains)
    }
}
