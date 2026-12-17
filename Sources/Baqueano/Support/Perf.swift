import Foundation
import QuartzCore

/// Medición de rendimiento para desarrollo. Se activa si el proyecto tiene una carpeta `.perf`
/// (el instalador pone la preferencia `perfLog`); escribe en `~/Library/Logs/Baqueano/perf.log`
/// (fuera de Documentos, para no depender de ese permiso de privacidad):
///   - cuánto tarda la selección en cambiar después del clic,
///   - cuánto tarda en aparecer el contenido después de navegar,
///   - cada vez que el hilo principal (la interfaz) queda trabado más de 40 ms.
enum Perf {
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Baqueano")
    static let enabled: Bool = {
        guard UserDefaults.standard.bool(forKey: "perfLog") else { return false }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return true
    }()

    private static let queue = DispatchQueue(label: "baqueano.perf")
    private static let lock = NSLock()
    private static var marks: [String: CFTimeInterval] = [:]
    private static var lastEvent = "inicio"

    static func now() -> CFTimeInterval { CACurrentMediaTime() }

    /// Recuerda cuándo pasó algo (p. ej. "mouseDown", "navigate").
    static func mark(_ name: String) {
        guard enabled else { return }
        lock.lock(); marks[name] = now(); lastEvent = name; lock.unlock()
    }

    /// Milisegundos desde la marca, o nil si no hay.
    static func since(_ name: String) -> Int? {
        lock.lock(); defer { lock.unlock() }
        guard let t = marks[name] else { return nil }
        return Int((now() - t) * 1000)
    }

    static func log(_ text: String) {
        guard enabled else { return }
        let stamp = String(format: "%.3f", Date().timeIntervalSince1970)
        let line = "\(stamp) \(text)\n"
        queue.async {
            let file = dir.appendingPathComponent("perf.log")
            if let h = try? FileHandle(forWritingTo: file) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                try? h.close()
            } else {
                try? Data(line.utf8).write(to: file)
            }
        }
    }

    /// Mide un bloque que corre en el hilo principal; registra si tarda más de `threshold` ms.
    @discardableResult
    static func measure<T>(_ label: String, threshold: Int = 8, _ body: () -> T) -> T {
        guard enabled else { return body() }
        let t0 = now()
        let r = body()
        let ms = Int((now() - t0) * 1000)
        if ms >= threshold { log("\(label) \(ms)ms") }
        return r
    }

    /// Detector de trabas: un hilo aparte le "toca la puerta" al hilo principal cada 20 ms.
    static func startStallWatch() {
        guard enabled else { return }
        log("— inicio de sesión —")
        let t = Thread {
            while true {
                let t0 = now()
                let sem = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { sem.signal() }
                sem.wait()
                let ms = Int((now() - t0) * 1000)
                if ms > 40 {
                    lock.lock(); let ev = lastEvent; lock.unlock()
                    log("TRABA \(ms)ms (último evento: \(ev))")
                }
                usleep(20_000)
            }
        }
        t.qualityOfService = .utility
        t.start()
    }
}
