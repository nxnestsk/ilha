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

enum Zone: String, CaseIterable {
    case left = "Esquerda", right = "Direita", full = "Ecrã todo", topLeft = "Canto sup. esq.",
         topRight = "Canto sup. dir.", bottomLeft = "Canto inf. esq.", bottomRight = "Canto inf. dir.", center = "Centro"

    var icon: String {
        switch self {
        case .left: return "rectangle.lefthalf.filled"
        case .right: return "rectangle.righthalf.filled"
        case .full: return "rectangle.fill"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .center: return "rectangle.center.inset.filled"
        }
    }

    /// Fração da área visível, com origem no canto superior esquerdo.
    var rect: CGRect {
        switch self {
        case .left: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .full: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .center: return CGRect(x: 0.15, y: 0.1, width: 0.7, height: 0.8)
        }
    }
}

/// Move a janela ativa de outra app. Precisa da permissão de Acessibilidade, dada pelo utilizador.
func snap(_ zone: Zone) -> String? {
    let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    guard AXIsProcessTrustedWithOptions(prompt) else {
        return "Autoriza a Ilha em Privacidade e Segurança → Acessibilidade."
    }
    guard let app = NSWorkspace.shared.frontmostApplication else { return "Não há janela ativa." }
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute as CFString, &value)
    guard let value, let screen = NSScreen.main else { return "Não há janela ativa." }
    let window = value as! AXUIElement
    let v = screen.visibleFrame, r = zone.rect
    var origin = CGPoint(x: v.minX + r.minX * v.width, y: NSScreen.screens[0].frame.maxY - v.maxY + r.minY * v.height)
    var size = CGSize(width: r.width * v.width, height: r.height * v.height)
    guard let position = AXValueCreate(.cgPoint, &origin), let dimensions = AXValueCreate(.cgSize, &size) else { return nil }
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
    return nil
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
            ForEach([Array(Zone.allCases.prefix(4)), Array(Zone.allCases.suffix(4))], id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { zone in
                        Button { model.windowError = snap(zone) } label: {
                            Image(systemName: zone.icon).font(.system(size: 18)).frame(maxWidth: .infinity).frame(height: 34)
                        }
                        .buttonStyle(SoftButton(filled: true))
                        .help(zone.rawValue)
                        .accessibilityLabel(zone.rawValue)
                    }
                }
            }
            if let error = model.windowError {
                Text(error).font(.system(size: 10)).foregroundColor(.orange)
            }
        }
    }
}
