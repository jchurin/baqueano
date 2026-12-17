import SwiftUI

import AppKit

struct SettingsView: View {
    @AppStorage(AppLanguage.key) private var language = AppLanguage.current.rawValue
    @State private var languageChanged = false
    @AppStorage(Prefs.startLocationKey) private var startLocation = "home"
    @AppStorage(Prefs.defaultViewKey) private var defaultView = ViewMode.details.rawValue
    @AppStorage(Prefs.showHiddenKey) private var showHidden = false
    @AppStorage(Prefs.showExtensionsKey) private var showExtensions = true
    @AppStorage(Prefs.foldersFirstKey) private var foldersFirst = true
    @AppStorage(Prefs.calcFolderSizesKey) private var calcFolderSizes = true
    @AppStorage(Prefs.confirmTrashKey) private var confirmTrash = false

    var body: some View {
        Form {
            Section(L("Idioma")) {
                Picker(L("Idioma"), selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.nativeName).tag($0.rawValue) }
                }
                if languageChanged {
                    HStack {
                        Text(L("Se aplica al volver a abrir Baqueano.")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Reabrir ahora")) { relaunch() }
                    }
                }
            }
            Section(L("Ventanas nuevas")) {
                Picker(L("Abrir en"), selection: $startLocation) {
                    Text(L("Inicio")).tag("home")
                    Text(L("Esta Mac")).tag("thisMac")
                    Text(L("Escritorio")).tag("desktop")
                    Text(L("Documentos")).tag("documents")
                    Text(L("Descargas")).tag("downloads")
                }
                Picker(L("Vista"), selection: $defaultView) {
                    ForEach(ViewMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }
            Section(L("Mostrar")) {
                Toggle(L("Archivos y carpetas ocultos (⇧⌘.)"), isOn: $showHidden)
                Toggle(L("Extensiones de archivo"), isOn: $showExtensions)
                Toggle(L("Carpetas antes que archivos"), isOn: $foldersFirst)
                Toggle(L("Calcular el tamaño de las carpetas (solo discos locales)"), isOn: $calcFolderSizes)
            }
            Section(L("Papelera")) {
                Toggle(L("Pedir confirmación antes de mover a la papelera"), isOn: $confirmTrash)
                Text(L("Todo lo que va a la papelera se puede recuperar con ⌘Z."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: language) { _, l in
            AppLanguage.apply(l)
            languageChanged = true
        }
        .onChange(of: showHidden) { _, _ in WindowRegistry.shared.refreshAll() }
        .onChange(of: calcFolderSizes) { _, _ in WindowRegistry.shared.refreshAll() }
        .onChange(of: showExtensions) { _, _ in WindowRegistry.shared.redisplayAll() }
        .onChange(of: foldersFirst) { _, _ in WindowRegistry.shared.redisplayAll() }
    }
}

/// Abre una instancia nueva de la app y cierra esta (para aplicar el idioma).
func relaunch() {
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
