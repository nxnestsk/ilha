import AppKit
import SwiftUI

/// Um modelo de divisão do ecrã; as zonas são frações com origem no canto superior esquerdo.
struct SnapLayout {
    let name: String
    let zones: [CGRect]

    static let all: [SnapLayout] = [
        SnapLayout(name: "Metades", zones: [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 1)]),
        SnapLayout(name: "Terços", zones: (0..<3).map { CGRect(x: Double($0) / 3, y: 0, width: 1.0 / 3, height: 1) }),
        SnapLayout(name: "2/3 + 1/3", zones: [CGRect(x: 0, y: 0, width: 2.0 / 3, height: 1), CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1)]),
        SnapLayout(name: "Quartos", zones: [CGRect(x: 0, y: 0, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                                            CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)]),
        SnapLayout(name: "Foco", zones: [CGRect(x: 0, y: 0, width: 1, height: 1)]),
    ]
}

struct SnapTarget: Equatable {
    let layout: Int
    let zone: Int
    var rect: CGRect { SnapLayout.all[layout].zones[zone] }
}

/// Medidas do seletor, usadas para desenhar e para saber onde está o rato.
enum SnapMetrics {
    static let thumb = CGSize(width: 96, height: 60)
    static let spacing: CGFloat = 12
    static let padding: CGFloat = 18
    static let top: CGFloat = 14
    static var card: CGSize {
        let n = CGFloat(SnapLayout.all.count)
        return CGSize(width: padding * 2 + n * thumb.width + (n - 1) * spacing, height: 110)
    }

    /// Zona debaixo de um ponto do cartão (origem no canto superior esquerdo).
    static func target(at point: CGPoint) -> SnapTarget? {
        for (i, layout) in SnapLayout.all.enumerated() {
            let x = padding + CGFloat(i) * (thumb.width + spacing)
            for (j, z) in layout.zones.enumerated() {
                let r = CGRect(x: x + z.minX * thumb.width, y: top + z.minY * thumb.height,
                               width: z.width * thumb.width, height: z.height * thumb.height)
                if r.contains(point) { return SnapTarget(layout: i, zone: j) }
            }
        }
        return nil
    }
}

/// Retângulo da zona em coordenadas do ecrã (AppKit, origem em baixo).
func screenFrame(_ zone: CGRect, in visible: CGRect) -> CGRect {
    CGRect(x: visible.minX + zone.minX * visible.width, y: visible.maxY - zone.maxY * visible.height,
           width: zone.width * visible.width, height: zone.height * visible.height)
}

// MARK: janelas de outras apps (Acessibilidade)

func accessibilityAllowed(prompt: Bool = false) -> Bool {
    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary)
}

func focusedWindow() -> AXUIElement? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 0.2)
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &value)
    return value.map { $0 as! AXUIElement }
}

func windowFrame(_ window: AXUIElement) -> CGRect? {
    var p: CFTypeRef?, s: CFTypeRef?
    AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &p)
    AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &s)
    guard let p, let s else { return nil }
    var origin = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &origin)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGRect(origin: origin, size: size)
}

func place(_ window: AXUIElement, _ zone: CGRect, on screen: NSScreen) {
    let frame = screenFrame(zone, in: screen.visibleFrame)
    var origin = CGPoint(x: frame.minX, y: NSScreen.screens[0].frame.maxY - frame.maxY)
    var size = frame.size
    guard let position = AXValueCreate(.cgPoint, &origin), let dimensions = AXValueCreate(.cgSize, &size) else { return }
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
}

// MARK: arrastar uma janela até ao notch

final class SnapController {
    private var window: AXUIElement?
    private var start: CGRect?
    private var moving = false
    private var cancelled = false
    private lazy var preview: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: ZonePreview())
        return p
    }()

    /// Chamado várias vezes por segundo. Devolve true enquanto o seletor deve estar visível.
    func update(model: Model, screen: NSScreen) -> Bool {
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        let mouse = NSEvent.mouseLocation
        guard pressed else {
            if model.snapping, !cancelled, let target = model.snapTarget, let window {
                // Espera que o macOS termine o arrastamento antes de mover a janela.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { place(window, target.rect, on: screen) }
            }
            reset(model)
            return false
        }
        guard accessibilityAllowed() else { return false }

        // Só conta como arrastar uma janela se ela mudar de sítio sem mudar de tamanho
        // (assim, selecionar texto ou mexer em separadores não abre o seletor).
        if !moving {
            if let current = focusedWindow(), let frame = windowFrame(current) {
                if let window, CFEqual(window, current), let start {
                    moving = frame.origin != start.origin && frame.size == start.size
                } else {
                    window = current
                    start = frame
                }
            }
            if !moving { return false }
        }

        if CGEventSource.keyState(.combinedSessionState, key: 53) { cancelled = true }   // Esc
        let card = SnapMetrics.card
        let cardTop = screen.frame.maxY - model.notch.height - Island.gap
        let cardFrame = CGRect(x: screen.frame.midX - card.width / 2, y: cardTop - card.height, width: card.width, height: card.height)
        // Basta levar a janela para a parte de cima do ecrã, não é preciso acertar no notch.
        let nearTop = mouse.y >= screen.frame.maxY - 160 && mouse.x >= screen.frame.minX && mouse.x <= screen.frame.maxX
        // Depois de aberto, o seletor fica enquanto o rato estiver sobre ele ou perto.
        let overCard = model.snapping && cardFrame.insetBy(dx: -30, dy: -30).contains(mouse)
        let show = !cancelled && (nearTop || overCard)

        model.snapping = show
        model.snapTarget = show ? SnapMetrics.target(at: CGPoint(x: mouse.x - cardFrame.minX, y: cardTop - mouse.y)) : nil
        if let target = model.snapTarget {
            preview.setFrame(screenFrame(target.rect, in: screen.visibleFrame).insetBy(dx: 6, dy: 6), display: true)
            preview.orderFront(nil)
        } else {
            preview.orderOut(nil)
        }
        return show
    }

    private func reset(_ model: Model) {
        window = nil
        start = nil
        moving = false
        cancelled = false
        if model.snapping { model.snapping = false; model.snapTarget = nil; preview.orderOut(nil) }
    }
}

struct ZonePreview: View {
    @ObservedObject var theme = Theme.shared
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.color.opacity(0.22))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.color, lineWidth: 3))
    }
}

/// Miniatura de um modelo, com as zonas desenhadas nas medidas usadas pelo rato.
struct SnapThumb: View {
    let layout: Int
    var highlighted: Int?
    var action: ((Int) -> Void)?

    var body: some View {
        let size = SnapMetrics.thumb
        ZStack(alignment: .topLeading) {
            ForEach(Array(SnapLayout.all[layout].zones.enumerated()), id: \.offset) { j, z in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(highlighted == j ? Style.accent : Color.white.opacity(0.18))
                    .frame(width: z.width * size.width - 3, height: z.height * size.height - 3)
                    .contentShape(Rectangle())
                    .onTapGesture { action?(j) }
                    .offset(x: z.minX * size.width + 1.5, y: z.minY * size.height + 1.5)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

struct SnapPicker: View {
    let target: SnapTarget?
    var action: ((SnapTarget) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: SnapMetrics.spacing) {
            ForEach(SnapLayout.all.indices, id: \.self) { i in
                VStack(spacing: 8) {
                    SnapThumb(layout: i, highlighted: target?.layout == i ? target?.zone : nil) { action?(SnapTarget(layout: i, zone: $0)) }
                    Text(SnapLayout.all[i].name).font(.system(size: 10)).foregroundColor(target?.layout == i ? .white : Style.secondary)
                }
            }
        }
        .padding(.horizontal, SnapMetrics.padding)
        .padding(.top, SnapMetrics.top)
        .frame(width: SnapMetrics.card.width, height: SnapMetrics.card.height, alignment: .top)
    }
}

/// Verificação da geometria, sem mexer em janelas.
func testSnap() -> Bool {
    let visible = CGRect(x: 0, y: 0, width: 1200, height: 900)
    let t = SnapMetrics.top, p = SnapMetrics.padding
    let checks: [(String, Bool)] = [
        ("metade esquerda", SnapMetrics.target(at: CGPoint(x: p + 10, y: t + 10)) == SnapTarget(layout: 0, zone: 0)),
        ("metade direita", SnapMetrics.target(at: CGPoint(x: p + 90, y: t + 10)) == SnapTarget(layout: 0, zone: 1)),
        ("quarto inferior direito", SnapMetrics.target(at: CGPoint(x: p + 3 * 108 + 90, y: t + 50)) == SnapTarget(layout: 3, zone: 3)),
        ("fora das miniaturas", SnapMetrics.target(at: CGPoint(x: 2, y: 2)) == nil),
        ("topo do ecrã fica em cima", screenFrame(CGRect(x: 0, y: 0, width: 1, height: 0.5), in: visible) == CGRect(x: 0, y: 450, width: 1200, height: 450)),
        ("terço do meio", screenFrame(SnapLayout.all[1].zones[1], in: visible).minX == 400),
    ]
    for (name, ok) in checks { print(ok ? "ok    " : "FALHA ", name) }
    return checks.allSatisfy { $0.1 }
}
