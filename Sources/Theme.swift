import SwiftUI

/// A cor de destaque sai da capa do álbum que está a tocar. Sem música, é o amarelo da app.
final class Theme: ObservableObject {
    static let shared = Theme()
    static let fallback = Color(red: 1.00, green: 0.80, blue: 0.10)

    @Published private(set) var color = Theme.fallback

    func use(_ artwork: NSImage?) {
        color = artwork.flatMap(accentColor).map { Color(nsColor: $0) } ?? Self.fallback
    }
}

/// Brilho percebido (0 preto, 1 branco).
func luminance(_ c: NSColor) -> CGFloat { 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent }

/// O tom mais presente e vivo da imagem, clareado o suficiente para se ler sobre fundo escuro
/// e para o texto preto se ler por cima. Capas sem cor dão branco.
func accentColor(_ image: NSImage) -> NSColor? {
    let side = 32
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
    guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

    // 24 fatias de tom; cada píxel pesa conforme for mais vivo.
    var weight = [CGFloat](repeating: 0, count: 24), x = weight, y = weight, saturation = weight
    for i in 0..<(side * side) {
        let r = CGFloat(data[i * 4]) / 255, g = CGFloat(data[i * 4 + 1]) / 255, b = CGFloat(data[i * 4 + 2]) / 255
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        guard s > 0.2, v > 0.2 else { continue }
        let k = min(23, Int(h * 24)), w = s * v
        weight[k] += w
        x[k] += cos(h * 2 * .pi) * w
        y[k] += sin(h * 2 * .pi) * w
        saturation[k] += s * w
    }
    // Menos de 2% de cor: capa a preto e branco.
    guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight.reduce(0, +) > CGFloat(side * side) * 0.02 else {
        return NSColor(srgbRed: 0.93, green: 0.93, blue: 0.95, alpha: 1)
    }
    var hue = atan2(y[best], x[best]) / (2 * .pi)
    if hue < 0 { hue += 1 }
    var s = min(0.75, max(0.4, saturation[best] / weight[best]))
    func make() -> NSColor {
        NSColor(hue: hue, saturation: s, brightness: 1, alpha: 1).usingColorSpace(.sRGB)!
    }
    var color = make()
    // Azuis e roxos são escuros por natureza: tira saturação até terem brilho suficiente.
    while luminance(color) < 0.5 && s > 0.1 {
        s -= 0.05
        color = make()
    }
    return color
}

/// Verificação com capas lisas de cada cor.
func testColors() -> Bool {
    func cover(_ colors: [NSColor]) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            for (i, c) in colors.enumerated() {
                c.setFill()
                NSRect(x: rect.width * CGFloat(i) / CGFloat(colors.count), y: 0, width: rect.width / CGFloat(colors.count), height: rect.height).fill()
            }
            return true
        }
    }
    func hue(_ c: NSColor) -> CGFloat { c.hueComponent * 360 }
    let red = accentColor(cover([NSColor(srgbRed: 0.8, green: 0.05, blue: 0.05, alpha: 1)]))!
    let blue = accentColor(cover([NSColor(srgbRed: 0.05, green: 0.1, blue: 0.7, alpha: 1)]))!
    let mostly = accentColor(cover([.black, .black, NSColor(srgbRed: 0.1, green: 0.6, blue: 0.2, alpha: 1)]))!
    let gray = accentColor(cover([.black, .gray, .white]))!
    let checks: [(String, Bool)] = [
        ("capa vermelha dá vermelho", hue(red) < 15 || hue(red) > 345),
        ("capa azul dá azul", hue(blue) > 210 && hue(blue) < 260),
        ("um verde no meio do preto dá verde", hue(mostly) > 110 && hue(mostly) < 160),
        ("preto e branco dá quase branco", luminance(gray) > 0.9),
        ("legível sobre fundo escuro", [red, blue, mostly, gray].allSatisfy { luminance($0) >= 0.49 }),
    ]
    for (name, ok) in checks { print(ok ? "ok    " : "FALHA ", name) }
    return checks.allSatisfy { $0.1 }
}

/// Reduz a capa e desfoca-a uma única vez; ampliada, fica um fundo suave.
func softened(_ image: NSImage) -> NSImage? {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let input = CIImage(cgImage: cg)
    let small = input.transformed(by: CGAffineTransform(scaleX: 96 / input.extent.width, y: 96 / input.extent.height))
    let output = small.clampedToExtent().applyingGaussianBlur(sigma: 9).cropped(to: small.extent)
    return CIContext().createCGImage(output, from: small.extent).map { NSImage(cgImage: $0, size: NSSize(width: 96, height: 96)) }
}
