# Baqueano

![Baqueano en vista de columnas](docs/screenshot.png)

Un explorador de archivos nativo para macOS (Swift + SwiftUI) con la lógica del Explorador de Windows y lo mejor del Finder. *Baqueano*: el que conoce el terreno y te guía.

## Instalar

1. Hace falta Xcode o las Command Line Tools (`xcode-select --install`).
2. Doble clic en **`Instalar Baqueano.command`**: te pregunta el idioma (Español o English), compila, copia la app a `~/Applications` y la abre.
   - El idioma se puede cambiar después en Baqueano → Ajustes → Idioma (se aplica al reabrir; hay un botón "Reabrir ahora").
   - Para desarrollar: `./build.sh debug` o abrir `Package.swift` con Xcode.
3. **Certificado (una sola vez, recomendado):** en Acceso a Llaveros → Asistente para certificados → Crear un certificado, con nombre `Baqueano Dev`, tipo de identidad "Raíz autofirmada" y tipo "Firma de código". `build.sh` lo usa si existe; así macOS recuerda los permisos de privacidad entre compilaciones (con la firma "ad hoc" vuelve a preguntar cada vez).
4. Para ver carpetas protegidas (Biblioteca, otras cuentas), dale **Acceso total al disco** en Ajustes del Sistema → Privacidad y seguridad.

Requiere macOS 14 (Sonoma) o posterior.

## Qué toma de cada uno

### Críticas al Finder → cómo las resuelve Baqueano

| Queja | Solución |
|---|---|
| ↩ renombra en vez de abrir | ↩ abre, **F2** renombra (Windows). ⌘↓ y ⌘O siguen funcionando. |
| No hay Cortar (⌘X) | ⌘X real: lo cortado queda semitransparente hasta que pegás. |
| Pegar exige abrir la carpeta destino | Con una carpeta seleccionada, ⌘V pega adentro; también "Pegar dentro" en el menú. |
| Copiar una carpeta sobre otra la reemplaza entera | Diálogo con **Combinar**, Reemplazar (lo viejo va a la papelera), Conservar ambos u Omitir, y "hacer lo mismo con los siguientes". |
| No se ve la ruta ni se puede escribir/pegar | Barra de dirección con migas clicables (y menú de subcarpetas en cada ›) que se vuelve editable con un clic o ⌘L. Acepta `~/…`, rutas a archivos y `file://`. |
| Carpetas mezcladas con archivos | Carpetas primero (configurable). |
| No muestra el tamaño de las carpetas | Lo calcula en segundo plano, con caché y solo en discos locales. |
| Sin árbol de carpetas en la barra lateral | Árbol desplegable de Inicio y del disco, que carga al abrir cada nodo. |
| Discos escondidos; hay que ir a Ajustes para ver el espacio | "Esta Mac": discos con barra de uso, espacio libre y Expulsar; espacio libre en la barra de estado. |
| No se pueden anclar carpetas de red a la barra lateral (Tahoe) | "Acceso rápido" ancla cualquier carpeta, local o de red. |
| Faltan "Nuevo documento", "Copiar ruta", "Abrir en Terminal" | Están en la barra de comandos, el menú contextual y con atajos. |
| Ver archivos ocultos es un truco | Botón con el ícono del ojo y ⇧⌘. |

### Críticas al Explorador de Windows 11 → cómo las evita

| Queja | Solución |
|---|---|
| Lento, se cuelga con carpetas grandes, OneDrive o discos de red | Todo acceso al disco corre fuera del hilo de la interfaz; navegar cancela la carga anterior; no calcula tamaños en red. |
| "Mostrar más opciones" esconde la mitad del menú | Un solo menú contextual con todo. |
| Barra de comandos con íconos sin texto | Botones con ícono **y** texto. |
| Publicidad, Copilot y OneDrive metidos en el menú | Nada de eso. |
| No se refresca solo | Vigila la carpeta y se actualiza al cambiar (F5 / ⌘R igual). |

### Lo bueno del Finder que se conserva

- **Quick Look** con Espacio (← → recorre la selección) y panel de vista previa a la derecha (⇧⌘P).
- **Vista en columnas** (⌘3), además de Detalles (⌘1) e Íconos con miniaturas reales (⌘2).
- **Búsqueda con Spotlight**: la caja filtra mientras escribís; ↩ busca en todas las subcarpetas.
- **Etiquetas de color** visibles en la lista.
- Arrastrar y soltar con la lógica del Finder: en el mismo disco mueve, en otro copia (⌥ copia, ⌘ mueve).
- Interoperabilidad: copiar en Baqueano y pegar en el Finder (o al revés) funciona.

### Extras

- **Pestañas** (⌘T, ⌘W, ⌃Tab) y **panel doble** (⌘\\) con Tab para cambiar de panel y "Copiar/Mover al otro panel" (⌃⌘C / ⌃⌘X).
- **Deshacer** (⌘Z) para mover, copiar, renombrar, crear, comprimir y papelera.
- Renombrar en el lugar seleccionando el nombre **sin la extensión**, con aviso si cambiás la extensión.
- Comprimir en .zip, Duplicar (⌘D), Abrir con…, Mostrar en el Finder.

## Atajos

| Acción | Atajo |
|---|---|
| Abrir | ↩ · ⌘↓ · doble clic |
| Renombrar | F2 |
| Papelera | ⌫ · Supr · ⌘⌫ |
| Eliminar definitivamente | ⇧⌫ · ⌥⌘⌫ |
| Subir | ⌘↑ · ⌥↑ |
| Atrás / Adelante | ⌘[ ⌘] · ⌥← ⌥→ |
| Ir a una ruta | ⌘L · ⇧⌘G |
| Buscar | ⌘F |
| Vista previa grande | Espacio |
| Nueva carpeta / documento | ⇧⌘N / ⌥⌘N |
| Copiar ruta | ⌥⌘C |
| Ocultos | ⇧⌘. |
| Esta Mac · Inicio · Escritorio · Descargas · Apps | ⇧⌘C · ⇧⌘H · ⇧⌘D · ⌥⌘L · ⇧⌘A |

## Estructura

```
Sources/Baqueano/
  App.swift                 escena, menús y atajos
  Models/                   FileItem, BrowserTab (navegación, selección, carga), WindowModel (pestañas, panel doble)
  Services/                 FileOps (disco), OperationCenter (copiar/mover/combinar/deshacer), Volumes, Clipboard, Icons
  Support/                  Prefs, KeyboardRouter (teclado estilo Windows), Localization (español/inglés)
  Views/                    ventana, barra de comandos, panel, vistas, barra lateral, vista previa, menú contextual, ajustes
```

## Pendiente / ideas

- Reemplazar al Finder como visor por defecto (macOS no lo permite del todo; se puede asignar a una tecla rápida global).
- Editar etiquetas, carpetas inteligentes, conexión a servidores (SMB/SFTP) desde la app.
- Progreso por bytes en copias grandes y cola de operaciones pausable.
