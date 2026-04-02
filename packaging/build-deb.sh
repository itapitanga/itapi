#!/usr/bin/env bash
# build-deb.sh — Build a .deb package for itapi
# Usage: bash packaging/build-deb.sh
# Output: itapi_<version>_amd64.deb in the project root

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Read version from lib/itapi/version.rb
VERSION=$(ruby -e "load '${PROJECT_ROOT}/lib/itapi/version.rb'; puts Itapi::VERSION" 2>/dev/null || echo "0.1.0")
ARCH="amd64"
PKG_NAME="itapi"
PKG_DIR="${PROJECT_ROOT}/${PKG_NAME}_${VERSION}_${ARCH}"

echo "Building itapi ${VERSION} for ${ARCH}…"

# ── Clean up previous build ────────────────────────────────────────────────
rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR"

# ── Debian control structure ───────────────────────────────────────────────
DEBIAN_DIR="${PKG_DIR}/DEBIAN"
mkdir -p "$DEBIAN_DIR"

cat > "${DEBIAN_DIR}/control" <<EOF
Package: ${PKG_NAME}
Version: ${VERSION}
Architecture: ${ARCH}
Maintainer: itapi contributors <itapi@example.com>
Depends: ruby (>= 2.7), libgtk-3-0 (>= 3.22), libgtksourceview-3.0-1 (>= 3.24), ruby-gtk3, ruby-gtksourceview3
Recommends: ripgrep, ruby-lsp
Section: editors
Priority: optional
Description: itapi — fast, minimal text editor powered by GTK3 and Ruby
 A keyboard-driven code editor inspired by Neovim and VS Code.
 Supports tabs, syntax highlighting, LSP, integrated terminal,
 project search, and Git gutter indicators.
 .
 Features:
  * GTK3/GtkSourceView3 native UI
  * Language Server Protocol (LSP) integration
  * Integrated terminal (requires ruby-vte3)
  * Project-wide search with ripgrep backend
  * Git gutter indicators and blame
Homepage: https://github.com/itapitanga/itapi
EOF

# ── Application files ──────────────────────────────────────────────────────
INSTALL_ROOT="${PKG_DIR}/usr"

# Executable
BIN_DIR="${INSTALL_ROOT}/bin"
mkdir -p "$BIN_DIR"
cat > "${BIN_DIR}/itapi" <<'WRAPPER'
#!/usr/bin/env ruby
# frozen_string_literal: true
$LOAD_PATH.unshift "/usr/lib/itapi/lib"
ENV["ITAPI_ROOT"] = "/usr/lib/itapi"
load "/usr/lib/itapi/bin/itapi"
WRAPPER
chmod +x "${BIN_DIR}/itapi"

# Library files
LIB_DIR="${INSTALL_ROOT}/lib/itapi"
mkdir -p "${LIB_DIR}/lib" "${LIB_DIR}/assets" "${LIB_DIR}/bin"
cp -r "${PROJECT_ROOT}/lib/"    "${LIB_DIR}/lib/"
cp -r "${PROJECT_ROOT}/assets/" "${LIB_DIR}/assets/"
cp    "${PROJECT_ROOT}/bin/itapi" "${LIB_DIR}/bin/itapi"

# Desktop entry
APPS_DIR="${INSTALL_ROOT}/share/applications"
mkdir -p "$APPS_DIR"
cp "${PROJECT_ROOT}/packaging/itapi.desktop" "${APPS_DIR}/io.github.itapitanga.itapi.desktop"
# Fix Exec path in desktop file
sed -i "s|Exec=.*|Exec=/usr/bin/itapi %f|" "${APPS_DIR}/io.github.itapitanga.itapi.desktop"

# Icon
ICON_DIR="${INSTALL_ROOT}/share/icons/hicolor/scalable/apps"
mkdir -p "$ICON_DIR"
cp "${PROJECT_ROOT}/packaging/itapi.svg" \
   "${ICON_DIR}/io.github.itapitanga.itapi.svg"

# Man page directory (optional)
MAN_DIR="${INSTALL_ROOT}/share/man/man1"
mkdir -p "$MAN_DIR"
cat > "${MAN_DIR}/itapi.1" <<'MAN'
.TH ITAPI 1 "2024" "itapi" "User Commands"
.SH NAME
itapi \- fast, minimal GTK3 text editor
.SH SYNOPSIS
.B itapi
[\fIFILE\fR|\fIDIRECTORY\fR]
.SH DESCRIPTION
itapi is a keyboard\-driven code editor built with Ruby and GTK3.
.SH OPTIONS
.TP
\fIFILE\fR
Open FILE on startup.
.TP
\fIDIRECTORY\fR
Open DIRECTORY in the file tree.
.SH KEYBOARD SHORTCUTS
See /usr/share/doc/itapi/shortcuts.txt or the ROADMAP.md for a full list.
.SH AUTHOR
itapi contributors.
MAN

# ── postinst / prerm scripts ───────────────────────────────────────────────
cat > "${DEBIAN_DIR}/postinst" <<'EOF'
#!/bin/sh
set -e
update-desktop-database -q /usr/share/applications 2>/dev/null || true
gtk-update-icon-cache -qtf /usr/share/icons/hicolor 2>/dev/null || true
EOF
chmod 755 "${DEBIAN_DIR}/postinst"

cat > "${DEBIAN_DIR}/prerm" <<'EOF'
#!/bin/sh
set -e
# Nothing to do pre-removal
exit 0
EOF
chmod 755 "${DEBIAN_DIR}/prerm"

# ── Fix permissions ────────────────────────────────────────────────────────
find "$PKG_DIR" -type d -exec chmod 755 {} \;
find "$PKG_DIR" -type f -exec chmod 644 {} \;
chmod 755 "${BIN_DIR}/itapi"
chmod 755 "${DEBIAN_DIR}/postinst"
chmod 755 "${DEBIAN_DIR}/prerm"
chmod 755 "${LIB_DIR}/bin/itapi"

# ── Build .deb ─────────────────────────────────────────────────────────────
OUTPUT="${PROJECT_ROOT}/${PKG_NAME}_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$PKG_DIR" "$OUTPUT"

# Cleanup staging dir
rm -rf "$PKG_DIR"

echo ""
echo "Package built: ${OUTPUT}"
echo ""
echo "Install with:"
echo "  sudo dpkg -i ${OUTPUT}"
echo "  sudo apt-get install -f   # fix any missing deps"
