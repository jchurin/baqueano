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
# Firma. Con un certificado propio estable ("Baqueano Dev" en el llavero), macOS recuerda los
# permisos de privacidad entre compilaciones. Sin él, la firma es "ad hoc" y cambia cada vez:
# macOS la ve como otra app y vuelve a pedir acceso a Documentos, Escritorio, etc.
IDENTITY="Baqueano Dev"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$IDENTITY\"" \
   && codesign --force --deep --sign "$IDENTITY" "$APP" >/dev/null 2>&1; then
  echo "▸ Firmada con el certificado «$IDENTITY»" | tee build/firma.txt
else
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
  echo "▸ Firmada ad hoc (macOS va a volver a pedir permisos; ver README → Certificado)" | tee build/firma.txt
  codesign --force --deep --sign "$IDENTITY" "$APP" 2>&1 | tail -2 >> build/firma.txt || true
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
fi
echo "✓ Listo: $APP"
