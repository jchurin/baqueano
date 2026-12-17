import Foundation
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import SwiftUI

enum IconCache {
    private static let cache = NSCache<NSString, NSImage>()
    private static var byType: [String: NSImage] = [:]
    private static let folder = NSWorkspace.shared.icon(for: .folder)

    /// Carpetas con ícono propio (Inicio, Desktop, Applications…): vale la pena el ícono exacto.
    private static let specialFolders: Set<String> = {
        let fm = FileManager.default
        var s: Set<String> = ["/Applications", "/System", "/Library", "/Users", "/Applications/Utilities", "/System/Applications"]
        s.insert(fm.homeDirectoryForCurrentUser.path)
        let dirs: [FileManager.SearchPathDirectory] = [.desktopDirectory, .documentDirectory, .downloadsDirectory,
                                                       .picturesDirectory, .musicDirectory, .moviesDirectory,
                                                       .libraryDirectory, .sharedPublicDirectory, .applicationDirectory]
        for d in dirs { if let u = fm.urls(for: d, in: .userDomainMask).first { s.insert(u.path) } }
        return s
    }()

    /// Ícono exacto de un archivo (lento: lo pide a NSWorkspace). Para la barra lateral y la vista previa.
    static func icon(for url: URL) -> NSImage {
        let key = url.path as NSString
        if let img = cache.object(forKey: key) { return img }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(img, forKey: key)
        return img
    }

    /// Ícono inmediato según el tipo, sin tocar el disco (para listas largas).
    static func quick(_ item: FileItem) -> NSImage {
        if item.isFolderLike {
            // Carpetas especiales: el ícono exacto solo si ya está en caché (si no, llega en segundo plano).
            if specialFolders.contains(item.url.path), let img = cache.object(forKey: item.url.path as NSString) { return img }
            return folder
        }
        let ext = item.url.pathExtension.lowercased()
        if let img = byType[ext] { return img }
        let type = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? .data)
        let img = NSWorkspace.shared.icon(for: type)
        byType[ext] = img
        return img
    }

    /// Las apps y paquetes tienen ícono propio: se carga en segundo plano y reemplaza al genérico.
    static func needsExact(_ item: FileItem) -> Bool { item.isPackage || specialFolders.contains(item.url.path) }

    static func exactAsync(_ url: URL) async -> NSImage {
        if let img = cache.object(forKey: url.path as NSString) { return img }
        let img = await Task.detached(priority: .userInitiated) { NSWorkspace.shared.icon(forFile: url.path) }.value
        cache.setObject(img, forKey: url.path as NSString)
        return img
    }
}

enum Thumbnailer {
    private static let cache = NSCache<NSString, NSImage>()

    static func thumbnail(for url: URL, size: CGFloat) async -> NSImage? {
        let key = "\(url.path)#\(Int(size))" as NSString
        if let c = cache.object(forKey: key) { return c }
        let scale = await MainActor.run { NSScreen.main?.backingScaleFactor ?? 2 }
        let req = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: size, height: size),
            scale: scale,
            representationTypes: .thumbnail
        )
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) else { return nil }
        let img = rep.nsImage
        cache.setObject(img, forKey: key)
        return img
    }
}

/// Ítem de menú de AppKit que ejecuta un closure (para menús construidos al vuelo).
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, image: NSImage? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.target = self
        if let image {
            image.size = NSSize(width: 16, height: 16)
            self.image = image
        }
    }

    required init(coder: NSCoder) { fatalError("no usado") }

    @objc private func fire() { handler() }
}

/// Ícono de una fila: aparece al instante y, si es una app, se cambia por su ícono real.
struct FileIconView: View {
    let item: FileItem
    let size: CGFloat
    /// Pedir siempre el ícono exacto (en segundo plano), p. ej. para la vista previa.
    var exactAlways = false
    @State private var exact: NSImage?

    var body: some View {
        Image(nsImage: exact ?? IconCache.quick(item))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .task(id: item.url) {
                exact = nil
                if exactAlways || IconCache.needsExact(item) { exact = await IconCache.exactAsync(item.url) }
            }
    }
}
