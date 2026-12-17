import SwiftUI
import AppKit

/// Barra de comandos con texto visible (Windows 11), sin "Mostrar más opciones":
/// todo lo importante está a un clic.
struct CommandBar: View {
    let model: WindowModel
    @AppStorage(Prefs.showHiddenKey) private var showHidden = false

    var body: some View {
        // Con texto si entra; si la ventana es angosta (p. ej. panel doble), solo íconos.
        ViewThatFits(in: .horizontal) {
            bar(compact: false)
            bar(compact: true)
        }
    }

    @ViewBuilder private func bar(compact: Bool) -> some View {
        let tab = model.active
        let hasSel = !tab.targetURLs.isEmpty
        let inFolder = tab.location != nil
        HStack(spacing: 2) {
            Menu {
                Button { tab.newFolder() } label: { Label(L("Carpeta"), systemImage: "folder.badge.plus") }
                Button { tab.newTextFile() } label: { Label(L("Documento de texto"), systemImage: "doc.badge.plus") }
            } label: {
                Label(L("Nuevo"), systemImage: "plus.circle.fill")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(!inFolder)
            .padding(.trailing, 6)

            Divider().frame(height: 18)

            BarButton(L("Cortar"), "scissors", enabled: hasSel) { tab.cut() }
            BarButton(L("Copiar"), "doc.on.doc", enabled: hasSel) { tab.copy() }
            BarButton(L("Pegar"), "doc.on.clipboard", enabled: inFolder) { tab.paste() }
            BarButton(L("Renombrar"), "character.cursor.ibeam", enabled: tab.selection.count == 1) { tab.beginRename() }
            BarButton(L("Papelera"), "trash", enabled: hasSel) { tab.trashSelection() }

            Divider().frame(height: 18)

            Menu {
                ForEach(SortField.allCases) { f in
                    Button {
                        tab.setSort(f, ascending: tab.sortField == f ? !tab.sortAscending : true)
                    } label: {
                        if tab.sortField == f {
                            Label(f.title, systemImage: tab.sortAscending ? "chevron.up" : "chevron.down")
                        } else {
                            Text(f.title)
                        }
                    }
                }
            } label: {
                Label(L("Ordenar"), systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Picker(L("Vista"), selection: Binding(get: { tab.viewMode }, set: { tab.viewMode = $0 })) {
                ForEach(ViewMode.allCases) { m in
                    Image(systemName: m.symbol).help(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.leading, 6)

            Spacer(minLength: 8)
                .frame(minWidth: 8, idealWidth: 8)

            if OperationCenter.shared.canUndo {
                BarButton(OperationCenter.shared.undoTitle, "arrow.uturn.backward", enabled: true, iconOnly: true) {
                    OperationCenter.shared.undo()
                }
            }
            ToggleButton(L("Archivos ocultos (⇧⌘.)"), "eye", isOn: showHidden) {
                showHidden.toggle()
                WindowRegistry.shared.refreshAll()
            }
            ToggleButton(L("Panel doble"), "rectangle.split.2x1", isOn: model.secondary != nil) {
                model.toggleDualPane()
            }
            ToggleButton(model.secondary == nil ? L("Vista previa (⇧⌘P)") : L("Vista previa (se oculta en panel doble)"), "sidebar.right",
                         isOn: model.showPreview && model.secondary == nil) {
                model.showPreview.toggle()
            }
        }
        .labelStyle(CompactAwareLabelStyle(compact: compact))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}

struct CompactAwareLabelStyle: LabelStyle {
    let compact: Bool
    func makeBody(configuration: Configuration) -> some View {
        if compact {
            configuration.icon
        } else {
            HStack(spacing: 4) { configuration.icon; configuration.title }
        }
    }
}

struct BarButton: View {
    let title: String
    let symbol: String
    let enabled: Bool
    let iconOnly: Bool
    let action: () -> Void

    init(_ title: String, _ symbol: String, enabled: Bool, iconOnly: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.enabled = enabled
        self.iconOnly = iconOnly
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            if iconOnly {
                Image(systemName: symbol)
            } else {
                Label(title, systemImage: symbol)
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .disabled(!enabled)
        .help(title)
    }
}

struct ToggleButton: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    init(_ title: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                .frame(width: 24, height: 20)
                .background(RoundedRectangle(cornerRadius: 5).fill(isOn ? Color.accentColor.opacity(0.15) : .clear))
        }
        .buttonStyle(.borderless)
        .help(title)
    }
}

struct StatusBar: View {
    let model: WindowModel
    @State private var free: Int64?

    var body: some View {
        let tab = model.active
        let sel = tab.selectedItems
        HStack(spacing: 10) {
            if tab.location == nil {
                Text(L("Esta Mac"))
            } else {
                Text(Fmt.items(tab.displayed.count))
                if !sel.isEmpty {
                    Text("·")
                    let total = sel.compactMap(\.size).reduce(0, +)
                    Text((sel.count == 1 ? L("1 seleccionado") : L("%d seleccionados", sel.count)) + (total > 0 ? " (\(Fmt.size(total)))" : ""))
                }
                if tab.isSearchActive {
                    Text("·")
                    Text(L("Resultados de búsqueda")).foregroundStyle(Color.accentColor)
                }
            }
            Spacer()
            ForEach(OperationCenter.shared.jobs) { job in
                HStack(spacing: 6) {
                    Text(job.title)
                    ProgressView(value: job.fraction).frame(width: 120)
                }
            }
            if let free {
                Text("\(Fmt.size(free)) libres")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .task(id: tab.location) {
            guard let loc = tab.location else { free = nil; return }
            free = await Task.detached { VolumeService.freeSpace(containing: loc) }.value
        }
    }
}
