// THROWAWAY: can this Mac be an HFP hands-free unit and get SCO call audio from an Android phone?
import SwiftUI
import IOBluetooth
import CoreAudio
import AVFoundation

func audioDevices() -> String {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    let system = AudioObjectID(kAudioObjectSystemObject)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size)
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids)
    return ids.map { id in
        var a = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var s = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        AudioObjectGetPropertyData(id, &a, 0, nil, &s, &name)
        return name?.takeRetainedValue() as String? ?? "?"
    }.joined(separator: ", ")
}

@MainActor
final class Spike: NSObject, ObservableObject, @preconcurrency IOBluetoothHandsFreeDeviceDelegate {
    @Published var lines: [String] = []
    @Published var number = ""
    var handsFree: IOBluetoothHandsFreeDevice?
    let phones = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
        .filter { $0.isHandsFreeAudioGateway }

    func log(_ text: String) {
        let line = "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(text)"
        lines.append(line)
        print(line)
        fflush(stdout)
    }

    func connect(_ phone: IOBluetoothDevice) {
        handsFree?.disconnect()
        handsFree = IOBluetoothHandsFreeDevice(device: phone, delegate: self)
        log("connecting to \(phone.name ?? "?")")
        handsFree?.connect()
    }

    func run(_ name: String, _ action: (IOBluetoothHandsFreeDevice) -> Void) {
        guard let handsFree else { return log("\(name): connect to a phone first") }
        log("-> \(name)")
        action(handsFree)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            log("after \(name): SCO connected = \(handsFree.isSCOConnected())")
        }
    }

    func handsFree(_ d: IOBluetoothHandsFree!, connected status: NSNumber!) { log("SLC connected, status \(status!)") }
    func handsFree(_ d: IOBluetoothHandsFree!, disconnected status: NSNumber!) { log("SLC disconnected, status \(status!)") }
    func handsFree(_ d: IOBluetoothHandsFree!, scoConnectionOpened status: NSNumber!) {
        log("SCO OPENED, status \(status!) (0 = success, else 0x\(String(status.uint32Value, radix: 16)))")
        log("audio devices: \(audioDevices())")
    }
    func handsFree(_ d: IOBluetoothHandsFree!, scoConnectionClosed status: NSNumber!) { log("SCO closed, status \(status!)") }
    func handsFree(_ d: IOBluetoothHandsFreeDevice!, incomingCallFrom number: String!) { log("incoming call from \(number ?? "?")") }
    func handsFree(_ d: IOBluetoothHandsFreeDevice!, isCallActive v: NSNumber!) { log("call active: \(v!)") }
    func handsFree(_ d: IOBluetoothHandsFreeDevice!, callSetupMode v: NSNumber!) { log("call setup: \(v!) (1 incoming, 2 outgoing, 3 ringing)") }
    func handsFree(_ d: IOBluetoothHandsFreeDevice!, unhandledResultCode code: String!) { log("unhandled: \(code ?? "?")") }
}

@main
struct SpikeApp: App {
    @StateObject var spike = Spike()
    var body: some Scene {
        Window("Airoid audio spike", id: "main") {
            VStack(alignment: .leading) {
                HStack {
                    ForEach(spike.phones, id: \.addressString) { p in
                        Button("Connect \(p.name ?? "?")") { spike.connect(p) }
                    }
                }
                HStack {
                    Button("Answer") { spike.run("acceptCall") { $0.acceptCall() } }
                    Button("Hang up") { spike.run("endCall") { $0.endCall() } }
                    TextField("number", text: $spike.number).frame(width: 140)
                    Button("Dial") { spike.run("dialNumber") { $0.dialNumber(spike.number) } }
                }
                HStack {
                    Button("connectSCO") { spike.run("connectSCO") { $0.connectSCO() } }
                    Button("Audio to Mac") { spike.run("transferAudioToComputer") { $0.transferAudioToComputer() } }
                    Button("Audio to phone") { spike.run("transferAudioToPhone") { $0.transferAudioToPhone() } }
                    Button("Audio devices") { spike.log("audio devices: \(audioDevices())") }
                }
                ScrollView {
                    Text(spike.lines.joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .frame(minWidth: 620, minHeight: 400)
            .task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        }
    }
}
