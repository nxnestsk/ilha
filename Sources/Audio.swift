import AppKit
import SwiftUI
import CoreAudio
import AudioToolbox

// MARK: leitura de propriedades do Core Audio

private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}

private func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T {
    var a = address(selector), result = initial, size = UInt32(MemoryLayout<T>.size)
    _ = withUnsafeMutablePointer(to: &result) { AudioObjectGetPropertyData(object, &a, 0, nil, &size, $0) }
    return result
}

private func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
    value(object, selector, Unmanaged<CFString>?.none)?.takeRetainedValue() as String? ?? ""
}

private func processObjects() -> [AudioObjectID] {
    var a = address(kAudioHardwarePropertyProcessObjectList), size = UInt32(0)
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &list) == noErr else { return [] }
    return list
}

private func outputUID() -> String {
    let device = value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
    return string(device, kAudioDevicePropertyDeviceUID)
}

struct AudioApp: Identifiable {
    let id: String          // identificador da app
    let name: String
    let objects: [AudioObjectID]
    let playing: Bool
}

/// Apps que estão a produzir áudio, juntando os processos auxiliares à app principal.
func audioApps() -> [AudioApp] {
    var groups: [String: (objects: [AudioObjectID], playing: Bool)] = [:]
    for object in processObjects() {
        var bundle = string(object, kAudioProcessPropertyBundleID)
        let pid = value(object, kAudioProcessPropertyPID, pid_t(0))
        if bundle.isEmpty || pid == getpid() { continue }
        if let r = bundle.range(of: ".helper", options: .caseInsensitive) { bundle = String(bundle[..<r.lowerBound]) }
        if bundle.hasPrefix("com.apple.WebKit") { bundle = "com.apple.Safari" }
        let playing = value(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
        var g = groups[bundle] ?? ([], false)
        g.objects.append(object)
        g.playing = g.playing || playing
        groups[bundle] = g
    }
    return groups.map { bundle, g in
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
        let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
            ?? bundle.components(separatedBy: ".").last ?? bundle
        return AudioApp(id: bundle, name: name, objects: g.objects.sorted(), playing: g.playing)
    }.sorted { $0.name < $1.name }
}

// MARK: ganho por app

/// Interceta o som de uma app, silencia o original e volta a tocá-lo com o volume escolhido.
/// Se a Ilha fechar, o macOS desfaz a interceção e o som volta ao normal.
@available(macOS 14.2, *)
final class Tap {
    final class Gain { var value: Float = 1 }
    let gain = Gain()
    let objects: [AudioObjectID]
    let output: String
    private var tap = AudioObjectID(0)
    private var device = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?

    init?(objects: [AudioObjectID]) {
        self.objects = objects
        output = outputUID()
        let description = CATapDescription(stereoMixdownOfProcesses: objects)
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }
        let setup: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ilha",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        guard AudioHardwareCreateAggregateDevice(setup as CFDictionary, &device) == noErr else { stop(); return nil }
        let gain = self.gain
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { _, input, _, outputData, _ in
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputs = UnsafeMutableAudioBufferListPointer(outputData)
            for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            // O fluxo intercetado vem depois de eventuais entradas do próprio dispositivo.
            guard let source = inputs.last, let target = outputs.first,
                  let from = source.mData?.assumingMemoryBound(to: Float.self),
                  let to = target.mData?.assumingMemoryBound(to: Float.self) else { return }
            let inChannels = Int(source.mNumberChannels), outChannels = Int(target.mNumberChannels)
            guard inChannels > 0, outChannels > 0 else { return }
            let frames = min(Int(source.mDataByteSize) / (4 * inChannels), Int(target.mDataByteSize) / (4 * outChannels))
            for frame in 0..<frames {
                for channel in 0..<min(inChannels, outChannels) {
                    to[frame * outChannels + channel] = from[frame * inChannels + channel] * gain.value
                }
            }
        }
        guard status == noErr, AudioDeviceStart(device, proc) == noErr else { stop(); return nil }
    }

    func stop() {
        if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc); self.proc = nil }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device); device = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
    }

    deinit { stop() }
}

final class Mixer: ObservableObject {
    @Published var apps: [AudioApp] = []
    @Published var levels: [String: Double] = [:]
    @Published var error: String?
    private var taps: [String: AnyObject] = [:]

    var active: Bool { !levels.isEmpty }

    func refresh() {
        apps = audioApps().filter { $0.playing || levels[$0.id] != nil }
        // Recria a interceção se a app abriu novos processos ou se mudou a saída de som.
        for (id, level) in levels { apply(id, level) }
    }

    func level(_ id: String) -> Double { levels[id] ?? 1 }

    func set(_ id: String, _ level: Double) {
        if level >= 0.995 { levels[id] = nil; taps[id] = nil; error = nil; return }
        levels[id] = level
        apply(id, level)
    }

    private func apply(_ id: String, _ level: Double) {
        guard #available(macOS 14.2, *) else { error = "Requer macOS 14.2 ou superior."; return }
        guard let app = apps.first(where: { $0.id == id }) else { taps[id] = nil; return }
        var tap = taps[id] as? Tap
        if tap == nil || tap?.objects != app.objects || tap?.output != outputUID() {
            taps[id] = nil
            tap = Tap(objects: app.objects)
            taps[id] = tap
        }
        if let tap { tap.gain.value = Float(level); error = nil }
        else { levels[id] = nil; error = "Não foi possível ajustar o volume desta app." }
    }
}

struct VolumeView: View {
    @ObservedObject var mixer: Mixer
    @ObservedObject var theme = Theme.shared

    var body: some View {
        VStack(spacing: 6) {
            if mixer.apps.isEmpty {
                Text("Nenhuma app a produzir som").font(.system(size: 12)).foregroundColor(Style.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(mixer.apps) { app in
                            HStack(spacing: 8) {
                                Text(app.name).font(.system(size: 12)).lineLimit(1).frame(width: 100, alignment: .leading)
                                Slider(value: Binding(get: { mixer.level(app.id) }, set: { mixer.set(app.id, $0) }), in: 0...1)
                                    .controlSize(.small).tint(Style.accent)
                                    .accessibilityLabel("Volume de \(app.name)")
                                Text("\(Int((mixer.level(app.id) * 100).rounded()))%")
                                    .font(.system(size: 11)).monospacedDigit().foregroundColor(Style.secondary)
                                    .frame(width: 36, alignment: .trailing)
                            }
                        }
                    }
                }
                Text(mixer.error ?? "Sem som depois de mexer? Autoriza a gravação de áudio ou volta a 100%.")
                    .font(.system(size: 9)).foregroundColor(mixer.error == nil ? Style.secondary : .orange)
            }
        }
    }
}
