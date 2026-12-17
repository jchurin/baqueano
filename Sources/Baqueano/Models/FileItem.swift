import Foundation
import UniformTypeIdentifiers

/// Un archivo o carpeta tal como lo muestra el explorador.
struct FileItem: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let isSymlink: Bool
    /// Para archivos viene del sistema; para carpetas se calcula en segundo plano.
    var size: Int64?
    let modified: Date?
    let created: Date?
    let kind: String
    let tags: [String]

    /// Carpeta "navegable" (las apps y paquetes se abren, no se navegan).
    var isFolderLike: Bool { isDirectory && !isPackage }

    var sortSize: Int64 { size ?? -1 }
    var sortModified: Date { modified ?? .distantPast }
    var sortCreated: Date { created ?? .distantPast }

    /// Solo datos de `stat` (rápidos y sin disparar permisos de privacidad de macOS).
    /// El tipo y si es un paquete salen de la extensión, sin mirar adentro de la carpeta:
    /// así listar tu carpeta de inicio no se traba esperando el permiso de Escritorio/Documentos.
    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey,
    ]

    static func make(_ url: URL) -> FileItem? {
        guard let v = try? url.resourceValues(forKeys: Set(resourceKeys)) else { return nil }
        let isDir = v.isDirectory ?? false
        let ext = url.pathExtension
        let type = ext.isEmpty ? nil : UTType(filenameExtension: ext, conformingTo: isDir ? .directory : .data)
        let isPackage = isDir && (type?.conforms(to: .package) ?? false || type?.conforms(to: .bundle) ?? false)
        let kind: String
        if isDir && !isPackage {
            kind = L("Carpeta")
        } else if let t = type, !t.isDynamic, let d = t.localizedDescription {
            kind = d
        } else {
            kind = ext.isEmpty ? L("Documento") : L("Archivo %@", ext.uppercased())
        }
        var size: Int64? = nil
        if !isDir, let s = v.fileSize { size = Int64(s) }
        var tags: [String] = []
        if !isDir { tags = (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? [] }
        return FileItem(
            url: url,
            name: url.lastPathComponent,
            isDirectory: isDir,
            isPackage: isPackage,
            isHidden: v.isHidden ?? url.lastPathComponent.hasPrefix("."),
            isSymlink: v.isSymbolicLink ?? false,
            size: size,
            modified: v.contentModificationDate,
            created: v.creationDate,
            kind: kind,
            tags: tags
        )
    }
}

enum ViewMode: String, CaseIterable, Identifiable {
    case details, icons, columns
    var id: String { rawValue }
    var title: String {
        switch self {
        case .details: return L("Detalles")
        case .icons: return L("Íconos")
        case .columns: return L("Columnas")
        }
    }
    var symbol: String {
        switch self {
        case .details: return "list.bullet"
        case .icons: return "square.grid.2x2"
        case .columns: return "rectangle.split.3x1"
        }
    }
}

enum SortField: String, CaseIterable, Identifiable {
    case name, modified, created, size, kind
    var id: String { rawValue }
    var title: String {
        switch self {
        case .name: return L("Nombre")
        case .modified: return L("Fecha de modificación")
        case .created: return L("Fecha de creación")
        case .size: return L("Tamaño")
        case .kind: return L("Tipo")
        }
    }
    func comparator(ascending: Bool) -> KeyPathComparator<FileItem> {
        let order: SortOrder = ascending ? .forward : .reverse
        switch self {
        case .name: return KeyPathComparator(\FileItem.name, comparator: String.StandardComparator.localizedStandard, order: order)
        case .modified: return KeyPathComparator(\FileItem.sortModified, order: order)
        case .created: return KeyPathComparator(\FileItem.sortCreated, order: order)
        case .size: return KeyPathComparator(\FileItem.sortSize, order: order)
        case .kind: return KeyPathComparator(\FileItem.kind, comparator: String.StandardComparator.localizedStandard, order: order)
        }
    }
}
