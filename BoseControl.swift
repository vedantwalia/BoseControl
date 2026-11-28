// BoseControl — macOS menu bar switcher for Bose QuietComfort Headphones (2023)
// Protocol findings (from probing this headset):
//   RFCOMM channel 8 speaks BMAP.   Frame: [block][function][operator][length][payload]
//   Read mode:   1f 03 01 00        -> 1f 03 03 01 <index>
//   Set mode:    1f 03 05 01 <idx>  (START; headset replies PROCESSING, then applies)
//   Battery:     02 02 01 00        -> 02 02 03 04 <percent> ...

import SwiftUI
import IOBluetooth

// ---- Edit these ----
let deviceAddress = "68-f2-1f-45-c2-71"
let bmapChannel: BluetoothRFCOMMChannelID = 8
let modeNames = ["Quiet", "Aware", "Commute", "Home"]   // index = value of 1f.03
let modeSymbols = ["waveform.slash", "waveform", "tram.fill", "house.fill"]
// --------------------

struct Frame { let block: UInt8; let function: UInt8; let op: UInt8; let payload: [UInt8] }

func parseFrames(_ buf: inout [UInt8]) -> [Frame] {
    var out: [Frame] = []
    while buf.count >= 4 {
        let len = Int(buf[3])
        if buf.count < 4 + len { break }
        out.append(Frame(block: buf[0], function: buf[1], op: buf[2] & 0x0f,
                         payload: Array(buf[4..<(4 + len)])))
        buf.removeFirst(4 + len)
    }
    return out
}

final class BoseLink: NSObject, ObservableObject, IOBluetoothRFCOMMChannelDelegate {
    @Published var mode: Int? = nil
    @Published var battery: Int? = nil
    @Published var connected = false

    private var channel: IOBluetoothRFCOMMChannel?
    private var opening = false
    private var buffer: [UInt8] = []
    private var timer: Timer?

    override init() {
        super.init()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    // Poll while connected; otherwise reconnect if the headset is already
    // connected to this Mac (we never force a connection away from your phone).
    private func tick() {
        if let ch = channel, ch.isOpen() { query(); return }
        setDisconnected()
        guard !opening else { return }
        guard let dev = IOBluetoothDevice(addressString: deviceAddress) else {
            note("no device for address \(deviceAddress)"); return
        }
        guard dev.isConnected() else {
            note("headset not connected to this Mac"); return
        }
        opening = true
        var ch: IOBluetoothRFCOMMChannel?
        let r = dev.openRFCOMMChannelAsync(&ch, withChannelID: bmapChannel, delegate: self)
        note("open async returned \(r)")
        if r == kIOReturnSuccess {
            channel = ch
        } else {
            opening = false
        }
    }

    // Logs only when the message changes, so `log stream` stays readable.
    private var lastNote = ""
    private func note(_ s: String) {
        if s != lastNote { lastNote = s; NSLog("BoseControl: %@", s) }
    }

    private func setDisconnected() {
        if connected || mode != nil || battery != nil {
            connected = false; mode = nil; battery = nil
        }
    }

    private func send(_ bytes: [UInt8]) {
        guard let ch = channel, ch.isOpen() else { return }
        var b = bytes
        _ = ch.writeSync(&b, length: UInt16(b.count))
    }

    private func query() {
        queryMode()
        send([0x02, 0x02, 0x01, 0x00])   // battery
    }

    private func queryMode() {
        send([0x1f, 0x03, 0x01, 0x00])
    }

    private func retryInitialModeRead(_ attemptsRemaining: Int) {
        guard attemptsRemaining > 0, mode == nil,
              let ch = channel, ch.isOpen() else { return }
        queryMode()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.retryInitialModeRead(attemptsRemaining - 1)
        }
    }

    func setMode(_ index: Int) {
        send([0x1f, 0x03, 0x05, 0x01, UInt8(index)])
        mode = index
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.query() }
    }

    private func handle(_ f: Frame) {
        guard f.op == 3, let v = f.payload.first else { return }   // STATUS only
        if f.block == 0x1f && f.function == 0x03 { mode = Int(v) }
        if f.block == 0x02 && f.function == 0x02 { battery = Int(v) }
    }

    // MARK: IOBluetoothRFCOMMChannelDelegate

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        DispatchQueue.main.async {
            self.opening = false
            self.note("open complete, status \(error)")
            if error == kIOReturnSuccess {
                self.channel = rfcommChannel
                self.buffer = []
                self.connected = true
                self.query()
                self.retryInitialModeRead(3)
            } else {
                self.channel = nil
            }
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                           data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        let bytes = Array(UnsafeBufferPointer(
            start: dataPointer.assumingMemoryBound(to: UInt8.self), count: dataLength))
        DispatchQueue.main.async {
            self.buffer.append(contentsOf: bytes)
            for f in parseFrames(&self.buffer) { self.handle(f) }
        }
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        DispatchQueue.main.async {
            self.note("channel closed by remote")
            self.channel = nil
            self.setDisconnected()
        }
    }
}

@main
struct BoseControlApp: App {
    @StateObject private var link = BoseLink()

    var body: some Scene {
        MenuBarExtra {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "headphones")
                        .font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("QuietComfort Headphones")
                            .font(.headline)
                        Text(link.connected ? "Connected" : "Not connected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()
                Text("Noise Control")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(modeNames.indices, id: \.self) { i in
                        Button {
                            link.setMode(i)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: modeSymbols[i])
                                    .font(.title3)
                                    .frame(width: 24)
                                Text(modeNames[i])
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if link.mode == i {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                        .tint(link.mode == i ? .accentColor : .secondary)
                        .disabled(!link.connected)
                    }
                }

                if let m = link.mode, m >= modeNames.count {
                    Text("Mode \(m)")
                        .font(.caption)
                }

                if let b = link.battery {
                    HStack {
                        Image(systemName: "battery.100")
                        Text("Battery \(b)%")
                    }
                    .font(.caption)
                }

                Divider()
                Button("Quit BoseControl", systemImage: "power") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .frame(width: 290)
        } label: {
            Image(systemName: "headphones")
        }
        .menuBarExtraStyle(.window)
    }
}