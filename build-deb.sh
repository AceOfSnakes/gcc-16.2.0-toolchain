#!/usr/bin/env bash
set -euo pipefail

# Packages a compiled gcc-<VERSION>-ubuntu24.04-x86_64-aarch64.tar.zst archive
# into a standalone Debian package (gcc-<VERSION>-toolchain_<DEB_VERSION>_amd64.deb)
# so multiple GCC 16.x versions (e.g., 16.1.0 and 16.2.0) can be installed side-by-side
# under /usr/local/gcc-<VERSION> on Ubuntu 24.04 and 26.04.

GCC_VERSION="${1:-16.2.0}"
DEB_VERSION="${2:-${GCC_VERSION}-1}"
ARCHIVE="${3:-gcc-${GCC_VERSION}-ubuntu24.04-x86_64-aarch64.tar.zst}"
PKG_NAME="gcc-${GCC_VERSION}-toolchain"
ARCH="amd64"
BUILD_DIR="$(mktemp -d)"
PKG_ROOT="${BUILD_DIR}/${PKG_NAME}_${DEB_VERSION}_${ARCH}"

cleanup() {
    rm -rf "${BUILD_DIR}"
}
trap cleanup EXIT

if [[ ! -f "${ARCHIVE}" ]]; then
    echo "Error: Archive '${ARCHIVE}' not found."
    echo "Usage: $0 [gcc-version] [deb-version] [path-to-tar.zst]"
    echo "Example: $0 16.1.0 16.1.0-1 gcc-16.1.0-ubuntu24.04-x86_64-aarch64.tar.zst"
    exit 1
fi

echo "==> Preparing ${PKG_NAME} (${DEB_VERSION}) in ${PKG_ROOT}..."
mkdir -p "${PKG_ROOT}/DEBIAN"
mkdir -p "${PKG_ROOT}/usr/local"
mkdir -p "${PKG_ROOT}/etc/ld.so.conf.d"
mkdir -p "${PKG_ROOT}/etc/profile.d"

# Extract gcc-${GCC_VERSION}/{x86_64-linux-gnu,aarch64-linux-gnu} into /usr/local
tar --zstd -xf "${ARCHIVE}" -C "${PKG_ROOT}/usr/local"

if [[ ! -d "${PKG_ROOT}/usr/local/gcc-${GCC_VERSION}" ]]; then
    echo "Error: Expected top-level directory 'gcc-${GCC_VERSION}' inside ${ARCHIVE}."
    exit 1
fi

# Register version-specific x86_64 runtime library path for ldconfig
cat << EOF > "${PKG_ROOT}/etc/ld.so.conf.d/gcc-${GCC_VERSION}-x86_64.conf"
/usr/local/gcc-${GCC_VERSION}/x86_64-linux-gnu/lib64
EOF

# Register version-specific compiler bin directories in system PATH
cat << EOF > "${PKG_ROOT}/etc/profile.d/gcc-${GCC_VERSION}.sh"
export PATH="/usr/local/gcc-${GCC_VERSION}/x86_64-linux-gnu/bin:/usr/local/gcc-${GCC_VERSION}/aarch64-linux-gnu/bin:\$PATH"
EOF
chmod 0644 "${PKG_ROOT}/etc/profile.d/gcc-${GCC_VERSION}.sh"

# Calculate installed size in KiB
INSTALLED_SIZE=$(du -sk "${PKG_ROOT}/usr" | cut -f1)

# Create DEBIAN/control
cat << EOF > "${PKG_ROOT}/DEBIAN/control"
Package: ${PKG_NAME}
Version: ${DEB_VERSION}
Section: devel
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE}
Maintainer: AceOfSnakes <noreply@github.com>
Depends: libc6 (>= 2.39), libc6-dev, libisl23, libmpc3, libmpfr6, libgmp10, binutils, binutils-aarch64-linux-gnu, libc6-dev-arm64-cross, linux-libc-dev-arm64-cross
Description: GCC ${GCC_VERSION} native x86_64 and cross aarch64 C/C++ toolchains
 Prebuilt GCC ${GCC_VERSION} toolchains installed under /usr/local/gcc-${GCC_VERSION}/x86_64-linux-gnu
 and /usr/local/gcc-${GCC_VERSION}/aarch64-linux-gnu for Ubuntu 24.04 (Noble) and 26.04.
 Can be installed side-by-side with other gcc-<version>-toolchain packages.
EOF

# Create DEBIAN/postinst to fix Ubuntu's cross-libc linker scripts and run ldconfig
cat << 'EOF' > "${PKG_ROOT}/DEBIAN/postinst"
#!/bin/sh
set -e

case "$1" in
    configure)
        for script in /usr/aarch64-linux-gnu/lib/libc.so /usr/aarch64-linux-gnu/lib/libm.so; do
            if [ -f "$script" ]; then
                sed -i 's|/usr/aarch64-linux-gnu||g' "$script"
            fi
        done
        ldconfig
        ;;
esac

exit 0
EOF
chmod 0755 "${PKG_ROOT}/DEBIAN/postinst"

# Create DEBIAN/postrm to refresh ldconfig on removal
cat << 'EOF' > "${PKG_ROOT}/DEBIAN/postrm"
#!/bin/sh
set -e

case "$1" in
    remove|purge)
        ldconfig
        ;;
esac

exit 0
EOF
chmod 0755 "${PKG_ROOT}/DEBIAN/postrm"

# Mark conffiles so dpkg preserves user edits if any
cat << EOF > "${PKG_ROOT}/DEBIAN/conffiles"
/etc/ld.so.conf.d/gcc-${GCC_VERSION}-x86_64.conf
/etc/profile.d/gcc-${GCC_VERSION}.sh
EOF

OUT_DEB="${PKG_NAME}_${DEB_VERSION}_${ARCH}.deb"
echo "==> Building ${OUT_DEB} (zstd compressed)..."
dpkg-deb --root-owner-group -Zzstd -b "${PKG_ROOT}" "${OUT_DEB}"
sha256sum "${OUT_DEB}" > "${OUT_DEB}.sha256"

echo "==> Done: ${OUT_DEB}"
ls -lh "${OUT_DEB}" "${OUT_DEB}.sha256"
