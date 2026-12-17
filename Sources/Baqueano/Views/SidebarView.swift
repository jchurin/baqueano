import SwiftUI
import AppKit

/// Panel de navegación: Acceso rápido (anclable), discos con barra de uso, y el
/// árbol de carpetas desplegable de Windows (lo que más extrañan quienes vienen de PC).
struct SidebarView: View {
    let model: WindowModel
    @State private var volumes: [VolumeInfo] = []

    var body: some View {
        let tab = model.active
        List {
            Section(L("Acceso rápido")) {
                ForEach(PinStore.shared.pins, id: \.self) { url in
                    SidebarRow(title: url.lastPathComponent,
                               icon: Image(nsImage: IconCache.icon(for: url)),
                               selected: tab.location?.path == url.path) {
                        tab.navigate(to: url)
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard let item = FileItem.make(url) else { return false }
                        tab.handleDrop(urls, onto: item)
                        return true
                    }
                    .contextMenu {
                        Button(L("Abrir en pestaña nueva")) { model.newTab(at: url) }
                        Button(L("Quitar de Acceso rápido")) { PinStore.shared.unpin(url) }
                    }
                }
                .onMove { PinStore.shared.move(from: $0, to: $1) }
            }

            Section(L("Esta Mac")) {
                SidebarRow(title: L("Esta Mac"), icon: Image(systemName: "desktopcomputer"), selected: tab.location == nil) {
                    tab.navigate(to: nil)
                }
                ForEach(volumes) { v in
                    VStack(alignment: .leading, spacing: 3) {
                        SidebarRow(title: v.name, icon: Image(systemName: v.symbol),
                                   selected: tab.location?.path == v.url.path) {
                            tab.navigate(to: v.url)
                        }
                        if v.total > 0 {
                            CapacityBar(fraction: v.fractionUsed).frame(height: 3).padding(.leading, 26)
                        }
                    }
                    .contextMenu {
                        Button(L("Abrir en pestaña nueva")) { model.newTab(at: v.url) }
                        if v.isEjectable || v.isRemovable || !v.isLocal {
                            Button(L("Expulsar")) { VolumeService.eject(v.url) }
                        }
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard let item = FileItem.make(v.url) else { return false }
                        tab.handleDrop(urls, onto: item)
                        return true
                    }
                }
            }

            Section(L("Carpetas")) {
                TreeNode(url: FileManager.default.homeDirectoryForCurrentUser, model: model, depth: 0)
                TreeNode(url: URL(fileURLWithPath: "/"), model: model, depth: 0)
            }
        }
        .listStyle(.sidebar)
        .task { volumes = await VolumeService.list() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            Task { volumes = await VolumeService.list() }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            Task {
                volumes = await VolumeService.list()
                // Si una pestaña estaba en el disco expulsado, vuelve a "Esta Mac".
                for t in model.allTabs where t.location.map({ !FileManager.default.fileExists(atPath: $0.path) }) == true {
                    t.navigate(to: nil)
                }
            }
        }
    }
}

struct SidebarRow: View {
    let title: String
    let icon: Image
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon.resizable().aspectRatio(contentMode: .fit).frame(width: 16, height: 16)
                    .foregroundStyle(Color.accentColor)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.accentColor.opacity(0.2) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct CapacityBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(fraction > 0.9 ? Color.red : Color.accentColor)
                    .frame(width: max(2, geo.size.width * fraction))
            }
        }
    }
}

/// Nodo del árbol: carga sus subcarpetas recién al desplegarse (rápido aunque haya miles).
struct TreeNode: View {
    let url: URL
    let model: WindowModel
    let depth: Int
    @State private var expanded = false
    @State private var children: [URL]?

    var body: some View {
        let tab = model.active
        DisclosureGroup(isExpanded: $expanded) {
            if let children {
                ForEach(children, id: \.self) { child in
                    TreeNode(url: child, model: model, depth: depth + 1)
                }
            } else {
                ProgressView().controlSize(.mini)
            }
        } label: {
            SidebarRow(title: url.path == "/" ? (VolumeService.info(for: url)?.name ?? L("Disco")) : url.lastPathComponent,
                       icon: Image(nsImage: IconCache.icon(for: url)),
                       selected: tab.location?.path == url.path) {
                tab.navigate(to: url)
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let item = FileItem.make(url) else { return false }
                tab.handleDrop(urls, onto: item)
                return true
            }
            .contextMenu {
                Button(L("Abrir en pestaña nueva")) { model.newTab(at: url) }
                if !PinStore.shared.isPinned(url) {
                    Button(L("Anclar a Acceso rápido")) { PinStore.shared.pin(url) }
                }
            }
        }
        .onChange(of: expanded) { _, isOpen in
            if isOpen { loadChildren() }
        }
    }

    private func loadChildren() {
        let u = url
        let hidden = Prefs.showHidden
        Task {
            children = await Task.detached(priority: .userInitiated) { FileOps.subfolders(u, showHidden: hidden) }.value
        }
    }
}

// MARK: Esta Mac

/// Vista "Esta Mac" (el "Este equipo" de Windows): carpetas personales y discos con su espacio.
struct ThisMacView: View {
    let tab: BrowserTab
    @State private var volumes: [VolumeInfo] = []

    private var folders: [URL] {
        let fm = FileManager.default
        let dirs: [FileManager.SearchPathDirectory] = [.desktopDirectory, .documentDirectory, .downloadsDirectory, .picturesDirectory, .musicDirectory, .moviesDirectory]
        return [fm.homeDirectoryForCurrentUser] + dirs.compactMap { fm.urls(for: $0, in: .userDomainMask).first } + [URL(fileURLWithPath: "/Applications")]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(L("Carpetas")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10)], spacing: 10) {
                    ForEach(folders, id: \.self) { url in
                        Button { tab.navigate(to: url) } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: IconCache.icon(for: url)).resizable().frame(width: 36, height: 36)
                                Text(url.lastPathComponent).lineLimit(1)
                                Spacer()
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(L("Dispositivos y unidades")).font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 10)], spacing: 10) {
                    ForEach(volumes) { v in
                        Button { tab.navigate(to: v.url) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: v.symbol).font(.system(size: 30)).foregroundStyle(Color.accentColor).frame(width: 40)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(v.name).font(.system(size: 13, weight: .medium))
                                    CapacityBar(fraction: v.fractionUsed).frame(height: 7)
                                    Text(L("%@ disponibles de %@", Fmt.size(v.available), Fmt.size(v.total)))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                if v.isEjectable || v.isRemovable {
                                    Button { VolumeService.eject(v.url) } label: { Image(systemName: "eject.fill") }
                                        .buttonStyle(.borderless)
                                        .help(L("Expulsar"))
                                }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { volumes = await VolumeService.list() }
    }
}
