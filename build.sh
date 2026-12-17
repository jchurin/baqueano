#!/bin/bash
# Compila Baqueano y arma Baqueano.app.
# Requiere Xcode o las Command Line Tools (xcode-select --install).
# Usa swiftc directo (no Swift Package Manager) para no depender de que SPM esté sano.
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"
OPT="-O"; [ "$CONFIG" = "debug" ] && OPT="-Onone -g"
ARCH="$(uname -m)"
mkdir -p build
SOURCES=()
while IFS= read -r f; do SOURCES+=("$f"); done < <(find Sources/Baqueano -name '*.swift' | sort)

echo "▸ Compilando ${#SOURCES[@]} archivos ($CONFIG, $ARCH)…"
if ! xcrun swiftc $OPT -parse-as-library -swift-version 5 \
      -target "$ARCH-apple-macosx14.0" -module-name Baqueano \
      "${SOURCES[@]}" -o build/Baqueano-bin > build.log 2>&1; then
  grep -E "error:" build.log | sort -u | head -60
  echo "✗ La compilación falló. Detalle completo en build.log"
  exit 1
fi

APP="build/Baqueano.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/Baqueano-bin "$APP/Contents/MacOS/Baqueano"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Carpetas de idioma: con ellas macOS traduce también los menús propios del sistema.
mkdir -p "$APP/Contents/Resources/es.lproj" "$APP/Contents/Resources/en.lproj"
touch "$APP/Contents/Resources/es.lproj/Localizable.strings" "$APP/Contents/Resources/en.lproj/Localizable.strings"
# Firma local (ad hoc) para que macOS la deje abrir y recuerde los permisos.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "✓ Listo: $APP"
