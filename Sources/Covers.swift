import AppKit
import CryptoKit

/// Capas guardadas em memória e em disco, para aparecerem logo. Só descarrega endereços https.
final class Covers: ObservableObject {
    static let shared = Covers()
    @Published private var arrived = 0   // muda quando chega uma capa nova, para as vistas se redesenharem
    private var memory: [String: NSImage] = [:]
    private var waiting: [String: [(NSImage) -> Void]] = [:]
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local.ilha/capas")

    private func file(_ address: String) -> URL {
        folder.appendingPathComponent(SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    /// A capa, se já estiver no Mac; senão vai buscá-la e devolve nil por agora.
    func image(_ address: String) -> NSImage? {
        if let image = memory[address] { return image }
        guard let url = URL(string: address) else { return nil }
        if let image = NSImage(contentsOf: url.isFileURL ? url : file(address)) {
            memory[address] = image
            return image
        }
        load(address) { _ in }
        return nil
    }

    /// Descarrega uma vez, mesmo que várias vistas peçam a mesma capa.
    func load(_ address: String, done: @escaping (NSImage) -> Void) {
        if let image = memory[address] { return done(image) }
        guard let url = URL(string: address), url.scheme == "https" else { return }
        if waiting[address] != nil { waiting[address]?.append(done); return }
        waiting[address] = [done]
        let target = file(address)
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let image = data.flatMap(NSImage.init(data:))
            if let data, image != nil {
                try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: target, options: .atomic)
            }
            DispatchQueue.main.async {
                let callbacks = self.waiting.removeValue(forKey: address) ?? []
                guard let image else { return }   // falhou: tenta-se na próxima vez
                self.memory[address] = image
                self.arrived += 1
                callbacks.forEach { $0(image) }
            }
        }.resume()
    }
}
