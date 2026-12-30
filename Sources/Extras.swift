import AppKit
import SwiftUI
import EventKit
import IOBluetooth
import IOKit.pwr_mgt

struct Event: Identifiable {
    let id = UUID()
    let title: String
    let start: Date
    let allDay: Bool
}

// MARK: manter acordado

extension Model {
    func toggleAwake() {
        if awake {
            IOPMAssertionRelease(assertion)
            awake = false
        } else {
            awake = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn), "Ilha: manter acordado" as CFString, &assertion) == kIOReturnSuccess
        }
    }

    // MARK: avisos

    func show(_ icon: String, _ text: String, seconds: Double) {
        let new = Notice(icon: icon, text: text)
        notice = new
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if self.notice?.id == new.id { self.notice = nil } }
    }

    // MARK: calendário

    var calendarAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func allowCalendar() {
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { granted, _ in
            DispatchQueue.main.async {
                if granted { self.readCalendar() }
                else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }
            }
        }
    }

    func readCalendar() {
        guard calendarAllowed else { return }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(36 * 3600), calendars: nil)
        events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }.prefix(3)
            .map { Event(title: $0.title ?? "Sem título", start: $0.startDate, allDay: $0.isAllDay) }
    }

    // MARK: meteorologia (Open-Meteo; só envia a cidade que escolheres)

    func readWeather() {
        let city = UserDefaults.standard.string(forKey: "city") ?? ""
        guard !city.isEmpty else { weather = nil; return }
        var geo = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        geo.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
        URLSession.shared.dataTask(with: geo.url!) { data, _, _ in
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let place = (json["results"] as? [[String: Any]])?.first,
                  let lat = place["latitude"] as? Double, let lon = place["longitude"] as? Double,
                  let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m") else { return }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let degrees = (json["current"] as? [String: Any])?["temperature_2m"] as? Double else { return }
                DispatchQueue.main.async { self.weather = "\(Int(degrees.rounded()))°" }
            }.resume()
        }.resume()
    }
}

// MARK: Bluetooth

final class BluetoothWatcher: NSObject {
    private let started = Date()
    private let onConnect: (String) -> Void
    private var token: IOBluetoothUserNotification?

    init(onConnect: @escaping (String) -> Void) {
        self.onConnect = onConnect
        super.init()
        token = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    @objc func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // Ao registar, o macOS repete os que já estavam ligados; ignora-os.
        guard Date().timeIntervalSince(started) > 3 else { return }
        onConnect(device.name ?? "Dispositivo Bluetooth")
    }
}

// MARK: separadores novos

extension Island {
    @ViewBuilder var calendar: some View {
        if !model.calendarAllowed {
            HStack {
                message("calendar", "Calendário", "Permite o acesso para veres os próximos eventos.")
                pill("Permitir") { model.allowCalendar() }
            }
        } else if model.events.isEmpty {
            message("calendar", "Agenda livre", "Sem eventos nas próximas 36 horas.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.events) { e in
                    HStack(spacing: 8) {
                        Capsule().fill(Style.accent).frame(width: 3, height: 18)
                        Text(e.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Spacer()
                        Group {
                            if e.allDay { Text("Todo o dia") }
                            else { Text(e.start, format: .dateTime.weekday(.abbreviated).hour().minute()) }
                        }
                        .font(.system(size: 11)).foregroundColor(Style.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    var windows: some View {
        VStack(spacing: 8) {
            SnapPicker(target: nil) { target in
                guard accessibilityAllowed(prompt: true) else {
                    model.windowError = "Autoriza a Ilha em Privacidade e Segurança → Acessibilidade."
                    return
                }
                guard let window = focusedWindow(), let screen = NSScreen.main else { model.windowError = "Não há janela ativa."; return }
                model.windowError = nil
                place(window, target.rect, on: screen)
            }
            if let error = model.windowError {
                Text(error).font(.system(size: 10)).foregroundColor(.orange)
            } else if accessibilityAllowed() {
                Text("Arrasta uma janela até ao notch, ou carrega numa zona. Esc cancela.")
                    .font(.system(size: 10)).foregroundColor(Style.secondary)
            } else {
                pill("Ativar arrastar para o notch") { _ = accessibilityAllowed(prompt: true) }
            }
        }
    }
}
