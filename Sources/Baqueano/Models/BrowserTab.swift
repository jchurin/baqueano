import Foundation
import AppKit
import Observation

/// Una pestaña (o un panel) del explorador: ubicación, historial, contenido y selección.
@MainActor
@Observable
final class BrowserTab: Identifiable {
    let id = UUID()

    /// nil = "Esta Mac" (vista de discos estilo "Este equipo" de Windows).
    private(set) var location: URL?
    private var backStack: [URL?] = []
    private var forwardStack: [URL?] = []

    private(set) var items: [FileItem] = []
    /// Datos de la carpeta actual (para la vista previa), leídos en segundo plano.
    private(set) var locationItem: FileItem?
    /// Lo que se ve: filtrado, ordenado y con las carpetas primero.
    private(set) var displayed: [FileItem] = []

    var selection: Set<URL> = [] {
        didSet {
            if Perf.enabled, selection != oldValue, let ms = Perf.since("clic") { Perf.log("selección: \(ms)ms desde el clic") }
        }
    }
    /// Ancla para selección con ⇧ en íconos y columnas.
    var anchor: URL?
    var sortOrder: [KeyPathComparator<FileItem>] = [SortField.name.comparator(ascending: true)] {
        didSet { refreshDisplay() }
    }
    var viewMode: ViewMode
    var filterText = "" {
        didSet {
            if filterText.isEmpty { searchResults = nil; searchTask?.cancel(); searchToken?.cancel(); isSearching = false }
            refreshDisplay()
        }
    }
    private(set) var searchResults: [FileItem]?
    private(set) var isSearching = false
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    var renaming: URL?
    /// Columnas que entran en la grilla de íconos (para mover la selección con ↑ ↓).
    var gridColumns = 1

    private var loadTask: Task<Void, Never>?
    private var sizeToken: CancelToken?
    private var searchTask: Task<Void, Never>?
    private var searchToken: CancelToken?
    private var reloadTask: Task<Void, Never>?
    private var watcher: DirectoryWatcher?
    private var loadInFlight = false
    private var locationIsLocal = true
    private var loadGeneration = 0
    private var reloadPending = false
    private var pendingSizes: [URL: Int64] = [:]
    private var sizeFlushScheduled = false

    init(location: URL?, viewMode: ViewMode = Prefs.defaultView) {
        self.location = location
        self.viewMode = viewMode
        Perf.log("nueva BrowserTab \(id.uuidString.prefix(4)) en \(location?.lastPathComponent ?? "EstaMac")")
        load()
    }

    // MARK: Títulos

    var title: String {
        guard let location else { return L("Esta Mac") }
        if location.path == "/" { return VolumeService.name(for: location) }
        return location.lastPathComponent
    }

    var isSearchActive: Bool { searchResults != nil }

    func displayName(_ item: FileItem) -> String {
        // Siempre el nombre real del archivo o carpeta (Desktop, no "Escritorio"):
        // así coincide con lo que se ve en Terminal y en las rutas.
        if Prefs.showExtensions || item.isDirectory { return item.name }
        let ext = (item.name as NSString).pathExtension
        return ext.isEmpty ? item.name : (item.name as NSString).deletingPathExtension
    }

    // MARK: Navegación

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { location != nil }

    func navigate(to url: URL?, select: URL? = nil) {
        let target = url?.standardizedFileURL
        if target?.path == location?.path, target != nil || location == nil {
            if let select { selection = [select] }
            return
        }
        backStack.append(location)
        if backStack.count > 100 { backStack.removeFirst() }
        forwardStack.removeAll()
        setLocation(target, select: select)
    }

    func goBack() {
        guard let prev = backStack.popLast() else { NSSound.beep(); return }
        forwardStack.append(location)
        setLocation(prev, select: location)
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { NSSound.beep(); return }
        backStack.append(location)
        setLocation(next, select: nil)
    }

    /// Sube un nivel y deja seleccionada la carpeta de la que venías (como Windows).
    func goUp() {
        guard let loc = location else { NSSound.beep(); return }
        if loc.path == "/" { navigate(to: nil); return }
        navigate(to: loc.deletingLastPathComponent(), select: loc)
    }

    /// Para la barra de dirección: acepta rutas pegadas, "~/..." y rutas a archivos.
    @discardableResult
    func go(toPath raw: String) -> Bool {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("file://"), let u = URL(string: text) { text = u.path }
        if text.isEmpty || (text.lowercased() == "esta mac" || text.lowercased() == "this mac") { navigate(to: nil); return true }
        text = (text as NSString).expandingTildeInPath
        if !text.hasPrefix("/"), let loc = location { text = loc.appendingPathComponent(text).path }
        let url = URL(fileURLWithPath: text)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            NSSound.beep()
            return false
        }
        if isDir.boolValue && !(FileItem.make(url)?.isPackage ?? false) {
            navigate(to: url)
        } else {
            navigate(to: url.deletingLastPathComponent(), select: url)
        }
        return true
    }

    private func setLocation(_ url: URL?, select: URL?) {
        Perf.mark("navegar")
        location = url
        locationItem = nil
        selection = select.map { [$0] } ?? []
        anchor = select
        renaming = nil
        if !filterText.isEmpty { filterText = "" }
        searchResults = nil
        errorMessage = nil
        // Como el Finder: se sigue viendo la carpeta anterior hasta que llega la nueva
        // (vaciar la lista y volver a llenarla rehacía toda la tabla). Si tarda, se vacía.
        load(pendingSelection: select)
    }

    // MARK: Carga

    func load(keepSelection: Bool = false, pendingSelection: URL? = nil, file: String = #fileID, line: Int = #line) {
        if Perf.enabled { Perf.log("load \(location?.lastPathComponent ?? "EstaMac") desde \(file):\(line) [pestaña \(id.uuidString.prefix(4))]") }
        // Una recarga mientras ya hay una lectura en curso no la cancela: se encola una sola.
        if keepSelection && loadInFlight { reloadPending = true; return }
        let isRefresh = keepSelection && watcher != nil
        loadTask?.cancel()
        if !isRefresh {
            sizeToken?.cancel()
            watcher = nil
        }
        guard let dir = location else {
            items = []
            refreshDisplay()
            isLoading = false
            errorMessage = nil
            return
        }
        let hidden = Prefs.showHidden
        let t0 = Perf.now()
        loadInFlight = true
        loadGeneration += 1
        let generation = loadGeneration
        // La lectura arranca ya, sin esperar turno en el hilo principal.
        let read = Task.detached(priority: .userInitiated) { () -> (Result<[FileItem], Error>, FileItem?, Bool) in
            (Result { try FileOps.list(dir, showHidden: hidden) }, FileItem.make(dir), FileOps.isLocalVolume(dir))
        }
        if !isRefresh {
            // Si la carpeta nueva tarda (disco lento, permiso de privacidad pendiente), se muestra vacía con "cargando".
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.loadGeneration == generation, self.loadInFlight else { return }
                self.items = []
                self.displayed = []
                self.isLoading = true
            }
        }
        loadTask = Task { [weak self] in
            defer { self?.finishLoad(generation) }
            let (result, folderInfo, isLocal) = await read.value
            let listMs = Int((Perf.now() - t0) * 1000)
            guard let self, !Task.isCancelled, self.location?.path == dir.path else { return }
            self.isLoading = false
            self.locationItem = folderInfo
            self.locationIsLocal = isLocal
            switch result {
            case .success(let list):
                self.errorMessage = nil
                let merged = list.map { item -> FileItem in
                    var i = item
                    if i.isFolderLike {
                        i.size = FolderSizeService.shared.cached(i.url)
                            ?? self.items.first(where: { $0.url == i.url })?.size
                    }
                    return i
                }
                // Si es una recarga y no cambió nada, no se toca la lista (ni se redibuja).
                if isRefresh && Self.sameContents(merged, self.items) {
                    if Perf.enabled { Perf.log("recarga sin cambios en \(dir.lastPathComponent): \(listMs)ms") }
                    return
                }
                self.items = merged
            case .failure(let error):
                self.items = []
                self.errorMessage = Self.describe(error, dir: dir)
            }
            let urls = Set(self.items.map(\.url))
            if keepSelection {
                self.selection = self.selection.intersection(urls)
            } else if let p = pendingSelection, urls.contains(p) {
                self.selection = [p]
            }
            if let r = self.renaming, !urls.contains(r) { self.renaming = nil }
            self.refreshDisplay()
            if Perf.enabled {
                let n = self.items.count
                Perf.log("carga de \(dir.lastPathComponent): \(n) elementos, lectura de disco \(listMs)ms, \(Perf.since("navegar") ?? -1)ms desde navegar")
                DispatchQueue.main.async { Perf.log("  pintada: \(Perf.since("navegar") ?? -1)ms desde navegar") }
            }
            if self.watcher == nil { self.startWatching(dir) }
            self.computeFolderSizes(dir)
        }
    }

    private func finishLoad(_ generation: Int) {
        guard generation == loadGeneration else { return }   // ya empezó otra carga
        loadInFlight = false
        if reloadPending {
            reloadPending = false
            load(keepSelection: true)
        }
    }

    /// Mismos archivos con los mismos datos (los tamaños de carpeta no cuentan: se calculan aparte).
    private static func sameContents(_ a: [FileItem], _ b: [FileItem]) -> Bool {
        guard a.count == b.count else { return false }
        func key(_ i: FileItem) -> String {
            "\(i.name)|\(i.modified?.timeIntervalSince1970 ?? 0)|\(i.isFolderLike ? -1 : (i.size ?? -1))|\(i.isHidden)|\(i.tags.joined(separator: ","))"
        }
        return Set(a.map(key)) == Set(b.map(key))
    }

    private static func describe(_ error: Error, dir: URL) -> String {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadNoPermissionError {
            return L("No hay permiso para ver “%@”. Si es una carpeta protegida, habilitá Baqueano en Ajustes del Sistema → Privacidad y seguridad → Acceso total al disco.", dir.lastPathComponent)
        }
        return error.localizedDescription
    }

    private func startWatching(_ dir: URL) {
        watcher = DirectoryWatcher(url: dir) { [weak self] in
            guard let self else { return }
            Perf.log("cambio detectado en \(dir.lastPathComponent)")
            self.reloadTask?.cancel()
            self.reloadTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 400_000_000)
                FolderSizeService.shared.invalidate(dir)
                guard let self, !Task.isCancelled else { return }
                self.load(keepSelection: true)
            }
        }
    }

    private func computeFolderSizes(_ dir: URL) {
        guard Prefs.calcFolderSizes, locationIsLocal else { return }
        let folders = items.filter { $0.isFolderLike && $0.size == nil }.map(\.url)
        guard !folders.isEmpty else { return }
        let token = CancelToken()
        sizeToken = token
        Task { [weak self] in
            for f in folders {
                if token.isCancelled { return }
                let s = await FolderSizeService.shared.computeAsync(f, cancel: token)
                guard let self, !token.isCancelled, self.location?.path == dir.path, let s else { continue }
                self.pendingSizes[f] = s
                self.scheduleSizeFlush()
            }
        }
    }

    /// Los tamaños de carpeta llegan de a uno: se aplican juntos cada 0,4 s, y solo se
    /// reordena la lista si está ordenada por tamaño (si no, se actualiza en el lugar).
    private func scheduleSizeFlush() {
        guard !sizeFlushScheduled else { return }
        sizeFlushScheduled = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self else { return }
            self.sizeFlushScheduled = false
            let sizes = self.pendingSizes
            self.pendingSizes = [:]
            guard !sizes.isEmpty else { return }
            Perf.measure("aplicar \(sizes.count) tamaños") {
                for i in self.items.indices { if let s = sizes[self.items[i].url] { self.items[i].size = s } }
                if self.sortField == .size {
                    self.refreshDisplay()
                } else {
                    var shown = self.displayed
                    for i in shown.indices { if let s = sizes[shown[i].url] { shown[i].size = s } }
                    self.displayed = shown
                }
            }
        }
    }

    func refreshDisplay() {
        Perf.measure("ordenar y filtrar \(items.count)") { rebuildDisplay() }
    }

    private func rebuildDisplay() {
        var base = searchResults ?? items
        if searchResults == nil && !filterText.isEmpty {
            base = base.filter { $0.name.localizedCaseInsensitiveContains(filterText) }
        }
        var sorted = base.sorted(using: sortOrder)
        if Prefs.foldersFirst {
            sorted = sorted.filter(\.isFolderLike) + sorted.filter { !$0.isFolderLike }
        }
        displayed = sorted
    }

    // MARK: Búsqueda (Spotlight en la carpeta actual y subcarpetas)

    func runDeepSearch() {
        guard let dir = location, !filterText.isEmpty else { return }
        searchTask?.cancel()
        searchToken?.cancel()
        let token = CancelToken()
        searchToken = token
        isSearching = true
        let q = filterText
        let hidden = Prefs.showHidden
        searchTask = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { FileOps.search(q, in: dir, showHidden: hidden, cancel: token) }.value
            guard let self, !Task.isCancelled, !token.isCancelled, self.filterText == q else { return }
            self.searchResults = found
            self.isSearching = false
            self.refreshDisplay()
        }
    }

    // MARK: Selección

    var selectedItems: [FileItem] { displayed.filter { selection.contains($0.url) } }

    /// URLs sobre las que actúan los comandos. En vista de columnas, sin selección,
    /// actúa sobre la carpeta actual (la resaltada en la columna anterior, como el Finder).
    var targetURLs: [URL] {
        let sel = displayed.filter { selection.contains($0.url) }.map(\.url)
        if sel.isEmpty, viewMode == .columns, let loc = location { return [loc] }
        return sel
    }

    func click(_ url: URL) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(url) { selection.remove(url) } else { selection.insert(url) }
            anchor = url
        } else if flags.contains(.shift), let a = anchor,
                  let i = displayed.firstIndex(where: { $0.url == a }),
                  let j = displayed.firstIndex(where: { $0.url == url }) {
            selection = Set(displayed[min(i, j)...max(i, j)].map(\.url))
        } else {
            selection = [url]
            anchor = url
        }
    }

    func selectAll() { selection = Set(displayed.map(\.url)) }

    /// Mueve la selección con el teclado (íconos y columnas; la tabla lo hace sola).
    func moveSelection(by delta: Int, extend: Bool) {
        guard !displayed.isEmpty else { return }
        let current = anchor.flatMap { a in displayed.firstIndex { $0.url == a } }
            ?? displayed.lastIndex { selection.contains($0.url) }
        let next: Int
        if let current { next = max(0, min(displayed.count - 1, current + delta)) }
        else { next = delta >= 0 ? 0 : displayed.count - 1 }
        let url = displayed[next].url
        if extend { selection.insert(url) } else { selection = [url] }
        anchor = url
    }

    private var typeBuffer = ""
    private var typeTime = Date.distantPast

    /// Escribir las primeras letras salta al elemento (ambos sistemas lo tienen).
    func typeSelect(_ chars: String) {
        let now = Date()
        if now.timeIntervalSince(typeTime) > 1 { typeBuffer = "" }
        typeTime = now
        typeBuffer += chars
        if let match = displayed.first(where: { $0.name.lowercased().hasPrefix(typeBuffer.lowercased()) }) {
            selection = [match.url]
            anchor = match.url
        }
    }

    // MARK: Abrir

    func open(_ urls: Set<URL>) {
        let targets = displayed.filter { urls.contains($0.url) }
        if targets.count == 1, let t = targets.first, t.isFolderLike {
            navigate(to: t.url)
            return
        }
        for t in targets {
            if t.isFolderLike { WindowRegistry.shared.active?.newTab(at: t.url) }
            else { NSWorkspace.shared.open(t.url) }
        }
    }

    func openSelection() {
        if selection.isEmpty { NSSound.beep(); return }
        open(selection)
    }

    // MARK: Edición

    func beginRename() {
        guard selection.count == 1, let url = selection.first, location != nil else { NSSound.beep(); return }
        renaming = url
    }

    func commitRename(_ item: FileItem, to name: String) {
        guard renaming == item.url else { return }
        renaming = nil
        if let newURL = OperationCenter.shared.rename(item.url, to: name) {
            selection = [newURL]
            anchor = newURL
            load(keepSelection: true)
        }
    }

    func newFolder() {
        guard let dir = location, let url = OperationCenter.shared.createFolder(in: dir) else { NSSound.beep(); return }
        insertAndRename(url)
    }

    func newTextFile() {
        guard let dir = location, let url = OperationCenter.shared.createTextFile(in: dir) else { NSSound.beep(); return }
        insertAndRename(url)
    }

    private func insertAndRename(_ url: URL) {
        if let item = FileItem.make(url), !items.contains(where: { $0.url == url }) {
            items.append(item)
            refreshDisplay()
        }
        selection = [url]
        anchor = url
        renaming = url
    }

    func cut() {
        let urls = targetURLs
        guard !urls.isEmpty else { NSSound.beep(); return }
        FileClipboard.shared.set(urls, cut: true)
    }

    func copy() {
        let urls = targetURLs
        guard !urls.isEmpty else { NSSound.beep(); return }
        FileClipboard.shared.set(urls, cut: false)
    }

    /// Pega en la carpeta actual o, si hay una sola carpeta seleccionada, adentro de ella (como Windows).
    func paste(into explicitTarget: URL? = nil) {
        let (urls, cut) = FileClipboard.shared.contents()
        guard !urls.isEmpty else { NSSound.beep(); return }
        var dest = explicitTarget ?? location
        if explicitTarget == nil, selection.count == 1, let s = selectedItems.first, s.isFolderLike, viewMode != .columns,
           !urls.contains(where: { $0.path == s.url.path }) {
            dest = s.url
        }
        guard let dest else { NSSound.beep(); return }
        OperationCenter.shared.transfer(urls, to: dest, move: cut) { [weak self] dsts in
            if cut { FileClipboard.shared.clear() }
            guard let self, dest.path == self.location?.path else { return }
            self.selection = Set(dsts)
        }
    }

    func trashSelection() {
        let urls = displayed.filter { selection.contains($0.url) }.map(\.url)
        guard !urls.isEmpty else { NSSound.beep(); return }
        OperationCenter.shared.trash(urls)
    }

    func deleteSelectionPermanently() {
        let urls = displayed.filter { selection.contains($0.url) }.map(\.url)
        guard !urls.isEmpty else { NSSound.beep(); return }
        OperationCenter.shared.deletePermanently(urls)
    }

    func copyPath() {
        let urls = targetURLs.isEmpty ? [location].compactMap { $0 } : targetURLs
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
    }

    /// Soltar archivos: en el mismo disco mueve, en otro copia (⌥ fuerza copiar, ⌘ fuerza mover).
    func handleDrop(_ urls: [URL], onto item: FileItem?) {
        let dest: URL?
        if let item, item.isFolderLike { dest = item.url } else { dest = location }
        guard let dest else { return }
        let sources = urls.filter { $0.isFileURL && $0.path != dest.path }
        guard !sources.isEmpty else { return }
        let flags = NSEvent.modifierFlags
        let move: Bool
        if flags.contains(.option) { move = false }
        else if flags.contains(.command) { move = true }
        else { move = sources.allSatisfy { Self.sameVolume($0, dest) } }
        OperationCenter.shared.transfer(sources, to: dest, move: move)
    }

    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        guard let va = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier,
              let vb = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier else { return false }
        return va.isEqual(vb)
    }

    // MARK: Orden

    var sortField: SortField {
        guard let first = sortOrder.first else { return .name }
        for f in SortField.allCases where f.comparator(ascending: true).keyPath == first.keyPath { return f }
        return .name
    }

    var sortAscending: Bool { (sortOrder.first?.order ?? .forward) == .forward }

    func setSort(_ field: SortField, ascending: Bool) {
        sortOrder = [field.comparator(ascending: ascending)]
    }
}
