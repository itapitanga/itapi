#!/bin/bash
# Build script: produces itapi-VERSION-x86_64.AppImage
# Bundles: Ruby runtime + gems
# Requires on target: GTK3, GtkSourceView3 (standard on any GNOME/GTK desktop)
#
# Usage:
#   cd /path/to/itapi
#   bash packaging/build-appimage.sh
#
# Dependencies (install once):
#   sudo apt install ruby-dev libgtk-3-dev libgtksourceview-3.0-dev \
#                   librsvg2-bin wget squashfs-tools
set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────────────
APP_NAME="itapi"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(ruby -r "${REPO_ROOT}/lib/itapi/version" -e 'puts Itapi::VERSION')"
ARCH="x86_64"
OUTPUT="${REPO_ROOT}/${APP_NAME}-${VERSION}-${ARCH}.AppImage"
APPDIR="${REPO_ROOT}/packaging/AppDir"

# Detect Ruby being used (rbenv, rvm, or system)
# RbConfig gives the real binary, bypassing rbenv/rvm shims
RUBY_BIN="$(ruby -e 'puts RbConfig::CONFIG["bindir"] + "/ruby"')"
RUBY_PREFIX="$(ruby -e 'puts RbConfig::CONFIG["prefix"]')"
RUBY_VERSION="$(ruby -e 'puts RUBY_VERSION')"
GEM_DIR="$(ruby -e 'puts Gem.default_dir')"

echo "==> Building ${APP_NAME} ${VERSION}"
echo "    Ruby:    ${RUBY_BIN} (${RUBY_VERSION})"
echo "    Prefix:  ${RUBY_PREFIX}"
echo "    Gems:    ${GEM_DIR}"
echo "    Output:  ${OUTPUT}"
echo

# ── Download appimagetool if missing ─────────────────────────────────────────
APPIMAGETOOL="${REPO_ROOT}/packaging/appimagetool-x86_64.AppImage"
if [[ ! -x "${APPIMAGETOOL}" ]]; then
  echo "==> Downloading appimagetool..."
  wget -q --show-progress -O "${APPIMAGETOOL}" \
    "https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage"
  chmod +x "${APPIMAGETOOL}"
fi

# ── Clean and create AppDir ───────────────────────────────────────────────────
echo "==> Preparing AppDir..."
rm -rf "${APPDIR}"
mkdir -p "${APPDIR}/usr/bin"
mkdir -p "${APPDIR}/usr/lib/ruby"
mkdir -p "${APPDIR}/usr/share/itapi"

# ── Copy Ruby binary and shared library ──────────────────────────────────────
echo "==> Copying Ruby runtime..."
cp "${RUBY_BIN}" "${APPDIR}/usr/bin/ruby"

# Copy libruby.so (needed by the ruby binary itself)
LIBRUBY="$(ldd "${RUBY_BIN}" | grep libruby | awk '{print $3}')"
if [[ -n "${LIBRUBY}" && -f "${LIBRUBY}" ]]; then
  mkdir -p "${APPDIR}/usr/lib"
  cp "${LIBRUBY}" "${APPDIR}/usr/lib/"
fi

# ── Copy Ruby stdlib ──────────────────────────────────────────────────────────
RUBY_LIB="$(ruby -e 'puts RbConfig::CONFIG["rubylibdir"]')"
RUBY_ARCHLIB="$(ruby -e 'puts RbConfig::CONFIG["archdir"]')"

cp -r "${RUBY_LIB}"     "${APPDIR}/usr/lib/ruby/lib"
cp -r "${RUBY_ARCHLIB}" "${APPDIR}/usr/lib/ruby/arch"

# ── Install gems into AppDir (clean, production only) ─────────────────────────
echo "==> Installing gems into AppDir..."
GEM_APPDIR="${APPDIR}/usr/lib/gems"
mkdir -p "${GEM_APPDIR}"

# Use bundler to install only the gemspec deps into the AppDir
cd "${REPO_ROOT}"
bundle install --path "${GEM_APPDIR}" --without development test 2>/dev/null || \
  GEM_HOME="${GEM_APPDIR}" gem install gtk3 gtksourceview3 --no-document

# ── Copy app source ──────────────────────────────────────────────────────────
echo "==> Copying app files..."
cp -r "${REPO_ROOT}/lib"    "${APPDIR}/usr/share/itapi/lib"
cp -r "${REPO_ROOT}/assets" "${APPDIR}/usr/share/itapi/assets"

# ── Write AppRun ──────────────────────────────────────────────────────────────
echo "==> Writing AppRun..."
cat > "${APPDIR}/AppRun" <<'APPRUN'
#!/bin/bash
HERE="$(dirname "$(readlink -f "${0}")")"

# Ruby runtime inside the AppImage
export PATH="${HERE}/usr/bin:${PATH}"

# libruby.so location
export LD_LIBRARY_PATH="${HERE}/usr/lib:${LD_LIBRARY_PATH:-}"

# Stdlib
export RUBYLIB="${HERE}/usr/lib/ruby/lib:${HERE}/usr/lib/ruby/arch"

# Gems bundled inside the AppImage
GEMS_DIR="${HERE}/usr/lib/gems"
# Find the ruby/VERSION subdirectory created by bundler --path
BUNDLED_GEMS="$(find "${GEMS_DIR}" -maxdepth 3 -name "gems" -type d 2>/dev/null | head -1)"
if [[ -n "${BUNDLED_GEMS}" ]]; then
  BUNDLED_GEMS_PARENT="$(dirname "${BUNDLED_GEMS}")"
  export GEM_HOME="${BUNDLED_GEMS_PARENT}"
  export GEM_PATH="${BUNDLED_GEMS_PARENT}"
fi

# App source
APP_LIB="${HERE}/usr/share/itapi/lib"
export ITAPI_ROOT="${HERE}/usr/share/itapi"

exec "${HERE}/usr/bin/ruby" -I "${APP_LIB}" "${APP_LIB}/itapi/app.rb" "$@"
APPRUN
chmod +x "${APPDIR}/AppRun"

# Patch app.rb entrypoint to be directly invokable (assets path)
# The app resolves assets relative to __dir__, which works inside AppImage.

# ── Desktop file and icon ─────────────────────────────────────────────────────
echo "==> Copying desktop integration files..."
cp "${REPO_ROOT}/packaging/itapi.desktop" "${APPDIR}/itapi.desktop"
cp "${REPO_ROOT}/packaging/itapi.desktop" "${APPDIR}/usr/share/itapi/"

# Convert SVG icon to PNG (requires librsvg2-bin)
if command -v rsvg-convert &>/dev/null; then
  rsvg-convert -w 256 -h 256 "${REPO_ROOT}/packaging/itapi.svg" \
    -o "${APPDIR}/itapi.png"
  cp "${APPDIR}/itapi.png" "${APPDIR}/.DirIcon"
else
  echo "    [warn] rsvg-convert not found — install librsvg2-bin for icon conversion"
  echo "           Continuing without PNG icon (AppImage will still build)"
fi

# ── Build AppImage ────────────────────────────────────────────────────────────
echo "==> Building AppImage..."
cd "${REPO_ROOT}"
ARCH="${ARCH}" "${APPIMAGETOOL}" "${APPDIR}" "${OUTPUT}" 2>&1

echo
echo "Done! → ${OUTPUT}"
echo
echo "Run with:"
echo "  chmod +x ${OUTPUT##*/}"
echo "  ./${OUTPUT##*/}"
echo "  ./${OUTPUT##*/} path/to/file.rb"
