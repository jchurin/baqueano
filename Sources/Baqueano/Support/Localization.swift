import Foundation

/// Idioma de la interfaz. Se elige al instalar (Instalar Baqueano.command) o en Ajustes.
/// El texto base está en español; `english` tiene la traducción de cada frase.
enum AppLanguage: String, CaseIterable, Identifiable {
    case es, en
    var id: String { rawValue }
    var nativeName: String { self == .es ? "Español" : "English" }

    static let key = "language"

    static var current: AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: key), let l = AppLanguage(rawValue: raw) { return l }
        // Sin elección previa: el idioma del sistema, si es inglés; si no, español.
        let sys = Locale.preferredLanguages.first ?? "es"
        return sys.hasPrefix("en") ? .en : .es
    }

    /// Guarda la elección; AppleLanguages hace que los menús del sistema (Salir, Ventana…) usen el mismo idioma.
    static func apply(_ raw: String) {
        UserDefaults.standard.set(raw, forKey: key)
        UserDefaults.standard.set([raw], forKey: "AppleLanguages")
    }

    /// Para fechas: el idioma elegido con la región del sistema.
    var locale: Locale {
        let region = Locale.current.region?.identifier ?? (self == .es ? "AR" : "US")
        return Locale(identifier: "\(rawValue)_\(region)")
    }
}

/// Traduce una frase de la interfaz. Las que llevan datos usan %@ (texto) o %d (número):
/// `L("Ya existe “%@”", nombre)`.
func L(_ es: String) -> String {
    guard AppLanguage.current == .en else { return es }
    return english[es] ?? es
}

func L(_ es: String, _ args: CVarArg...) -> String {
    String(format: L(es), arguments: args)
}

/// Español → inglés.
let english: [String: String] = [
    // Ventana, pestañas, barra de comandos
    "Nueva pestaña": "New tab",
    "Nueva pestaña (⌘T)": "New tab (⌘T)",
    "Cerrar pestaña": "Close tab",
    "Cerrar pestaña (⌘W)": "Close tab (⌘W)",
    "Nuevo": "New",
    "Carpeta": "Folder",
    "Documento de texto": "Text document",
    "Cortar": "Cut",
    "Copiar": "Copy",
    "Pegar": "Paste",
    "Renombrar": "Rename",
    "Papelera": "Trash",
    "Ordenar": "Sort",
    "Vista": "View",
    "Archivos ocultos (⇧⌘.)": "Hidden files (⇧⌘.)",
    "Panel doble": "Dual pane",
    "Vista previa (⇧⌘P)": "Preview (⇧⌘P)",
    "Vista previa (se oculta en panel doble)": "Preview (hidden in dual pane)",
    "Deshacer": "Undo",
    "Rehacer": "Redo",
    "Deshacer mover": "Undo move",
    "Deshacer copiar": "Undo copy",
    "Deshacer mover a la papelera": "Undo move to Trash",
    "Deshacer cambio de nombre": "Undo rename",
    "Deshacer nueva carpeta": "Undo new folder",
    "Deshacer nuevo documento": "Undo new document",
    "Deshacer comprimir": "Undo compress",

    // Barra de estado
    "Esta Mac": "This Mac",
    "1 elemento": "1 item",
    "%d elementos": "%d items",
    "1 seleccionado": "1 selected",
    "%d seleccionados": "%d selected",
    "Resultados de búsqueda": "Search results",
    "%@ libres": "%@ free",
    "Moviendo %@": "Moving %@",
    "Copiando %@": "Copying %@",
    "Comprimiendo…": "Compressing…",

    // Navegación y dirección
    "Atrás (⌘[ o ⌥←)": "Back (⌘[ or ⌥←)",
    "Adelante (⌘] o ⌥→)": "Forward (⌘] or ⌥→)",
    "Carpeta superior (⌘↑)": "Enclosing folder (⌘↑)",
    "Actualizar (⌘R o F5)": "Refresh (⌘R or F5)",
    "Escribí o pegá una ruta": "Type or paste a path",
    "Clic en el espacio libre para escribir una ruta (⌘L)": "Click the empty space to type a path (⌘L)",
    "Sin subcarpetas": "No subfolders",
    "Inicio": "Home",
    "Disco": "Disk",
    "Buscar en %@": "Search %@",
    "Filtra mientras escribís. ↩ busca también en subcarpetas con Spotlight.": "Filters as you type. ↩ also searches subfolders with Spotlight.",
    "No se puede abrir esta carpeta": "This folder can't be opened",
    "Volver": "Go back",
    "Abrir Ajustes de privacidad": "Open Privacy settings",
    "No hay permiso para ver “%@”. Si es una carpeta protegida, habilitá Baqueano en Ajustes del Sistema → Privacidad y seguridad → Acceso total al disco.":
        "You don't have permission to view “%@”. If it's a protected folder, enable Baqueano in System Settings → Privacy & Security → Full Disk Access.",

    // Vistas
    "Nombre": "Name",
    "Fecha de modificación": "Date modified",
    "Fecha de creación": "Date created",
    "Tipo": "Kind",
    "Tamaño": "Size",
    "Creación": "Created",
    "Detalles": "Details",
    "Íconos": "Icons",
    "Columnas": "Columns",
    "Buscando…": "Searching…",
    "Nada coincide con “%@”.": "Nothing matches “%@”.",
    "Pulsá ↩ para buscar también en las subcarpetas.": "Press ↩ to also search subfolders.",
    "Esta carpeta está vacía.": "This folder is empty.",
    "Documento": "Document",
    "Archivo %@": "%@ file",
    "%@ · %@": "%@ · %@",
    "Modificado %@": "Modified %@",

    // Vista previa
    "%@ en esta carpeta": "%@ in this folder",
    "Seleccioná un archivo para verlo acá. Espacio abre la vista previa grande.": "Select a file to preview it here. Space opens the large preview.",
    "Elegí un disco o una carpeta.": "Pick a disk or a folder.",
    "Calculando…": "Calculating…",
    "Contiene": "Contains",
    "Modificado": "Modified",
    "Creado": "Created",
    "Etiquetas": "Tags",
    "Ruta": "Path",
    "%d elementos seleccionados": "%d items selected",
    "1 carpeta": "1 folder",
    "%d carpetas": "%d folders",
    "1 archivo": "1 file",
    "%d archivos": "%d files",
    "Tamaño total: %@": "Total size: %@",
    "%d de %d": "%d of %d",
    "Abrir": "Open",
    "Cerrar": "Close",

    // Barra lateral y Esta Mac
    "Acceso rápido": "Quick access",
    "Carpetas": "Folders",
    "Abrir en pestaña nueva": "Open in new tab",
    "Quitar de Acceso rápido": "Remove from Quick access",
    "Anclar a Acceso rápido": "Pin to Quick access",
    "Expulsar": "Eject",
    "Dispositivos y unidades": "Devices and drives",
    "%@ disponibles de %@": "%@ available of %@",
    "No se pudo expulsar “%@”": "Couldn't eject “%@”",
    "Cerrá los archivos que estén abiertos en ese disco y probá de nuevo.": "Close any files open on that disk and try again.",

    // Menú contextual
    "Nueva carpeta": "New folder",
    "Nuevo documento de texto": "New text document",
    "Ordenar por": "Sort by",
    "Ver": "View",
    "Actualizar": "Refresh",
    "Abrir en Terminal": "Open in Terminal",
    "Mostrar en el Finder": "Show in Finder",
    "Copiar ruta": "Copy path",
    "Abrir con": "Open with",
    "Otra…": "Other…",
    "Abrir en el otro panel": "Open in the other pane",
    "Vista rápida": "Quick Look",
    "Pegar dentro": "Paste inside",
    "Duplicar": "Duplicate",
    "Copiar al otro panel": "Copy to the other pane",
    "Mover al otro panel": "Move to the other pane",
    "Comprimir": "Compress",
    "Mover a la papelera": "Move to Trash",
    "Eliminar definitivamente…": "Delete permanently…",

    // Menús de la app
    "Abrir con…": "Open with…",
    "Seleccionar todo": "Select all",
    "Buscar": "Find",
    "Mostrar u ocultar archivos ocultos": "Show or hide hidden files",
    "Mostrar u ocultar extensiones": "Show or hide extensions",
    "Panel de vista previa": "Preview pane",
    "Ir": "Go",
    "Atrás": "Back",
    "Adelante": "Forward",
    "Carpeta superior": "Enclosing folder",
    "Ir a la ruta…": "Go to path…",
    "Ir a la carpeta…": "Go to folder…",
    "Escritorio": "Desktop",
    "Descargas": "Downloads",
    "Aplicaciones": "Applications",
    "Pestaña siguiente": "Next tab",
    "Pestaña anterior": "Previous tab",

    // Ajustes
    "Idioma": "Language",
    "Se aplica al volver a abrir Baqueano.": "Takes effect when Baqueano is reopened.",
    "Reabrir ahora": "Reopen now",
    "Ventanas nuevas": "New windows",
    "Abrir en": "Open in",
    "Documentos": "Documents",
    "Mostrar": "Show",
    "Archivos y carpetas ocultos (⇧⌘.)": "Hidden files and folders (⇧⌘.)",
    "Extensiones de archivo": "File extensions",
    "Carpetas antes que archivos": "Folders before files",
    "Calcular el tamaño de las carpetas (solo discos locales)": "Calculate folder sizes (local disks only)",
    "Pedir confirmación antes de mover a la papelera": "Ask before moving to Trash",
    "Todo lo que va a la papelera se puede recuperar con ⌘Z.": "Anything moved to the Trash can be restored with ⌘Z.",

    // Operaciones y diálogos
    "No se puede mover “%@” dentro de sí misma.": "Can't move “%@” into itself.",
    "No se puede copiar “%@” dentro de sí misma.": "Can't copy “%@” into itself.",
    "¿Mover “%@” a la papelera?": "Move “%@” to the Trash?",
    "¿Mover %d elementos a la papelera?": "Move %d items to the Trash?",
    "Cancelar": "Cancel",
    "¿Eliminar “%@” definitivamente?": "Delete “%@” permanently?",
    "¿Eliminar %d elementos definitivamente?": "Delete %d items permanently?",
    "No pasa por la papelera y no se puede deshacer.": "It skips the Trash and can't be undone.",
    "Eliminar": "Delete",
    "El nombre no puede contener “/” ni “:”.": "The name can't contain “/” or “:”.",
    "¿Quitar la extensión “.%@”?": "Remove the “.%@” extension?",
    "¿Cambiar la extensión de “.%@” a “.%@”?": "Change the extension from “.%@” to “.%@”?",
    "Si cambiás la extensión, el archivo puede abrirse con otra app o dejar de abrirse.": "If you change the extension, the file may open in a different app or stop opening.",
    "Quitarla": "Remove it",
    "Usar .%@": "Use .%@",
    "Conservar .%@": "Keep .%@",
    "Ya existe un elemento llamado “%@” en esta carpeta.": "An item named “%@” already exists in this folder.",
    "No se pudo renombrar: %@": "Couldn't rename: %@",
    "No se pudo crear la carpeta: %@": "Couldn't create the folder: %@",
    "No se pudo crear el documento.": "Couldn't create the document.",
    "No se pudo comprimir: %@": "Couldn't compress: %@",
    "Ya existe “%@” en el destino": "“%@” already exists at the destination",
    "Combinar: se agregan los archivos a la carpeta existente; si alguno se repite se guarda con otro nombre, así no se pierde nada.\nReemplazar: la carpeta vieja va a la papelera.":
        "Merge: the files are added to the existing folder; any duplicate is saved under another name, so nothing is lost.\nReplace: the old folder goes to the Trash.",
    "Origen: %@\nDestino: %@\n\nSi reemplazás, el archivo viejo va a la papelera.": "Source: %@\nDestination: %@\n\nIf you replace it, the old file goes to the Trash.",
    "Combinar": "Merge",
    "Reemplazar": "Replace",
    "Conservar ambos": "Keep both",
    "Omitir": "Skip",
    "Hacer lo mismo con los siguientes conflictos": "Do the same for the remaining conflicts",
    "%@ — modificado %@": "%@ — modified %@",
    "Hubo un problema": "There was a problem",
    "Hubo %d problemas": "There were %d problems",
    // Nombres de archivos nuevos
    "Nuevo documento.txt": "New document.txt",
    " copia": " copy",
    " copia %d": " copy %d",
    "Archivo.zip": "Archive.zip",
]
