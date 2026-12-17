import Foundation
import AppKit
import Observation
import SwiftUI

/// Cortar / Copiar / Pegar archivos al estilo Windows.
/// Lo cortado queda semitransparente hasta que se pega (mover), y además se escribe
/// en el portapapeles del sistema, así que copiar acá y pegar en el Finder (o al revés) funciona.
@MainActor
@Observable
final class FileClipboard {
    static let shared = FileClipboard()

    private(set) var urls: [URL] = []
    private(set) var isCut = false
    private var changeCount = -1
    private var cutPaths: Set<String> = []

    func set(_ urls: [URL], cut: Bool) {
        guard !urls.isEmpty else { return }
        self.urls = urls
        isCut = cut
        cutPaths = cut ? Set(urls.map(\.path)) : []
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls.map { $0 as NSURL })
        changeCount = pb.changeCount
    }

    /// Lo que hay para pegar. Si alguien copió archivos en otra app, se usan esos (como copia).
    func contents() -> (urls: [URL], cut: Bool) {
        let pb = NSPasteboard.general
        if pb.changeCount == changeCount, !urls.isEmpty { return (urls, isCut) }
        if isCut { clear() }
        let read = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return (read, false)
    }

    var hasContents: Bool {
        let pb = NSPasteboard.general
        if pb.changeCount == changeCount, !urls.isEmpty { return true }
        return pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    func isCutPending(_ url: URL) -> Bool { isCut && cutPaths.contains(url.path) }

    func clear() {
        urls = []
        isCut = false
        cutPaths = []
    }
}

/// Carpetas ancladas a "Acceso rápido" (incluidas carpetas de red, que el Finder de Tahoe dejó de permitir).
@MainActor
@Observable
final class PinStore {
    static let shared = PinStore()
    private let key = "pinnedFolders"
    private(set) var pins: [URL] = []

    init() {
        if let paths = UserDefaults.standard.stringArray(forKey: key) {
            pins = paths.map { URL(fileURLWithPath: $0) }
        } else {
            let fm = FileManager.default
            pins = [
                fm.homeDirectoryForCurrentUser,
                fm.urls(for: .desktopDirectory, in: .userDomainMask).first,
                fm.urls(for: .documentDirectory, in: .userDomainMask).first,
                fm.urls(for: .downloadsDirectory, in: .userDomainMask).first,
                fm.urls(for: .picturesDirectory, in: .userDomainMask).first,
                URL(fileURLWithPath: "/Applications"),
            ].compactMap { $0 }
        }
    }

    func isPinned(_ url: URL) -> Bool { pins.contains { $0.path == url.path } }

    func pin(_ url: URL) {
        guard !isPinned(url) else { return }
        pins.append(url)
        save()
    }

    func unpin(_ url: URL) {
        pins.removeAll { $0.path == url.path }
        save()
    }

    func move(from: IndexSet, to: Int) {
        pins.move(fromOffsets: from, toOffset: to)
        save()
    }

    private func save() {
        UserDefaults.standard.set(pins.map(\.path), forKey: key)
    }
}
