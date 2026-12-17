import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Menú contextual completo de una sola vez: sin "Mostrar más opciones" (Windows 11)
/// y con lo que al Finder le falta (Cortar, Copiar ruta, Abrir en Terminal, Nuevo documento).
struct FileContextMenu: View {
    let tab: BrowserTab
    let model: WindowModel
    let selection: Set<URL>

    private var items: [FileItem] { tab.displayed.filter { selection.contains($0.url) } }

    var body: some View {
        if selection.isEmpty {
            backgroundMenu
        } else {
            itemMenu
        }
    }

    @ViewBuilder private var backgroundMenu: some View {
        Button { tab.newFolder() } label: { Label(L("Nueva carpeta"), systemImage: "folder.badge.plus") }
        Button { tab.newTextFile() } label: { Label(L("Nuevo documento de texto"), systemImage: "doc.badge.plus") }
        Divider()
        Button { tab.paste() } label: { Label(L("Pegar"), systemImage: "doc.on.clipboard") }
            .disabled(!FileClipboard.shared.hasContents)
        Divider()
        Menu(L("Ordenar por")) {
            ForEach(SortField.allCases) { f in
                Button(f.title + (tab.sortField == f ? (tab.sortAscending ? "  ↑" : "  ↓") : "")) {
                    tab.setSort(f, ascending: tab.sortField == f ? !tab.sortAscending : true)
                }
            }
        }
        Menu(L("Ver")) {
            ForEach(ViewMode.allCases) { m in
                Button(m.title + (tab.viewMode == m ? "  ✓" : "")) { tab.viewMode = m }
            }
        }
        Button(L("Actualizar")) { tab.load(keepSelection: true) }
        Divider()
        if let loc = tab.location {
            Button { openInTerminal(loc) } label: { Label(L("Abrir en Terminal"), systemImage: "terminal") }
            Button { NSWorkspace.shared.activateFileViewerSelecting([loc]) } label: { Label(L("Mostrar en el Finder"), systemImage: "macwindow") }
            Button { tab.copyPath() } label: { Label(L("Copiar ruta"), systemImage: "link") }
            if !PinStore.shared.isPinned(loc) {
                Button { PinStore.shared.pin(loc) } label: { Label(L("Anclar a Acceso rápido"), systemImage: "pin") }
            }
        }
    }

    @ViewBuilder private var itemMenu: some View {
        let single = items.count == 1 ? items.first : nil
        Button(L("Abrir")) { tab.open(selection) }
        if let single, !single.isFolderLike {
            Menu(L("Abrir con")) {
                ForEach(apps(for: single.url), id: \.self) { app in
                    Button(FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")) {
                        NSWorkspace.shared.open([single.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
                Divider()
                Button(L("Otra…")) { chooseApp(for: single.url) }
            }
        }
        if let single, single.isFolderLike {
            Button(L("Abrir en pestaña nueva")) { model.newTab(at: single.url) }
            Button(L("Abrir en el otro panel")) {
                if model.secondary == nil { model.toggleDualPane() }
                if let other = model.inactive ?? model.secondary { other.navigate(to: single.url) }
            }
        }
        Button(L("Vista rápida")) { model.quickLook = QuickLookItem(urls: items.map(\.url), index: 0) }
        Divider()
        Button { selectThenRun { tab.cut() } } label: { Label(L("Cortar"), systemImage: "scissors") }
        Button { selectThenRun { tab.copy() } } label: { Label(L("Copiar"), systemImage: "doc.on.doc") }
        if let single, single.isFolderLike {
            Button { tab.paste(into: single.url) } label: { Label(L("Pegar dentro"), systemImage: "doc.on.clipboard") }
                .disabled(!FileClipboard.shared.hasContents)
        }
        Button { OperationCenter.shared.duplicate(items.map(\.url)) } label: { Label(L("Duplicar"), systemImage: "plus.square.on.square") }
        if model.secondary != nil {
            Button(L("Copiar al otro panel")) { selectThenRun { model.transferToOtherPane(move: false) } }
            Button(L("Mover al otro panel")) { selectThenRun { model.transferToOtherPane(move: true) } }
        }
        Divider()
        if single != nil {
            Button { tab.selection = selection; tab.beginRename() } label: { Label(L("Renombrar"), systemImage: "character.cursor.ibeam") }
        }
        Button { OperationCenter.shared.compress(items.map(\.url)) } label: { Label(L("Comprimir"), systemImage: "doc.zipper") }
        Button { selectThenRun { tab.copyPath() } } label: { Label(L("Copiar ruta"), systemImage: "link") }
        if let single, single.isFolderLike, !PinStore.shared.isPinned(single.url) {
            Button { PinStore.shared.pin(single.url) } label: { Label(L("Anclar a Acceso rápido"), systemImage: "pin") }
        }
        Divider()
        Button { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) } label: { Label(L("Mostrar en el Finder"), systemImage: "macwindow") }
        if let single {
            Button { openInTerminal(single.isFolderLike ? single.url : single.url.deletingLastPathComponent()) } label: {
                Label(L("Abrir en Terminal"), systemImage: "terminal")
            }
        }
        Divider()
        Button(role: .destructive) { OperationCenter.shared.trash(items.map(\.url)) } label: {
            Label(L("Mover a la papelera"), systemImage: "trash")
        }
        Button(role: .destructive) { OperationCenter.shared.deletePermanently(items.map(\.url)) } label: {
            Label(L("Eliminar definitivamente…"), systemImage: "xmark.bin")
        }
    }

    /// Clic derecho sobre algo no seleccionado: actúa sobre eso (como en ambos sistemas).
    private func selectThenRun(_ action: () -> Void) {
        if tab.selection != selection { tab.selection = selection }
        action()
    }

    private func apps(for url: URL) -> [URL] {
        let all = NSWorkspace.shared.urlsForApplications(toOpen: url)
        var seen = Set<String>()
        return all.filter { seen.insert($0.lastPathComponent).inserted }.prefix(15).map { $0 }
    }

    private func chooseApp(for url: URL) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = L("Abrir")
        if panel.runModal() == .OK, let app = panel.url {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

func openInTerminal(_ dir: URL) {
    let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
    NSWorkspace.shared.open([dir], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
}
