import SwiftUI

/// A cor de destaque escolhida pelo utilizador. São todas claras, para o texto preto se ler por cima.
final class Theme: ObservableObject {
    static let shared = Theme()
    static let choices: [(name: String, color: Color)] = [
        ("Amarelo", Color(red: 1.00, green: 0.80, blue: 0.10)),
        ("Laranja", Color(red: 1.00, green: 0.58, blue: 0.20)),
        ("Rosa", Color(red: 1.00, green: 0.45, blue: 0.68)),
        ("Roxo", Color(red: 0.72, green: 0.58, blue: 1.00)),
        ("Azul", Color(red: 0.38, green: 0.66, blue: 1.00)),
        ("Turquesa", Color(red: 0.25, green: 0.85, blue: 0.85)),
        ("Verde", Color(red: 0.40, green: 0.86, blue: 0.48)),
        ("Branco", Color.white),
    ]

    @Published var name = UserDefaults.standard.string(forKey: "accent") ?? "Amarelo" {
        didSet { UserDefaults.standard.set(name, forKey: "accent") }
    }
    @Published var picking = false

    var color: Color { Self.choices.first { $0.name == name }?.color ?? Self.choices[0].color }
}

/// As bolinhas de cor que substituem os separadores enquanto se escolhe.
struct Swatches: View {
    @ObservedObject var theme = Theme.shared

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Theme.choices, id: \.name) { choice in
                Button { theme.name = choice.name; theme.picking = false } label: {
                    Circle().fill(choice.color).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Color.white, lineWidth: theme.name == choice.name ? 2 : 0).padding(-3))
                        .frame(width: 20, height: 22)
                }
                .buttonStyle(.plain)
                .help(choice.name)
                .accessibilityLabel("Cor \(choice.name)")
            }
        }
    }
}
