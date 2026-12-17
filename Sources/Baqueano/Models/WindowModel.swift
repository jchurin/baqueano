import Foundation
import AppKit
import Observation

struct QuickLookItem: Identifiable {
    let urls: [URL]
    var index: Int
    var id: String { urls.map(\.path).joined(separator: "|") }
    var current: URL { urls[index] }
}

/// Estado de una ventana: pestañas, panel doble opcional y panel de vista previa.
@MainActor
@Observable
final class WindowModel {
    var tabs: [BrowserTab]
    var selectedTabID: UUID
    /// Segundo panel (estilo Total Commander / ForkLift) para copiar entre carpetas sin abrir otra ventana.
    var secondary: BrowserTab?
    var secondaryActive = false
    var showPreview: Bool = Prefs.showPreview {
        didSet { UserDefaults.standard.set(showPreview, forKey: Prefs.showPreviewKey) }
    }
    var quickLook: QuickLookItem?

    init(start: URL? = Prefs.startLocation) {
        Perf.log("nuevo WindowModel")
        let first = BrowserTab(location: start)
        tabs = [first]
        selectedTabID = first.id
    }

    var currentTab: BrowserTab { tabs.first { $0.id == selectedTabID } ?? tabs[0] }

    /// Panel sobre el que actúan los comandos.
    var active: BrowserTab {
        if secondaryActive, let s = secondary { return s }
        return currentTab
    }

    /// El otro panel (para "Copiar al otro panel").
    var inactive: BrowserTab? {
        guard let s = secondary else { return nil }
        return secondaryActive ? currentTab : s
    }

    var allTabs: [BrowserTab] { tabs + (secondary.map { [$0] } ?? []) }

    func newTab(at url: URL? = nil) {
        let tab = BrowserTab(location: url ?? active.location ?? Prefs.startLocation, viewMode: active.viewMode)
        if let i = tabs.firstIndex(where: { $0.id == selectedTabID }) { tabs.insert(tab, at: i + 1) } else { tabs.append(tab) }
        selectedTabID = tab.id
        secondaryActive = false
    }

    func closeTab(_ id: UUID) {
        guard tabs.count > 1, let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: i)
        if selectedTabID == id { selectedTabID = tabs[min(i, tabs.count - 1)].id }
    }

    func selectTab(offset: Int) {
        guard let i = tabs.firstIndex(where: { $0.id == selectedTabID }) else { return }
        selectedTabID = tabs[(i + offset + tabs.count) % tabs.count].id
        secondaryActive = false
    }

    func toggleDualPane() {
        if secondary == nil {
            secondary = BrowserTab(location: currentTab.location, viewMode: .details)
            secondaryActive = true
        } else {
            secondary = nil
            secondaryActive = false
        }
    }

    func transferToOtherPane(move: Bool) {
        guard let other = inactive, let dest = other.location else { NSSound.beep(); return }
        let urls = active.targetURLs
        guard !urls.isEmpty else { NSSound.beep(); return }
        OperationCenter.shared.transfer(urls, to: dest, move: move)
    }

    func toggleQuickLook() {
        if quickLook != nil { quickLook = nil; return }
        let sel = active.selectedItems.map(\.url)
        if !sel.isEmpty { quickLook = QuickLookItem(urls: sel, index: 0); return }
        NSSound.beep()
    }
}

/// Relaciona cada NSWindow con su modelo para que el menú y el teclado actúen sobre la ventana activa.
@MainActor
final class WindowRegistry {
    static let shared = WindowRegistry()
    private var map: [ObjectIdentifier: WindowModel] = [:]
    private var observers: [ObjectIdentifier: NSObjectProtocol] = [:]

    func register(_ window: NSWindow, _ model: WindowModel) {
        let key = ObjectIdentifier(window)
        map[key] = model
        window.tabbingMode = .disallowed // las pestañas son nuestras
        if observers[key] == nil {
            observers[key] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.map[key] = nil
                    if let o = self?.observers.removeValue(forKey: key) { NotificationCenter.default.removeObserver(o) }
                }
            }
        }
    }

    func model(for window: NSWindow) -> WindowModel? {
        if let m = map[ObjectIdentifier(window)] { return m }
        if let parent = window.sheetParent { return map[ObjectIdentifier(parent)] }
        return nil
    }

    var active: WindowModel? {
        if let w = NSApp.keyWindow, let m = model(for: w) { return m }
        if let w = NSApp.mainWindow, let m = model(for: w) { return m }
        return map.values.first
    }

    var activeTab: BrowserTab? { active?.active }

    func refreshAll() {
        for m in map.values {
            for t in m.allTabs { t.load(keepSelection: true) }
        }
    }

    func redisplayAll() {
        for m in map.values {
            for t in m.allTabs { t.refreshDisplay() }
        }
    }
}
