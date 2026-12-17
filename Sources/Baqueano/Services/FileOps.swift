import Foundation
import AppKit

/// Operaciones de disco puras. Todas son síncronas y se llaman SIEMPRE fuera del hilo
/// principal (Task.detached), para que una carpeta enorme o un disco de red lento
/// nunca congele la interfaz — la queja nº 1 contra el Explorador de Windows 11.
enum FileOps {
    static var fm: FileManager { FileManager.default }

    static func list(_ dir: URL, showHidden: Bool) throws -> [FileItem] {
        let opts: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let urls = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: FileItem.resourceKeys, options: opts)
        return urls.compactMap(FileItem.make)
    }

    /// Lista ordenada (carpetas primero) para columnas y menús.
    static func listSorted(_ dir: URL, showHidden: Bool) -> [FileItem] {
        let items = (try? list(dir, showHidden: showHidden)) ?? []
        return items.sorted { a, b in
            if a.isFolderLike != b.isFolderLike { return a.isFolderLike }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    static func subfolders(_ dir: URL, showHidden: Bool) -> [URL] {
        listSorted(dir, showHidden: showHidden).filter(\.isFolderLike).map(\.url)
    }

    static func isLocalVolume(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? true
    }

    /// "nombre (2).ext", "nombre (3).ext"… (estilo Windows para "Conservar ambos").
    static func uniqueURL(for url: URL) -> URL {
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    /// "nombre copia.ext" al duplicar dentro de la misma carpeta (estilo Finder).
    static func copyURL(for url: URL) -> URL {
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 1
        while true {
            let suffix = n == 1 ? L(" copia") : L(" copia %d", n)
            let name = ext.isEmpty ? base + suffix : base + suffix + "." + ext
            let candidate = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Búsqueda con Spotlight (lo mejor del Finder) desde la caja de búsqueda estilo Windows.
    /// Si Spotlight no devuelve nada (índice desactivado), recorre la carpeta a mano.
    static func search(_ query: String, in dir: URL, showHidden: Bool, limit: Int = 2000, cancel: CancelToken) -> [FileItem] {
        var results: [URL] = []
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = ["-onlyin", dir.path, "-name", query]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        if (try? p.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self)
            results = text.split(separator: "\n").prefix(limit).map { URL(fileURLWithPath: String($0)) }
        }
        if results.isEmpty {
            let opts: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
            if let en = fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: opts, errorHandler: { _, _ in true }) {
                while let obj = en.nextObject() {
                    if cancel.isCancelled || results.count >= limit { break }
                    if let u = obj as? URL, u.lastPathComponent.localizedCaseInsensitiveContains(query) {
                        results.append(u)
                    }
                }
            }
        }
        if !showHidden {
            results = results.filter { !$0.pathComponents.contains(where: { $0.hasPrefix(".") }) }
        }
        return results.compactMap(FileItem.make)
    }

    static func runTool(_ path: String, _ args: [String], cwd: URL? = nil) -> (ok: Bool, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let cwd { p.currentDirectoryURL = cwd }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (false, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }
}

/// Bandera de cancelación que se puede compartir con trabajo en segundo plano.
final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}

/// Tamaño de carpetas (el Finder no lo muestra por defecto; Windows tampoco en la lista).
/// Se calcula en segundo plano, con caché y solo en discos locales.
final class FolderSizeService: @unchecked Sendable {
    static let shared = FolderSizeService()
    private let lock = NSLock()
    private var cache: [String: Int64] = [:]

    /// Cola propia de prioridad "background": macOS le limita el disco y la CPU, así el
    /// cálculo de tamaños nunca compite con abrir carpetas (ni ocupa los hilos de Swift).
    private let queue = DispatchQueue(label: "baqueano.folder-sizes", qos: .background)

    func computeAsync(_ url: URL, cancel: CancelToken) async -> Int64? {
        if let c = cached(url) { return c }
        return await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: self.compute(url, cancel: cancel)) }
        }
    }

    func cached(_ url: URL) -> Int64? {
        lock.lock(); defer { lock.unlock() }
        return cache[url.path]
    }

    func compute(_ url: URL, cancel: CancelToken) -> Int64? {
        if let c = cached(url) { return c }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { return nil }
        var total: Int64 = 0
        while let obj = en.nextObject() {
            if cancel.isCancelled { return nil }
            guard let f = obj as? URL, let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
        }
        lock.lock(); cache[url.path] = total; lock.unlock()
        return total
    }

    /// Invalida la carpeta y sus antecesoras (su tamaño cambió). Las subcarpetas no:
    /// que cambie el contenido directo de una carpeta no cambia el de sus hijas.
    func invalidate(_ url: URL) {
        let path = url.path
        lock.lock()
        cache = cache.filter { key, _ in !(path == key || path.hasPrefix(key + "/")) }
        lock.unlock()
    }
}

/// Vigila una carpeta y avisa cuando cambia (refresco automático).
final class DirectoryWatcher {
    private var source: DispatchSourceFileSystemObject?

    init?(url: URL, onChange: @escaping () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .link], queue: .main)
        s.setEventHandler(handler: onChange)
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }

    deinit { source?.cancel() }
}
