import AppKit
import CoreAudio

/// Nome dos fones Bluetooth por onde o som está a sair; nil se o som sair por outro lado.
func bluetoothOutputName() -> String? {
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                             mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else { return nil }
    var transport = UInt32(0)
    size = UInt32(MemoryLayout<UInt32>.size)
    address.mSelector = kAudioDevicePropertyTransportType
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr,
          transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { return nil }
    var name: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    address.mSelector = kAudioObjectPropertyName
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
    return name?.takeRetainedValue() as String?
}

/// Bateria de um acessório na lista de `pmset -g accps`. Com várias peças (esquerdo, direito) vale a mais fraca; a caixa não conta.
func accessoryBattery(named name: String, in listing: String) -> Int? {
    listing.split(separator: "\n").compactMap { line -> Int? in
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("-\(name)"), let id = text.range(of: " (id=") else { return nil }
        let label = text[..<id.lowerBound]
        guard !label.localizedCaseInsensitiveContains("case"), !label.localizedCaseInsensitiveContains("caixa"),
              let percent = text[id.upperBound...].range(of: "[0-9]{1,3}%", options: .regularExpression) else { return nil }
        return Int(text[percent].dropLast())
    }.min()
}

/// Bateria dos fones em uso; nil quando não há fones Bluetooth ou eles não a informam.
func headphonesBattery() -> Int? {
    guard let name = bluetoothOutputName() else { return nil }
    let process = Process(), out = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = ["-g", "accps"]
    process.standardOutput = out
    guard (try? process.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return accessoryBattery(named: name, in: String(decoding: data, as: UTF8.self))
}

func testHeadphones() -> Bool {
    let listing = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t73%; charging\n -Magic Mouse (id=2)\t90%; discharging\n -Os Meus Buds (id=3)\t55%; discharging\n -Os Meus Buds (id=4)\t40%; discharging\n -Os Meus Buds Case (id=5)\t10%; discharging"
    let checks = [
        ("lê a bateria dos fones e usa a peça mais fraca", accessoryBattery(named: "Os Meus Buds", in: listing) == 40),
        ("não confunde com o rato", accessoryBattery(named: "Magic Mouse", in: listing) == 90),
        ("sem fones na lista não mostra nada", accessoryBattery(named: "Outros", in: listing) == nil),
    ]
    for (name, ok) in checks { print(ok ? "ok    " : "FALHA ", name) }
    print("agora:", bluetoothOutputName() ?? "som fora do Bluetooth", headphonesBattery().map { "\($0)%" } ?? "sem leitura")
    return checks.allSatisfy { $0.1 }
}
