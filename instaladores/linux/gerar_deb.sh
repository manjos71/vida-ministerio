#!/usr/bin/env bash
# Gera o instalador .deb (Ubuntu, Pop!_OS, Mint, Debian) com a versão do pubspec.yaml.
# Uso: instaladores/linux/gerar_deb.sh   → dist/vida-ministerio_<versão>_amd64.deb
set -euo pipefail
cd "$(dirname "$0")/../.."

VERSAO=$(sed -n 's/^version: *\([0-9.]*\)+.*/\1/p' pubspec.yaml)
flutter build linux --release

PKG="build/deb/vida-ministerio_${VERSAO}_amd64"
rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" "$PKG/opt/vida-ministerio" "$PKG/usr/bin" "$PKG/usr/share/applications" "$PKG/usr/share/pixmaps"
cp -r build/linux/x64/release/bundle/. "$PKG/opt/vida-ministerio/"
ln -s /opt/vida-ministerio/vida_ministerio "$PKG/usr/bin/vida-ministerio"
cp assets/icons/app_icon.png "$PKG/usr/share/pixmaps/vida-ministerio.png"

# O nome do .desktop é o id do app: assim o painel mostra o ícone certo da janela.
cat > "$PKG/usr/share/applications/br.vidaministerio.vida_ministerio.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Vida e Ministério
Comment=Designações da reunião Vida e Ministério
Exec=/opt/vida-ministerio/vida_ministerio
Icon=vida-ministerio
Terminal=false
Categories=Office;
StartupWMClass=vida_ministerio
EOF

cat > "$PKG/DEBIAN/control" <<EOF
Package: vida-ministerio
Version: ${VERSAO}
Section: misc
Priority: optional
Architecture: amd64
Maintainer: Vida e Ministério <vida-ministerio@localhost>
Depends: libgtk-3-0t64 | libgtk-3-0, libsqlite3-0
Recommends: zenity
Description: Designações da reunião Vida e Ministério
 Estudantes, semanas, designações, diretrizes e formulários S-89.
EOF

dpkg-deb --build --root-owner-group "$PKG" >/dev/null
mkdir -p dist
cp "$PKG.deb" dist/
echo "dist/vida-ministerio_${VERSAO}_amd64.deb"
