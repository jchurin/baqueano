#!/bin/bash
# Doble clic: elige el idioma, compila, copia Baqueano.app a ~/Applications y la abre.
cd "$(dirname "$0")"

# 1. Idioma (se puede cambiar después en Baqueano → Ajustes)
ACTUAL="$(defaults read com.jchurin.baqueano language 2>/dev/null || echo es)"
[ "$ACTUAL" = "en" ] && DEF="English" || DEF="Español"
# Si nadie responde en 20 segundos, sigue con el idioma actual.
ELEGIDO="$(osascript -e "button returned of (display dialog \"¿En qué idioma querés usar Baqueano?\nWhich language should Baqueano use?\" with title \"Baqueano\" buttons {\"Cancelar\", \"English\", \"Español\"} default button \"$DEF\" cancel button \"Cancelar\" giving up after 20)" 2>/dev/null)"
RC=$?
[ $RC -ne 0 ] && { echo "Instalación cancelada."; exit 0; }   # tocó Cancelar
[ -z "$ELEGIDO" ] && ELEGIDO="$DEF"                           # no respondió: idioma actual
case "$ELEGIDO" in
  English) LANG_CODE=en ;;
  Español) LANG_CODE=es ;;
  *) echo "Instalación cancelada."; exit 0 ;;
esac
defaults write com.jchurin.baqueano language "$LANG_CODE"
defaults write com.jchurin.baqueano AppleLanguages -array "$LANG_CODE"
echo "▸ Idioma: $ELEGIDO"
# Medición de rendimiento (solo para desarrollo): se activa creando la carpeta .perf en el proyecto.
if [ -d .perf ]; then defaults write com.jchurin.baqueano perfLog -bool true; else defaults delete com.jchurin.baqueano perfLog 2>/dev/null; fi
defaults delete com.jchurin.baqueano perfDir 2>/dev/null

# 2. Compilar
./build.sh release || { echo; read -n 1 -s -r -p "Pulsá una tecla para cerrar"; exit 1; }

# 3. Instalar (si estaba abierta, la cierra para abrir la versión nueva)
pkill -x Baqueano >/dev/null 2>&1 || true
sleep 1
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Baqueano.app"
cp -R build/Baqueano.app "$HOME/Applications/"
echo "✓ Instalada en ~/Applications/Baqueano.app"
open "$HOME/Applications/Baqueano.app"
