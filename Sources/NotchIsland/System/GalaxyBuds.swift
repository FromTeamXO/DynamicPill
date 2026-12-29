import SwiftUI
import CoreBluetooth
import IOBluetooth

// Samsung modern SPP extended status (GalaxyBudsClient, ExtendedStatusUpdateDecoder).
struct BudsLevels: Equatable {
    let left, right, enclosure: Int?
    var lowest: Int? { [left, right].compactMap { $0 }.min() }

    static func consume(_ bytes: inout [UInt8]) -> Self? {
        while bytes.count >= 7 {
            guard bytes[0] == 0xfd else { bytes.removeFirst(); continue }
            let size = Int(bytes[1]) + Int(bytes[2] & 3) * 256
            guard size >= 3 else { bytes.removeFirst(); continue }
            guard bytes.count >= size + 4 else { break }
            guard bytes[size+3] == 0xdd else { bytes.removeFirst(); continue }
            let packet = Array(bytes.prefix(size+4))
            bytes.removeFirst(size+4)
            guard packet[3] == 0x61, size >= 11, packet[2] & 0x20 == 0 else { continue }
            var crc: UInt16 = 0
            for byte in packet[3...size] {
                crc ^= UInt16(byte) << 8
                for _ in 0..<8 { crc = (crc << 1) ^ (crc & 0x8000 == 0 ? 0 : 0x1021) }
            }
            guard crc == UInt16(packet[size+1]) | UInt16(packet[size+2]) << 8 else { continue }
            func level(_ offset: Int) -> Int? {
                let raw = packet[4+offset]
                return raw <= 100 ? Int(raw) : nil
            }
            return Self(left: level(2), right: level(3), enclosure: level(7))
        }
        return nil
    }
}

@MainActor
final class GalaxyBuds: NSObject, ObservableObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency IOBluetoothRFCOMMChannelDelegate {
    @Published private(set) var name: String?
    @Published private(set) var levels: BudsLevels?
    @Published private(set) var message = ""
    @Published private(set) var reading = false
    var received: ((String, Int) -> Void)?
    private var awaitingAccess = false
    private var manager: CBCentralManager?
    private var channel: IOBluetoothRFCOMMChannel?
    private var timeout: Task<Void, Never>?
    private var buffer = [UInt8]()
    private var identifier: String?

    func update(_ outputs: [String:String]) {
        let matches = outputs.filter { $0.value.lowercased().filter(\.isLetter).contains("budsfe") }
        let match = matches.count == 1 ? matches.first : nil
        guard identifier != match?.key || name != match?.value else { return }
        finish("")
        levels = nil
        identifier = match?.key
        name = match?.value
        if name != nil { refresh() }
    }

    private var lastAttempt = Date.distantPast

    func refreshIfNeeded() {
        if Date().timeIntervalSince(lastAttempt) >= 60 { refresh() }
    }

    func refresh() {
        guard name != nil, !reading else { return }
        lastAttempt = Date()
        reading = true
        message = "Reading batteries…"
        if let manager {
            centralManagerDidUpdateState(manager)
        } else {
            manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey:false])
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if awaitingAccess && central.state == .poweredOn && name != nil {
            awaitingAccess = false
            reading = true
            message = "Reading batteries…"
        }
        guard reading, channel == nil, let name else { return }
        switch central.state {
        case .unknown, .resetting: return
        case .unauthorized:
            awaitingAccess = true
            return finish("Allow Bluetooth access in Privacy & Security.")
        case .poweredOn: break
        default: return finish("Bluetooth unavailable")
        }
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter {
            $0.isConnected() && $0.name?.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
        guard devices.count == 1, let device = devices.first else { return finish("No matching paired buds") }
        var uuid = UUID(uuidString: "2E73A4AD-332D-41FC-90E2-16BEF06523F2")!.uuid
        let service = withUnsafeBytes(of: &uuid) { IOBluetoothSDPUUID(bytes: $0.baseAddress!, length: 16) }
        var id: BluetoothRFCOMMChannelID = 0
        guard let record = device.getServiceRecord(for: service), record.getRFCOMMChannelID(&id) == 0, id > 0 else {
            return finish("Battery service unavailable")
        }
        var opened: IOBluetoothRFCOMMChannel?
        guard device.openRFCOMMChannelAsync(&opened, withChannelID: id, delegate: self) == 0, opened != nil else {
            return finish("Battery service busy")
        }
        channel = opened
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.finish("No battery response. Open the case and retry.")
        }
    }

    func rfcommChannelOpenComplete(_ channel: IOBluetoothRFCOMMChannel!, status: IOReturn) {
        guard channel === self.channel else { return }
        // GET extended status only. Never change the headset configuration.
        var query: [UInt8] = [0xfd,3,0,0x61,0x87,0x7c,0xdd]
        if status != 0 || channel.writeSync(&query, length: 7) != 0 { finish("Battery request failed") }
    }

    func rfcommChannelData(_ channel: IOBluetoothRFCOMMChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        guard channel === self.channel, let data, length > 0 else { return }
        buffer.append(contentsOf: UnsafeRawBufferPointer(start: data, count: length))
        guard let result = BudsLevels.consume(&buffer), let name else { return }
        levels = result
        if let value = result.lowest { received?(name, value) }
        finish("Updated " + Date().formatted(date: .omitted, time: .shortened))
    }

    private func finish(_ text: String) {
        timeout?.cancel()
        let old = channel
        channel = nil
        old?.setDelegate(nil)
        old?.close()
        buffer.removeAll()
        reading = false
        message = text
        if !text.isEmpty && CommandLine.arguments.contains("--check-headphones") {
            NSLog("Buds: %@ %@", text, String(describing: levels))
        }
    }
}

struct GalaxyBatteryRow: View {
    @ObservedObject var buds: GalaxyBuds

    var body: some View {
        if let name = buds.name {
            VStack(spacing: 8) {
                HStack {
                    Label(name, systemImage: "airpodspro").lineLimit(1)
                    Spacer()
                    Button { buds.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).disabled(buds.reading)
                        .accessibilityLabel("Refresh earbud batteries")
                }
                HStack {
                    gauge("Left", buds.levels?.left)
                    gauge("Right", buds.levels?.right)
                    gauge("Case", buds.levels?.enclosure)
                }
                Text(buds.message).font(.caption).foregroundStyle(.secondary)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(12).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 17))
            .padding(.bottom, 10)
            .onAppear { buds.refresh() }
        }
    }

    private func gauge(_ label: String, _ percent: Int?) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(percent.map { "\($0)%" } ?? "—").monospacedDigit()
                .foregroundStyle((percent ?? 100) <= 20 ? Color.red : Color.white)
        }.frame(maxWidth: .infinity)
    }
}

struct BudsHeader: View {
    @ObservedObject var buds: GalaxyBuds

    var body: some View {
        if let levels = buds.levels {
            HStack(spacing: 5) {
                if let charge = levels.lowest {
                    ZStack {
                        Circle().stroke(.white.opacity(0.16), lineWidth: 2)
                        Circle().trim(from: 0, to: CGFloat(charge) / 100)
                            .stroke(charge <= 20 ? Color.red : .green, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: "airpodspro").font(.system(size: 12))
                    }
                    .frame(width: 22, height: 22)
                    .help("Earbuds \(charge)%")
                }
                if let value = levels.enclosure {
                    HStack(spacing: 3) {
                        Image(systemName: "airpodspro.chargingcase.wireless.fill")
                        Text("\(value)%").monospacedDigit()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(value <= 20 ? Color.red : .white.opacity(0.8))
                    .help("Charging case \(value)%")
                }
                Capsule().fill(.white.opacity(0.2)).frame(width: 1, height: 14)
            }
        }
    }
}
