import Foundation

/// Preferencias globales (las mismas claves usa la ventana de Ajustes con @AppStorage).
enum Prefs {
    static let showHiddenKey = "showHidden"
    static let showExtensionsKey = "showExtensions"
    static let foldersFirstKey = "foldersFirst"
    static let calcFolderSizesKey = "calcFolderSizes"
    static let confirmTrashKey = "confirmTrash"
    static let startLocationKey = "startLocation"
    static let showPreviewKey = "showPreview"
    static let defaultViewKey = "defaultView"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            showHiddenKey: false,
            showExtensionsKey: true,
            foldersFirstKey: true,
            calcFolderSizesKey: true,
            confirmTrashKey: false,
            startLocationKey: "home",
            showPreviewKey: true,
            defaultViewKey: ViewMode.details.rawValue,
        ])
    }

    private static var d: UserDefaults { UserDefaults.standard }

    static var showHidden: Bool {
        get { d.bool(forKey: showHiddenKey) }
        set { d.set(newValue, forKey: showHiddenKey) }
    }
    static var showExtensions: Bool {
        get { d.bool(forKey: showExtensionsKey) }
        set { d.set(newValue, forKey: showExtensionsKey) }
    }
    static var foldersFirst: Bool { d.bool(forKey: foldersFirstKey) }
    static var calcFolderSizes: Bool { d.bool(forKey: calcFolderSizesKey) }
    static var confirmTrash: Bool { d.bool(forKey: confirmTrashKey) }
    static var showPreview: Bool { d.bool(forKey: showPreviewKey) }
    static var defaultView: ViewMode { ViewMode(rawValue: d.string(forKey: defaultViewKey) ?? "") ?? .details }

    /// Carpeta con la que abre cada ventana o pestaña nueva. nil = "Esta Mac".
    static var startLocation: URL? {
        let fm = FileManager.default
        switch d.string(forKey: startLocationKey) ?? "home" {
        case "thisMac": return nil
        case "desktop": return fm.urls(for: .desktopDirectory, in: .userDomainMask).first
        case "documents": return fm.urls(for: .documentDirectory, in: .userDomainMask).first
        case "downloads": return fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
        default: return fm.homeDirectoryForCurrentUser
        }
    }
}

enum Fmt {
    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        f.locale = AppLanguage.current.locale
        return f
    }()

    static func date(_ d: Date?) -> String {
        guard let d else { return "—" }
        return dateFormatter.string(from: d)
    }

    static func size(_ bytes: Int64?) -> String {
        guard let bytes, bytes >= 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func items(_ n: Int) -> String {
        n == 1 ? L("1 elemento") : L("%d elementos", n)
    }
}

extension Notification.Name {
    static let focusAddressBar = Notification.Name("baqueano.focusAddressBar")
    static let focusSearch = Notification.Name("baqueano.focusSearch")
}
