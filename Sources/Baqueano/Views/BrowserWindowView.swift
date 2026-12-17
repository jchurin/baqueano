import SwiftUI
import AppKit

struct BrowserWindowView: View {
    /// Se crea una sola vez, al aparecer la ventana: SwiftUI evalúa el valor inicial de un
    /// @State en cada redibujo, y cada WindowModel nuevo leería el disco.
    @State private var model: WindowModel?

    var body: some View {
        if let model {
            BrowserWindowContent(model: model)
        } else {
            Color.clear.onAppear { model = WindowModel() }
        }
    }
}

struct BrowserWindowContent: View {
    @Bindable var model: WindowModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 190, ideal: 240, max: 380)
        } detail: {
            VStack(spacing: 0) {
                TabStrip(model: model)
                Divider()
                CommandBar(model: model)
                Divider()
                HStack(spacing: 0) {
                    PaneView(tab: model.currentTab, model: model, isSecondary: false)
                        .id(model.currentTab.id)
                    if let sec = model.secondary {
                        Divider()
                        PaneView(tab: sec, model: model, isSecondary: true)
                            .id(sec.id)
                    }
                    // En panel doble la vista previa se aparta para que entren los dos paneles.
                    if model.showPreview && model.secondary == nil {
                        Divider()
                        PreviewPane(tab: model.active)
                            .frame(width: 290)
                    }
                }
                Divider()
                StatusBar(model: model)
            }
        }
        .navigationTitle(model.active.title)
        .background(WindowAccessor { window in WindowRegistry.shared.register(window, model) })
        .sheet(item: $model.quickLook) { item in
            QuickLookSheet(item: item, model: model)
        }
    }
}

/// Le avisa al registro cuál es la NSWindow de esta vista.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    final class Probe: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onWindow?(window) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let v = Probe()
        v.onWindow = onWindow
        return v
    }

    func updateNSView(_ nsView: Probe, context: Context) {
        nsView.onWindow = onWindow
        if let w = nsView.window { onWindow(w) }
    }
}

// MARK: Pestañas

struct TabStrip: View {
    let model: WindowModel

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(model.tabs) { tab in
                        TabChip(tab: tab,
                                selected: tab.id == model.selectedTabID && !model.secondaryActive,
                                canClose: model.tabs.count > 1,
                                onSelect: { model.selectedTabID = tab.id; model.secondaryActive = false },
                                onClose: { model.closeTab(tab.id) })
                    }
                }
            }
            Button { model.newTab() } label: {
                Image(systemName: "plus").frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help(L("Nueva pestaña (⌘T)"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
    }
}

struct TabChip: View {
    let tab: BrowserTab
    let selected: Bool
    let canClose: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var hovering = false
    @State private var dropTarget = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: tab.location == nil ? "desktopcomputer" : "folder.fill")
                .foregroundStyle(tab.location == nil ? Color.secondary : Color.accentColor)
                .font(.system(size: 11))
            Text(tab.title).lineLimit(1).font(.system(size: 12))
            if canClose {
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.borderless)
                .opacity(hovering || selected ? 1 : 0)
                .help(L("Cerrar pestaña (⌘W)"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(minWidth: 90, maxWidth: 200, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color(nsColor: .controlBackgroundColor) : (hovering ? Color.primary.opacity(0.06) : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(dropTarget ? Color.accentColor : (selected ? Color.primary.opacity(0.12) : .clear), lineWidth: dropTarget ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(L("Cerrar pestaña"), action: onClose).disabled(!canClose)
        }
        .dropDestination(for: URL.self) { urls, _ in
            tab.handleDrop(urls, onto: nil)
            return true
        } isTargeted: { dropTarget = $0 }
    }
}
