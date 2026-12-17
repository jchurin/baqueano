import SwiftUI
import AppKit

// MARK: Detalles (tabla con encabezados ordenables, carpetas primero y tamaño de carpetas)

struct DetailsView: View {
    @Bindable var tab: BrowserTab
    let model: WindowModel

    var body: some View {
        Table(of: FileItem.self, selection: $tab.selection, sortOrder: $tab.sortOrder) {
            TableColumn(L("Nombre"), value: \FileItem.name, comparator: String.StandardComparator.localizedStandard) { item in
                NameCell(item: item, tab: tab, iconSize: 16, showPath: tab.isSearchActive)
            }
            .width(min: 180, ideal: 340)
            TableColumn(L("Fecha de modificación"), value: \FileItem.sortModified) { item in
                Text(Fmt.date(item.modified)).foregroundStyle(.secondary)
            }
            .width(min: 110, ideal: 150)
            TableColumn(L("Tipo"), value: \FileItem.kind, comparator: String.StandardComparator.localizedStandard) { item in
                Text(item.kind).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 130)
            TableColumn(L("Tamaño"), value: \FileItem.sortSize) { item in
                SizeText(item: item, calculating: item.isFolderLike && item.size == nil && Prefs.calcFolderSizes)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90)
            TableColumn(L("Creación"), value: \FileItem.sortCreated) { item in
                Text(Fmt.date(item.created)).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 130)
        } rows: {
            ForEach(tab.displayed) { item in
                TableRow(item)
                    .draggable(item.url)
                    .dropDestination(for: URL.self) { urls in
                        tab.handleDrop(urls, onto: item)
                    }
            }
        }
        .contextMenu(forSelectionType: URL.self) { sel in
            FileContextMenu(tab: tab, model: model, selection: sel)
        } primaryAction: { sel in
            tab.open(sel)
        }
        .dropDestination(for: URL.self) { urls, _ in
            tab.handleDrop(urls, onto: nil)
            return true
        }
        .overlay { EmptyFolderHint(tab: tab) }
    }
}

struct EmptyFolderHint: View {
    let tab: BrowserTab
    var body: some View {
        if tab.displayed.isEmpty && !tab.isLoading {
            VStack(spacing: 6) {
                if tab.isSearching {
                    ProgressView()
                    Text(L("Buscando…"))
                } else if !tab.filterText.isEmpty {
                    Image(systemName: "magnifyingglass").font(.largeTitle)
                    Text(L("Nada coincide con “%@”.", tab.filterText))
                    if !tab.isSearchActive { Text(L("Pulsá ↩ para buscar también en las subcarpetas.")).font(.caption) }
                } else {
                    Text(L("Esta carpeta está vacía."))
                }
            }
            .foregroundStyle(.secondary)
            .allowsHitTesting(false)
        }
    }
}

struct NameCell: View {
    let item: FileItem
    let tab: BrowserTab
    let iconSize: CGFloat
    var showPath = false

    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: IconCache.icon(for: item.url))
                .resizable()
                .interpolation(.high)
                .frame(width: iconSize, height: iconSize)
            if tab.renaming == item.url {
                RenameField(item: item, tab: tab)
            } else {
                Text(tab.displayName(item)).lineLimit(1).truncationMode(.middle)
                if showPath {
                    Text(item.url.deletingLastPathComponent().path)
                        .font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                }
                if !item.tags.isEmpty { TagDots(tags: item.tags) }
            }
        }
        .opacity(FileClipboard.shared.isCutPending(item.url) || item.isHidden ? 0.5 : 1)
    }
}

struct SizeText: View {
    let item: FileItem
    let calculating: Bool
    var body: some View {
        if let s = item.size {
            Text(Fmt.size(s)).monospacedDigit().foregroundStyle(.secondary)
        } else if calculating {
            Text("…").foregroundStyle(.tertiary)
        } else {
            Text("—").foregroundStyle(.tertiary)
        }
    }
}

/// Etiquetas de color del Finder (lo bueno que Windows no tiene).
struct TagDots: View {
    let tags: [String]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(tags.prefix(4), id: \.self) { t in
                Circle().fill(TagDots.color(for: t)).frame(width: 7, height: 7).help(t)
            }
        }
    }

    static func color(for tag: String) -> Color {
        switch tag.lowercased() {
        case "rojo", "red": return .red
        case "naranja", "orange": return .orange
        case "amarillo", "yellow": return .yellow
        case "verde", "green": return .green
        case "azul", "blue": return .blue
        case "morado", "púrpura", "purpura", "purple", "violeta": return .purple
        case "gris", "gray", "grey": return .gray
        default: return .secondary
        }
    }
}

/// Renombrar en el lugar, con el nombre seleccionado SIN la extensión (como Windows).
struct RenameField: View {
    let item: FileItem
    let tab: BrowserTab
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var committed = false

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onAppear {
                text = item.name
                DispatchQueue.main.async {
                    focused = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { selectBaseName() }
                }
            }
            .onSubmit { commit() }
            .onExitCommand { committed = true; tab.renaming = nil }
            .onChange(of: focused) { _, f in if !f { commit() } }
    }

    private func commit() {
        guard !committed else { return }
        committed = true
        tab.commitRename(item, to: text)
    }

    private func selectBaseName() {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
        let ns = item.name as NSString
        let base = item.isDirectory ? item.name : ns.deletingPathExtension
        editor.setSelectedRange(NSRange(location: 0, length: (base as NSString).length))
    }
}

// MARK: Íconos (miniaturas reales con Quick Look)

struct IconsView: View {
    @Bindable var tab: BrowserTab
    let model: WindowModel
    private let cell: CGFloat = 108

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: cell, maximum: cell), spacing: 10)], spacing: 12) {
                    ForEach(tab.displayed) { item in
                        IconCell(item: item, tab: tab, selected: tab.selection.contains(item.url))
                            .onTapGesture(count: 2) { tab.open([item.url]) }
                            .simultaneousGesture(TapGesture().onEnded { tab.click(item.url) })
                            .contextMenu {
                                FileContextMenu(tab: tab, model: model,
                                                selection: tab.selection.contains(item.url) ? tab.selection : [item.url])
                            }
                            .draggable(item.url)
                            .dropDestination(for: URL.self) { urls, _ in
                                tab.handleDrop(urls, onto: item)
                                return true
                            }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { tab.selection = [] }
                        .contextMenu { FileContextMenu(tab: tab, model: model, selection: []) }
                }
            }
            .onAppear { tab.gridColumns = columns(for: geo.size.width) }
            .onChange(of: geo.size.width) { _, w in tab.gridColumns = columns(for: w) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            tab.handleDrop(urls, onto: nil)
            return true
        }
        .overlay { EmptyFolderHint(tab: tab) }
    }

    private func columns(for width: CGFloat) -> Int {
        max(1, Int((width - 28 + 10) / (cell + 10)))
    }
}

struct IconCell: View {
    let item: FileItem
    let tab: BrowserTab
    let selected: Bool

    var body: some View {
        VStack(spacing: 4) {
            ThumbnailView(url: item.url, size: 64, isFolder: item.isDirectory)
            if tab.renaming == item.url {
                RenameField(item: item, tab: tab)
            } else {
                Text(tab.displayName(item))
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(selected ? Color.accentColor : .clear))
                    .foregroundStyle(selected ? Color.white : Color.primary)
            }
        }
        .frame(width: 104, height: 104, alignment: .top)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.18) : .clear))
        .contentShape(Rectangle())
        .opacity(FileClipboard.shared.isCutPending(item.url) || item.isHidden ? 0.5 : 1)
    }
}

struct ThumbnailView: View {
    let url: URL
    let size: CGFloat
    let isFolder: Bool
    @State private var image: NSImage?

    var body: some View {
        Image(nsImage: image ?? IconCache.icon(for: url))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .shadow(color: image == nil ? .clear : .black.opacity(0.2), radius: 1, y: 1)
            .task(id: url) {
                image = nil
                if !isFolder { image = await Thumbnailer.thumbnail(for: url, size: size) }
            }
    }
}

// MARK: Columnas (la vista estrella del Finder)

struct ColumnsView: View {
    @Bindable var tab: BrowserTab
    let model: WindowModel

    private var chain: [URL] {
        guard let loc = tab.location else { return [] }
        var urls: [URL] = []
        var u = loc
        while true {
            urls.insert(u, at: 0)
            if u.path == "/" { break }
            u = u.deletingLastPathComponent()
        }
        return Array(urls.suffix(6))
    }

    var body: some View {
        let chain = self.chain
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(chain.enumerated()), id: \.element) { idx, dir in
                        let isLast = idx == chain.count - 1
                        Group {
                            if isLast {
                                CurrentColumn(tab: tab, model: model)
                            } else {
                                AncestorColumn(dir: dir, highlighted: chain[idx + 1], tab: tab)
                            }
                        }
                        .frame(width: 240)
                        .id(dir)
                        Divider()
                    }
                    if tab.selection.count == 1, let item = tab.selectedItems.first, !item.isFolderLike {
                        ColumnPreview(item: item)
                            .frame(width: 300)
                            .id("preview")
                    }
                }
            }
            .onAppear { scrollToEnd(proxy) }
            .onChange(of: tab.location) { _, _ in scrollToEnd(proxy) }
            .onChange(of: tab.selection) { _, _ in scrollToEnd(proxy) }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.15)) {
                if tab.selection.count == 1, tab.selectedItems.first.map({ !$0.isFolderLike }) == true {
                    proxy.scrollTo("preview", anchor: .trailing)
                } else if let last = chain.last {
                    proxy.scrollTo(last, anchor: .trailing)
                }
            }
        }
    }
}

struct ColumnRow: View {
    let item: FileItem
    let tab: BrowserTab
    let highlighted: Bool
    let dimmed: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: IconCache.icon(for: item.url))
                .resizable().frame(width: 16, height: 16)
            if tab.renaming == item.url {
                RenameField(item: item, tab: tab)
            } else {
                Text(tab.displayName(item)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(highlighted && !dimmed ? Color.white : Color.primary)
            }
            Spacer(minLength: 4)
            if item.isFolderLike {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(highlighted && !dimmed ? Color.white : Color.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 4).fill(
            highlighted ? (dimmed ? Color.primary.opacity(0.12) : Color.accentColor) : .clear))
        .contentShape(Rectangle())
        .opacity(FileClipboard.shared.isCutPending(item.url) || item.isHidden ? 0.5 : 1)
    }
}

/// Columna de la carpeta actual: un clic en una carpeta entra, un clic en un archivo lo selecciona.
struct CurrentColumn: View {
    let tab: BrowserTab
    let model: WindowModel

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                ForEach(tab.displayed) { item in
                    ColumnRow(item: item, tab: tab, highlighted: tab.selection.contains(item.url), dimmed: false)
                        .onTapGesture(count: 2) { tab.open([item.url]) }
                        .simultaneousGesture(TapGesture().onEnded {
                            if item.isFolderLike && NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty {
                                tab.navigate(to: item.url)
                            } else {
                                tab.click(item.url)
                            }
                        })
                        .contextMenu {
                            FileContextMenu(tab: tab, model: model,
                                            selection: tab.selection.contains(item.url) ? tab.selection : [item.url])
                        }
                        .draggable(item.url)
                        .dropDestination(for: URL.self) { urls, _ in
                            tab.handleDrop(urls, onto: item)
                            return true
                        }
                }
            }
            .padding(4)
        }
        .background {
            Color.clear.contentShape(Rectangle())
                .onTapGesture { tab.selection = [] }
                .contextMenu { FileContextMenu(tab: tab, model: model, selection: []) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            tab.handleDrop(urls, onto: nil)
            return true
        }
        .overlay { EmptyFolderHint(tab: tab) }
    }
}

/// Columnas anteriores: muestran el camino recorrido con la carpeta abierta resaltada.
struct AncestorColumn: View {
    let dir: URL
    let highlighted: URL
    let tab: BrowserTab
    @State private var items: [FileItem] = []

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(items) { item in
                        ColumnRow(item: item, tab: tab, highlighted: item.url.path == highlighted.path, dimmed: !tab.selection.isEmpty)
                            .id(item.url)
                            .onTapGesture {
                                if item.isFolderLike { tab.navigate(to: item.url) }
                                else { tab.navigate(to: dir, select: item.url) }
                            }
                            .dropDestination(for: URL.self) { urls, _ in
                                tab.handleDrop(urls, onto: item)
                                return true
                            }
                    }
                }
                .padding(4)
            }
            .task(id: dir) {
                let hidden = Prefs.showHidden
                let d = dir
                items = await Task.detached(priority: .userInitiated) { FileOps.listSorted(d, showHidden: hidden) }.value
                proxy.scrollTo(highlighted, anchor: .center)
            }
        }
    }
}

struct ColumnPreview: View {
    let item: FileItem
    var body: some View {
        VStack(spacing: 10) {
            QuickLookView(url: item.url)
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(item.name).font(.headline).multilineTextAlignment(.center).lineLimit(3)
            Text("\(item.kind) · \(Fmt.size(item.size))").font(.caption).foregroundStyle(.secondary)
            Text(L("Modificado %@", Fmt.date(item.modified))).font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
    }
}
