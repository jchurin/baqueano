import AppKit

/// Teclado estilo Windows sin perder los atajos del Finder:
///   ↩ abre (en el Finder renombra — la queja clásica), F2 renombra,
///   Supr / ⌫ manda a la papelera, ⇧Supr elimina definitivamente, ⌥⌘⌫ también,
///   Espacio = Quick Look, ⌘↑ / ⌥↑ sube, ⌥← / ⌥→ atrás/adelante, F5 actualiza,
///   ⌘W cierra la pestaña, ⌃Tab cambia de pestaña, Tab cambia de panel en modo doble.
@MainActor
final class KeyboardRouter {
    static let shared = KeyboardRouter()
    private var monitor: Any?

    func install() {
        guard monitor == nil else { return }
        if Perf.enabled {
            NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                Perf.mark("clic")
                return event
            }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let handled: Bool = MainActor.assumeIsolated {
                KeyboardRouter.shared.handle(event)
            }
            return handled ? nil : event
        }
    }

    private func handle(_ e: NSEvent) -> Bool {
        guard let window = NSApp.keyWindow, window.sheetParent == nil,
              let model = WindowRegistry.shared.model(for: window) else { return false }
        // Mientras se escribe en un campo de texto (dirección, búsqueda, renombrar) no se intercepta nada.
        if window.firstResponder is NSText { return false }

        let tab = model.active
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.function, .numericPad, .capsLock])
        let cmd = flags.contains(.command), shift = flags.contains(.shift)
        let opt = flags.contains(.option), ctrl = flags.contains(.control)
        let none = flags.isEmpty

        switch e.keyCode {
        case 36, 76: // Return / Enter
            if none { tab.openSelection(); return true }
            return false
        case 120: // F2
            tab.beginRename(); return true
        case 96: // F5
            tab.load(keepSelection: true); return true
        case 49: // Espacio
            if none { model.toggleQuickLook(); return true }
            return false
        case 51, 117: // ⌫ (Supr en teclados de Mac) / Supr real
            if cmd && opt { tab.deleteSelectionPermanently(); return true }
            if shift { tab.deleteSelectionPermanently(); return true }
            if none || cmd { tab.trashSelection(); return true }
            return false
        case 126: // ↑
            if cmd || opt { tab.goUp(); return true }
            if tab.viewMode != .details && (none || shift) {
                tab.moveSelection(by: tab.viewMode == .icons ? -tab.gridColumns : -1, extend: shift); return true
            }
            return false
        case 125: // ↓
            if cmd { tab.openSelection(); return true }
            if tab.viewMode != .details && (none || shift) {
                tab.moveSelection(by: tab.viewMode == .icons ? tab.gridColumns : 1, extend: shift); return true
            }
            return false
        case 123: // ←
            if opt && !cmd { tab.goBack(); return true }
            if tab.viewMode == .icons && (none || shift) { tab.moveSelection(by: -1, extend: shift); return true }
            if tab.viewMode == .columns && none { tab.goUp(); return true }
            return false
        case 124: // →
            if opt && !cmd { tab.goForward(); return true }
            if tab.viewMode == .icons && (none || shift) { tab.moveSelection(by: 1, extend: shift); return true }
            if tab.viewMode == .columns && none {
                if let item = tab.selectedItems.first, tab.selection.count == 1, item.isFolderLike { tab.navigate(to: item.url) }
                return true
            }
            return false
        case 48: // Tab
            if ctrl { model.selectTab(offset: shift ? -1 : 1); return true }
            if none, model.secondary != nil { model.secondaryActive.toggle(); return true }
            return false
        case 13: // W
            if cmd && !shift && !opt && model.tabs.count > 1 && !model.secondaryActive {
                model.closeTab(model.selectedTabID); return true
            }
            return false
        case 53: // Esc
            if none {
                if !tab.filterText.isEmpty { tab.filterText = ""; return true }
                if !tab.selection.isEmpty { tab.selection = []; return true }
            }
            return false
        default:
            break
        }

        // Escribir para saltar a un elemento.
        if none || flags == .shift, let chars = e.characters, !chars.isEmpty,
           chars.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "_" || $0 == "-" }) {
            tab.typeSelect(chars)
            return true
        }
        return false
    }
}

/// Accesos cortos para menús y botones.
@MainActor
enum Act {
    static var window: WindowModel? { WindowRegistry.shared.active }
    static var tab: BrowserTab? { WindowRegistry.shared.activeTab }

    /// ¿Hay un campo de texto con el foco? Entonces ⌘X/⌘C/⌘V/⌘Z van al texto.
    static var isEditingText: Bool { NSApp.keyWindow?.firstResponder is NSText }

    static func sendToText(_ selector: String) {
        NSApp.sendAction(Selector(selector), to: nil, from: nil)
    }
}
