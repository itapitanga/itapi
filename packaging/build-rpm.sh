#!/usr/bin/env bash
# packaging/build-rpm.sh — Build an RPM package for itapi
# Requires: rpm-build, ruby-devel, gtk3-devel, gtksourceview3-devel
# Usage: bash packaging/build-rpm.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

# Read version from lib/itapi/version.rb
VERSION=$(ruby -e "require '${ROOT_DIR}/lib/itapi/version'; puts Itapi::VERSION" 2>/dev/null || echo "0.1.0")
RELEASE=1
ARCH=$(uname -m)
PKG_NAME="itapi"

echo "==> Building RPM: ${PKG_NAME}-${VERSION}-${RELEASE}.${ARCH}.rpm"

RPMBUILD_DIR="$(mktemp -d)"
trap "rm -rf ${RPMBUILD_DIR}" EXIT

mkdir -p "${RPMBUILD_DIR}"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

# Create source tarball
SRCDIR="${RPMBUILD_DIR}/SOURCES/${PKG_NAME}-${VERSION}"
mkdir -p "${SRCDIR}"
cp -r "${ROOT_DIR}/lib"     "${SRCDIR}/"
cp -r "${ROOT_DIR}/bin"     "${SRCDIR}/"
cp -r "${ROOT_DIR}/assets"  "${SRCDIR}/"
cp    "${ROOT_DIR}/itapi.gemspec" "${SRCDIR}/" 2>/dev/null || true
cp    "${ROOT_DIR}/Gemfile"       "${SRCDIR}/" 2>/dev/null || true

tar -czf "${RPMBUILD_DIR}/SOURCES/${PKG_NAME}-${VERSION}.tar.gz" \
  -C "${RPMBUILD_DIR}/SOURCES" "${PKG_NAME}-${VERSION}"

# Write spec file
cat > "${RPMBUILD_DIR}/SPECS/${PKG_NAME}.spec" <<SPEC
Name:           ${PKG_NAME}
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Lightweight text editor built with Ruby and GTK3
License:        MIT
URL:            https://github.com/itapitanga/itapi
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
Requires:       ruby >= 3.0
Requires:       rubygem-gtk3
Requires:       rubygem-gtksourceview3
Requires:       gtk3
Requires:       gtksourceview3

%description
itapi is a lightweight desktop text editor built with Ruby, GTK3 and
GtkSourceView3, inspired by VS Code / Zed. Features: tabs, find bar,
command palette, file finder, file tree sidebar, git gutter, LSP support,
integrated terminal, and project-wide search.

%prep
%setup -q

%install
install -d %{buildroot}/usr/lib/%{name}
cp -r lib assets %{buildroot}/usr/lib/%{name}/

install -d %{buildroot}/usr/bin
install -m 0755 bin/itapi %{buildroot}/usr/bin/itapi

# Patch shebang to use system ruby
sed -i '1s|.*|#!/usr/bin/env ruby|' %{buildroot}/usr/bin/itapi

# Rewrite ITAPI_ROOT in launcher
sed -i "s|ENV\\[\"ITAPI_ROOT\"\\].*|ENV[\"ITAPI_ROOT\"] ||= \"/usr/lib/%{name}\"|" \
  %{buildroot}/usr/bin/itapi || true

install -d %{buildroot}/usr/share/applications
cat > %{buildroot}/usr/share/applications/%{name}.desktop <<DESKTOP
[Desktop Entry]
Name=itapi
Comment=Lightweight Ruby/GTK3 text editor
Exec=/usr/bin/itapi %F
Icon=%{name}
Terminal=false
Type=Application
Categories=Development;TextEditor;
MimeType=text/plain;
StartupWMClass=itapi
DESKTOP

install -d %{buildroot}/usr/share/pixmaps
cp /dev/null %{buildroot}/usr/share/pixmaps/%{name}.png 2>/dev/null || true

%files
/usr/lib/%{name}/
/usr/bin/itapi
/usr/share/applications/%{name}.desktop
%ghost /usr/share/pixmaps/%{name}.png

%changelog
* $(date "+%a %b %d %Y") itapi packager <noreply@itapi> - ${VERSION}-${RELEASE}
- Automated RPM build
SPEC

# Build
rpmbuild --define "_topdir ${RPMBUILD_DIR}" \
         --define "_builddir ${RPMBUILD_DIR}/BUILD" \
         -bb "${RPMBUILD_DIR}/SPECS/${PKG_NAME}.spec"

# Copy result
OUTPUT="${ROOT_DIR}/packaging"
find "${RPMBUILD_DIR}/RPMS" -name "*.rpm" -exec cp {} "${OUTPUT}/" \;

echo ""
echo "==> Done: $(ls ${OUTPUT}/*.rpm | grep "${VERSION}" | tail -1)"
