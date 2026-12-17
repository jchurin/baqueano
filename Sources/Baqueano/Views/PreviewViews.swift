import SwiftUI
import AppKit
import QuickLookUI

/// Vista previa de Quick Look incrustada (PDF, imágenes, video, código, Office…).
struct QuickLookView: NSViewRepresentable {
    let url: URL?

    func makeNSView(context: Context) -> QLPreviewView {
        let v: QLPreviewView = QLPreviewView(frame: .zero, style: .normal)!
        v.autostarts = true
        v.shouldCloseWithWindow = false
        return v
    }

    func updateNSView(_ v: QLPreviewView, context: Context) {
        let current = (v.previewItem as? NSURL) as URL?
        if current != url {
            if let url { v.previewItem = url as NSURL } else { v.previewItem = nil }
        }
    }

    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) {
        v.close()
    }
}

/// Panel derecho: vista previa + detalles (el "Panel de detalles" de Windows con el Quick Look del Finder).
struct PreviewPane: View {
    let tab: BrowserTab

    var body: some View {
        let sel = tab.selectedItems
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if sel.count == 1, let item = sel.first {
                    if item.isFolderLike {
                        Image(nsImage: IconCache.icon(for: item.url))
                            .resizable().frame(width: 96, height: 96)
                            .frame(maxWidth: .infinity)
                    } else {
                        QuickLookView(url: item.url)
                            .frame(height: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    Text(item.name).font(.headline).textSelection(.enabled)
                    InfoGrid(item: item)
                } else if sel.count > 1 {
                    MultiSelectionSummary(items: sel)
                } else if let loc = tab.location, let folder = FileItem.make(loc) {
                    Image(nsImage: IconCache.icon(for: loc))
                        .resizable().frame(width: 72, height: 72)
                        .frame(maxWidth: .infinity)
                    Text(tab.title).font(.headline)
                    Text(L("%@ en esta carpeta", Fmt.items(tab.items.count))).foregroundStyle(.secondary)
                    InfoGrid(item: folder, knownSize: tab.items.allSatisfy { $0.size != nil } ? tab.items.compactMap(\.size).reduce(0, +) : nil, computeIfMissing: false)
                    Text(L("Seleccioná un archivo para verlo acá. Espacio abre la vista previa grande."))
                        .font(.caption).foregroundStyle(.tertiary)
                } else {
                    Text(L("Esta Mac")).font(.headline)
                    Text(L("Elegí un disco o una carpeta.")).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct InfoGrid: View {
    let item: FileItem
    /// Tamaño ya conocido (p. ej. la suma de lo que se lista); evita recorrer la carpeta otra vez.
    var knownSize: Int64? = nil
    /// Si es false no se recorre la carpeta para calcular su tamaño (la carpeta actual puede ser enorme).
    var computeIfMissing = true
    @State private var folderSize: Int64?
    @State private var childCount: Int?

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            row(L("Tipo"), item.kind)
            if item.isFolderLike {
                row(L("Tamaño"), (knownSize ?? folderSize ?? item.size).map { Fmt.size($0) } ?? (computeIfMissing || Prefs.calcFolderSizes ? L("Calculando…") : "—"))
                if let childCount { row(L("Contiene"), Fmt.items(childCount)) }
            } else {
                row(L("Tamaño"), Fmt.size(item.size))
            }
            row(L("Modificado"), Fmt.date(item.modified))
            row(L("Creado"), Fmt.date(item.created))
            if !item.tags.isEmpty { row(L("Etiquetas"), item.tags.joined(separator: ", ")) }
            GridRow {
                Text(L("Ruta")).foregroundStyle(.secondary)
                Text(item.url.path)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(4)
            }
        }
        .font(.system(size: 12))
        .task(id: item.url) {
            folderSize = nil
            childCount = nil
            guard item.isFolderLike else { return }
            let url = item.url
            childCount = await Task.detached { (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.filter { !$0.hasPrefix(".") }.count }.value
            // Si la lista ya está calculando el tamaño de esta carpeta, no se hace dos veces.
            if computeIfMissing, item.size == nil, !Prefs.calcFolderSizes, FileOps.isLocalVolume(url) {
                let token = CancelToken()
                folderSize = await withTaskCancellationHandler {
                    await Task.detached(priority: .utility) { FolderSizeService.shared.compute(url, cancel: token) }.value
                } onCancel: {
                    token.cancel()
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}

struct MultiSelectionSummary: View {
    let items: [FileItem]
    var body: some View {
        let files = items.filter { !$0.isFolderLike }
        let folders = items.count - files.count
        let total = items.compactMap(\.size).reduce(0, +)
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                ForEach(Array(items.prefix(3).enumerated()), id: \.offset) { i, item in
                    Image(nsImage: IconCache.icon(for: item.url))
                        .resizable().frame(width: 72, height: 72)
                        .offset(x: CGFloat(i * 14 - 14), y: CGFloat(i * -6))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 90)
            Text(L("%d elementos seleccionados", items.count)).font(.headline)
            if folders > 0 { Text(folders == 1 ? L("1 carpeta") : L("%d carpetas", folders)).foregroundStyle(.secondary) }
            if !files.isEmpty { Text(files.count == 1 ? L("1 archivo") : L("%d archivos", files.count)).foregroundStyle(.secondary) }
            if total > 0 { Text(L("Tamaño total: %@", Fmt.size(total))).foregroundStyle(.secondary) }
        }
    }
}

/// Quick Look grande con Espacio (lo mejor del Finder). ← → recorre la selección.
struct QuickLookSheet: View {
    let item: QuickLookItem
    let model: WindowModel
    @State private var index = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if item.urls.count > 1 {
                    Button { index = (index - 1 + item.urls.count) % item.urls.count } label: { Image(systemName: "chevron.left") }
                        .keyboardShortcut(.leftArrow, modifiers: [])
                    Button { index = (index + 1) % item.urls.count } label: { Image(systemName: "chevron.right") }
                        .keyboardShortcut(.rightArrow, modifiers: [])
                    Text(L("%d de %d", index + 1, item.urls.count)).foregroundStyle(.secondary)
                }
                Text(item.urls[index].lastPathComponent).font(.headline).lineLimit(1)
                Spacer()
                Button(L("Abrir")) {
                    NSWorkspace.shared.open(item.urls[index])
                    model.quickLook = nil
                }
                Button(L("Cerrar")) { model.quickLook = nil }
                    .keyboardShortcut(.cancelAction)
                Button("") { model.quickLook = nil }
                    .keyboardShortcut(.space, modifiers: [])
                    .frame(width: 0, height: 0)
                    .opacity(0)
            }
            .padding(10)
            Divider()
            QuickLookView(url: item.urls[index])
        }
        .frame(minWidth: 720, idealWidth: 900, minHeight: 520, idealHeight: 680)
        .onAppear { index = item.index }
    }
}
