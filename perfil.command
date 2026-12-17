#!/bin/bash
# Herramienta de desarrollo: graba durante 8 segundos qué está haciendo Baqueano
# (con el perfilador "sample" de macOS) y lo guarda en ~/Library/Logs/Baqueano/sample.txt.
mkdir -p "$HOME/Library/Logs/Baqueano"
echo "Grabando 8 segundos… usá Baqueano normalmente."
/usr/bin/sample Baqueano 8 -mayDie -file "$HOME/Library/Logs/Baqueano/sample.txt" >/dev/null 2>&1
echo "Listo: ~/Library/Logs/Baqueano/sample.txt"
