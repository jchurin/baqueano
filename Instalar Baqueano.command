#!/bin/bash
# Doble clic: elige el idioma, compila, copia Baqueano.app a ~/Applications y la abre.
cd "$(dirname "$0")"

# 1. Idioma (se puede cambiar después en Baqueano → Ajustes)
ACTUAL="$(defaults read com.jchurin.baqueano language 2>/dev/null || echo es)"
[ "$ACTUAL" = "en" ] && DEF="English" || DEF="Español"
ELEGIDO="$(osascript -e "choose from list {\"Español\", \"English\"} with title \"Baqueano\" with prompt \"¿En qué idioma querés usar Baqueano?  /  Which language should Baqueano use?\" default items {\"$DEF\"} OK button name \"Instalar\" cancel button name \"Cancelar\"" 2>/dev/null)"
case "$ELEGIDO" in
  English) LANG_CODE=en ;;
  Español) LANG_CODE=es ;;
  *) echo "Instalación cancelada."; exit 0 ;;
esac
defaults write com.jchurin.baqueano language "$LANG_CODE"
defaults write com.jchurin.baqueano AppleLanguages -array "$LANG_CODE"
echo "▸ Idioma: $ELEGIDO"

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
