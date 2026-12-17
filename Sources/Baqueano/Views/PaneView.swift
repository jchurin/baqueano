import SwiftUI
import AppKit

/// Un panel: barra de navegación + dirección + búsqueda, y el contenido en la vista elegida.
struct PaneView: View {
    let tab: BrowserTab
    let model: WindowModel
    let isSecondary: Bool

    private var isActive: Bool { model.secondary == nil || model.secondaryActive == isSecondary }

    var body: some View {
        VStack(spacing: 0) {
            NavigationRow(tab: tab, onInteract: activate)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .top) {
            if model.secondary != nil && isActive {
                Rectangle().fill(Color.accentColor).frame(height: 2)
            }
        }
        .onChange(of: tab.selection) { _, _ in activate() }
    }

    private func activate() {
        if model.secondary != nil && model.secondaryActive != isSecondary {
            model.secondaryActive = isSecondary
        }
    }

    /// La vista de archivos queda siempre montada (rehacer la tabla en cada navegación era lo
    /// que más tardaba); el error y el "cargando" van encima.
    @ViewBuilder private var content: some View {
        if tab.location == nil {
            ThisMacView(tab: tab)
        } else {
            ZStack {
                switch tab.viewMode {
                case .details: DetailsView(tab: tab, model: model)
                case .icons: IconsView(tab: tab, model: model)
                case .columns: ColumnsView(tab: tab, model: model)
                }
                if let error = tab.errorMessage {
                    errorView(error)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .windowBackgroundColor))
                } else if tab.isLoading {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    private func errorView(_ error: String) -> some View {
            ContentUnavailableView {
                Label(L("No se puede abrir esta carpeta"), systemImage: "lock.trianglebadge.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button(L("Volver")) { tab.goBack() }
                Button(L("Abrir Ajustes de privacidad")) {
                    if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(u)
                    }
                }
            }
    }
}

struct NavigationRow: View {
    @Bindable var tab: BrowserTab
    let onInteract: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            NavButton("chevron.left", L("Atrás (⌘[ o ⌥←)"), enabled: tab.canGoBack) { onInteract(); tab.goBack() }
            NavButton("chevron.right", L("Adelante (⌘] o ⌥→)"), enabled: tab.canGoForward) { onInteract(); tab.goForward() }
            NavButton("arrow.up", L("Carpeta superior (⌘↑)"), enabled: tab.canGoUp) { onInteract(); tab.goUp() }
            NavButton("arrow.clockwise", L("Actualizar (⌘R o F5)"), enabled: true) { onInteract(); tab.load(keepSelection: true) }
            AddressBar(tab: tab, onInteract: onInteract)
                .frame(minWidth: 90)
            SearchField(tab: tab, onInteract: onInteract)
                .frame(minWidth: 80, maxWidth: 220)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}

struct NavButton: View {
    let symbol: String
    let help: String
    let enabled: Bool
    let action: () -> Void

    init(_ symbol: String, _ help: String, enabled: Bool, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(help)
    }
}

// MARK: Barra de dirección

/// Migas de pan clicables con menú de subcarpetas en cada flecha (Windows) que se
/// convierten en una ruta editable al hacer clic en el espacio libre o con ⌘L.
/// Se puede pegar una ruta como /Users/juan/Proyectos o ~/Descargas.
struct AddressBar: View {
    let tab: BrowserTab
    let onInteract: () -> Void
    @State private var editing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            if editing {
                TextField(L("Escribí o pegá una ruta"), text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($focused)
                    .onSubmit {
                        if tab.go(toPath: text) { editing = false }
                    }
                    .onExitCommand { editing = false }
                    .onChange(of: focused) { _, f in if !f { editing = false } }
                    .onAppear {
                        text = tab.location?.path ?? ""
                        DispatchQueue.main.async { focused = true }
                    }
            } else {
                HStack(spacing: 0) {
                    BreadcrumbView(tab: tab)
                    Spacer(minLength: 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { onInteract(); editing = true }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(editing ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: editing ? 2 : 1))
        .onReceive(NotificationCenter.default.publisher(for: .focusAddressBar)) { n in
            if (n.object as AnyObject?) === tab { editing = true }
        }
        .help(L("Clic en el espacio libre para escribir una ruta (⌘L)"))
    }
}

struct BreadcrumbView: View {
    let tab: BrowserTab

    private var segments: [(title: String, url: URL?)] {
        var result: [(title: String, url: URL?)] = [(title: L("Esta Mac"), url: nil)]
        guard let loc = tab.location else { return result }
        var chain: [URL] = []
        var u = loc
        while true {
            chain.insert(u, at: 0)
            if u.path == "/" { break }
            u = u.deletingLastPathComponent()
        }
        for url in chain {
            let title = url.path == "/" ? VolumeService.name(for: url) : url.lastPathComponent
            result.append((title: title, url: url))
        }
        return result
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    Button {
                        tab.navigate(to: seg.url)
                    } label: {
                        HStack(spacing: 4) {
                            if seg.url == nil { Image(systemName: "desktopcomputer").font(.system(size: 11)) }
                            Text(seg.title).lineLimit(1)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(CrumbStyle())
                    .dropDestination(for: URL.self) { urls, _ in
                        guard let target = seg.url, let item = FileItem.make(target) else { return false }
                        tab.handleDrop(urls, onto: item)
                        return true
                    }
                    Button {
                        showSubfolderMenu(seg.url)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(CrumbStyle())
                }
            }
            .font(.system(size: 12))
        }
        .defaultScrollAnchor(.trailing)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Menú con las subcarpetas de un nivel (la flechita de las migas de Windows).
    private func showSubfolderMenu(_ url: URL?) {
        let menu = NSMenu()
        let hidden = Prefs.showHidden
        if let url {
            let subs = FileOps.subfolders(url, showHidden: hidden).prefix(300)
            if subs.isEmpty { menu.addItem(NSMenuItem(title: "Sin subcarpetas", action: nil, keyEquivalent: "")) }
            for s in subs {
                menu.addItem(ClosureMenuItem(s.lastPathComponent, image: IconCache.icon(for: s)) { tab.navigate(to: s) })
            }
        } else {
            let vols = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
            for v in vols {
                let name = VolumeService.info(for: v)?.name ?? v.lastPathComponent
                menu.addItem(ClosureMenuItem(name, image: IconCache.icon(for: v)) { tab.navigate(to: v) })
            }
            menu.addItem(.separator())
            let home = FileManager.default.homeDirectoryForCurrentUser
            menu.addItem(ClosureMenuItem("Inicio", image: IconCache.icon(for: home)) { tab.navigate(to: home) })
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

struct CrumbStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CrumbBody(configuration: configuration)
    }

    struct CrumbBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 4).fill(
                    configuration.isPressed ? Color.primary.opacity(0.15) : (hovering ? Color.primary.opacity(0.07) : .clear)))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

// MARK: Búsqueda

struct SearchField: View {
    @Bindable var tab: BrowserTab
    let onInteract: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 11))
            TextField(L("Buscar en %@", tab.title), text: $tab.filterText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focused)
                .onSubmit { tab.runDeepSearch() }
                .onExitCommand { tab.filterText = ""; focused = false }
            if tab.isSearching {
                ProgressView().controlSize(.mini)
            } else if !tab.filterText.isEmpty {
                Button { tab.filterText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(focused ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: focused ? 2 : 1))
        .help(L("Filtra mientras escribís. ↩ busca también en subcarpetas con Spotlight."))
        .onChange(of: focused) { _, f in if f { onInteract() } }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { n in
            if (n.object as AnyObject?) === tab { focused = true }
        }
        .disabled(tab.location == nil)
    }
}
