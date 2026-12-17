import Foundation
import AppKit

struct VolumeInfo: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    let name: String
    let total: Int64
    let available: Int64
    let isRemovable: Bool
    let isEjectable: Bool
    let isInternal: Bool
    let isLocal: Bool

    var used: Int64 { max(0, total - available) }
    var fractionUsed: Double { total > 0 ? Double(used) / Double(total) : 0 }

    var symbol: String {
        if !isLocal { return "server.rack" }
        if isEjectable || isRemovable { return "externaldrive" }
        return "internaldrive"
    }
}

enum VolumeService {
    static let keys: [URLResourceKey] = [
        .volumeNameKey, .volumeLocalizedNameKey, .volumeTotalCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey,
        .volumeIsLocalKey, .volumeIsBrowsableKey,
    ]

    /// Lista de discos (lo que Windows llama "Este equipo" y el Finder esconde por defecto).
    static func list() async -> [VolumeInfo] {
        await Task.detached(priority: .userInitiated) { () -> [VolumeInfo] in
            let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: VolumeService.keys, options: [.skipHiddenVolumes]) ?? []
            return urls.compactMap { VolumeService.info(for: $0) }
        }.value
    }

    static func info(for url: URL) -> VolumeInfo? {
        guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
        if v.volumeIsBrowsable == false { return nil }
        let available: Int64 = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
        return VolumeInfo(
            url: url,
            name: v.volumeLocalizedName ?? v.volumeName ?? url.lastPathComponent,
            total: Int64(v.volumeTotalCapacity ?? 0),
            available: available,
            isRemovable: v.volumeIsRemovable ?? false,
            isEjectable: v.volumeIsEjectable ?? false,
            isInternal: v.volumeIsInternal ?? true,
            isLocal: v.volumeIsLocal ?? true
        )
    }

    private static var nameCache: [String: String] = [:]

    /// Nombre del disco, con caché (se usa en cada redibujo de títulos y migas).
    static func name(for url: URL) -> String {
        if let n = nameCache[url.path] { return n }
        let n = info(for: url)?.name ?? L("Disco")
        nameCache[url.path] = n
        return n
    }

    /// Espacio libre del disco que contiene `url` (para la barra de estado).
    static func freeSpace(containing url: URL) -> Int64? {
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) else { return nil }
        return v.volumeAvailableCapacityForImportantUsage ?? v.volumeAvailableCapacity.map { Int64($0) }
    }

    static func eject(_ url: URL) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
        } catch {
            let a = NSAlert()
            a.messageText = L("No se pudo expulsar “%@”", url.lastPathComponent)
            a.informativeText = error.localizedDescription + "\n\n" + L("Cerrá los archivos que estén abiertos en ese disco y probá de nuevo.")
            a.runModal()
        }
    }
}
