import SwiftUI
import AppKit

@main
struct BaqueanoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        Prefs.registerDefaults()
    }

    var body: some Scene {
        WindowGroup("Baqueano", id: "browser") {
            BrowserWindowView()
                .frame(minWidth: 760, minHeight: 440)
        }
        .defaultSize(width: 1240, height: 780)
        .commands { AppCommands() }

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = AppIcon.make()
        KeyboardRouter.shared.install()
        Perf.startStallWatch()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }
}

/// Ícono dibujado en código (carpeta sobre degradé), así no hace falta un .icns.
enum AppIcon {
    static func make() -> NSImage {
        let size = NSSize(width: 512, height: 512)
        return NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 40, dy: 40)
            let bg = NSBezierPath(roundedRect: inset, xRadius: 96, yRadius: 96)
            NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.42, blue: 0.86, alpha: 1),
                                NSColor(calibratedRed: 0.05, green: 0.22, blue: 0.52, alpha: 1)])?
                .draw(in: bg, angle: -90)
            let config = NSImage.SymbolConfiguration(pointSize: 250, weight: .regular)
                .applying(.init(paletteColors: [NSColor(calibratedRed: 1, green: 0.80, blue: 0.30, alpha: 1)]))
            if let symbol = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                let s = symbol.size
                symbol.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2 + 10, width: s.width, height: s.height))
            }
            let compass = NSImage.SymbolConfiguration(pointSize: 110, weight: .bold)
                .applying(.init(paletteColors: [NSColor(calibratedRed: 0.05, green: 0.22, blue: 0.52, alpha: 1)]))
            if let c = NSImage(systemSymbolName: "location.north.fill", accessibilityDescription: nil)?.withSymbolConfiguration(compass) {
                let s = c.size
                c.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2 - 10, width: s.width, height: s.height))
            }
            return true
        }
    }
}

struct AppCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(L("Nueva pestaña")) { Act.window?.newTab() }
                .keyboardShortcut("t")
            Divider()
            Button(L("Nueva carpeta")) { Act.tab?.newFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button(L("Nuevo documento de texto")) { Act.tab?.newTextFile() }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button(L("Abrir")) { Act.tab?.openSelection() }
                .keyboardShortcut("o")
            Button(L("Renombrar")) { Act.tab?.beginRename() }
            Button(L("Comprimir")) { if let t = Act.tab { OperationCenter.shared.compress(t.targetURLs) } }
            Divider()
            Button(L("Mover a la papelera")) { Act.tab?.trashSelection() }
            Button(L("Eliminar definitivamente…")) { Act.tab?.deleteSelectionPermanently() }
        }

        CommandGroup(replacing: .undoRedo) {
            Button(L("Deshacer")) {
                if Act.isEditingText { Act.sendToText("undo:") } else { OperationCenter.shared.undo() }
            }
            .keyboardShortcut("z")
            Button(L("Rehacer")) { Act.sendToText("redo:") }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .pasteboard) {
            Button(L("Cortar")) {
                if Act.isEditingText { Act.sendToText("cut:") } else { Act.tab?.cut() }
            }
            .keyboardShortcut("x")
            Button(L("Copiar")) {
                if Act.isEditingText { Act.sendToText("copy:") } else { Act.tab?.copy() }
            }
            .keyboardShortcut("c")
            Button(L("Pegar")) {
                if Act.isEditingText { Act.sendToText("paste:") } else { Act.tab?.paste() }
            }
            .keyboardShortcut("v")
            Button(L("Duplicar")) { if let t = Act.tab { OperationCenter.shared.duplicate(t.targetURLs) } }
                .keyboardShortcut("d")
            Button(L("Copiar ruta")) { Act.tab?.copyPath() }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Divider()
            Button(L("Copiar al otro panel")) { Act.window?.transferToOtherPane(move: false) }
                .keyboardShortcut("c", modifiers: [.command, .control])
            Button(L("Mover al otro panel")) { Act.window?.transferToOtherPane(move: true) }
                .keyboardShortcut("x", modifiers: [.command, .control])
            Divider()
            Button(L("Seleccionar todo")) {
                if Act.isEditingText { Act.sendToText("selectAll:") } else { Act.tab?.selectAll() }
            }
            .keyboardShortcut("a")
            Button(L("Buscar")) { NotificationCenter.default.post(name: .focusSearch, object: Act.tab) }
                .keyboardShortcut("f")
        }

        CommandGroup(after: .toolbar) {
            Button(L("Detalles")) { Act.tab?.viewMode = .details }.keyboardShortcut("1")
            Button(L("Íconos")) { Act.tab?.viewMode = .icons }.keyboardShortcut("2")
            Button(L("Columnas")) { Act.tab?.viewMode = .columns }.keyboardShortcut("3")
            Divider()
            Button(L("Mostrar u ocultar archivos ocultos")) {
                Prefs.showHidden.toggle()
                WindowRegistry.shared.refreshAll()
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            Button(L("Mostrar u ocultar extensiones")) {
                Prefs.showExtensions.toggle()
                WindowRegistry.shared.redisplayAll()
            }
            Button(L("Panel de vista previa")) { Act.window?.showPreview.toggle() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button(L("Panel doble")) { Act.window?.toggleDualPane() }
                .keyboardShortcut("\\")
            Divider()
            Button(L("Actualizar")) { Act.tab?.load(keepSelection: true) }
                .keyboardShortcut("r")
            Divider()
        }

        CommandMenu(L("Ir")) {
            Button(L("Atrás")) { Act.tab?.goBack() }.keyboardShortcut("[")
            Button(L("Adelante")) { Act.tab?.goForward() }.keyboardShortcut("]")
            Button(L("Carpeta superior")) { Act.tab?.goUp() }.keyboardShortcut(.upArrow)
            Divider()
            Button(L("Ir a la ruta…")) { NotificationCenter.default.post(name: .focusAddressBar, object: Act.tab) }
                .keyboardShortcut("l")
            Button(L("Ir a la carpeta…")) { NotificationCenter.default.post(name: .focusAddressBar, object: Act.tab) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            Button(L("Esta Mac")) { Act.tab?.navigate(to: nil) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button(L("Inicio")) { Act.tab?.navigate(to: FileManager.default.homeDirectoryForCurrentUser) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button(L("Escritorio")) { Act.tab?.navigate(to: FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button(L("Descargas")) { Act.tab?.navigate(to: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Button(L("Aplicaciones")) { Act.tab?.navigate(to: URL(fileURLWithPath: "/Applications")) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Divider()
            Button(L("Pestaña siguiente")) { Act.window?.selectTab(offset: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button(L("Pestaña anterior")) { Act.window?.selectTab(offset: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
        }
    }
}
