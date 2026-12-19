#!/bin/sh
set -eu

# Arch Linux dependencies for building and smoke-testing the AppImage.
# This script is intended to run inside the pkgforge Arch Linux container
# (or an equivalent Arch Linux build environment).

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)

# Pinned pkgforge-dev/Anylinux-AppImages helpers.
# Update the ref and checksums together when bumping the helpers.
QUICK_SHARUN_REF=fe3fd90c8199206bec3e83ab154928835cb56930
QUICK_SHARUN_SHA256=8018db1f62c661c54be2aedef58af0573190ad6c96595ab1d48a57b49537fc87
QUICK_SHARUN_URL="https://raw.githubusercontent.com/pkgforge-dev/Anylinux-AppImages/${QUICK_SHARUN_REF}/useful-tools/quick-sharun.sh"

GET_DEBLOATED_PKGS_REF=fe3fd90c8199206bec3e83ab154928835cb56930
GET_DEBLOATED_PKGS_SHA256=ed6040110f3c5793be0cb577dc60f2922c90a32ba7e108e37cc1aa0e49fed43b
GET_DEBLOATED_PKGS_URL="https://raw.githubusercontent.com/pkgforge-dev/Anylinux-AppImages/${GET_DEBLOATED_PKGS_REF}/useful-tools/get-debloated-pkgs.sh"

install_pinned_helper() {
    helper_name=$1
    helper_ref=$2
    helper_sha256=$3
    helper_url=$4

    if command -v "$helper_name" >/dev/null 2>&1; then
        return 0
    fi

    echo "Installing $helper_name from pkgforge-dev/Anylinux-AppImages (${helper_ref})..."
    echo "---------------------------------------------------------------"
    tmp_helper=$(mktemp "${TMPDIR:-/tmp}/${helper_name}.XXXXXX")
    if ! curl -fsSL "$helper_url" -o "$tmp_helper"; then
        rm -f "$tmp_helper"
        return 1
    fi
    if ! printf '%s  %s\n' "$helper_sha256" "$tmp_helper" | sha256sum -c -; then
        echo "ERROR: $helper_name checksum verification failed." >&2
        rm -f "$tmp_helper"
        return 1
    fi
    install -Dm755 "$tmp_helper" "/usr/local/bin/$helper_name"
    rm -f "$tmp_helper"
}

if ! command -v pacman >/dev/null 2>&1; then
    echo "ERROR: pacman not found; run this script in an Arch Linux container." >&2
    exit 1
fi

echo "Installing Arch Linux build and runtime dependencies..."
echo "---------------------------------------------------------------"
pacman -Syu --noconfirm --needed
# ttf-dejavu is for the smoke test only: Avalonia needs at least one
# installed font family inside the container; fonts are not bundled into the
# AppImage.
pacman -S --noconfirm --needed \
    base-devel \
    git \
    curl \
    ca-certificates \
    unzip \
    tar \
    zstd \
    patchelf \
    binutils \
    strace \
    gawk \
    findutils \
    grep \
    sed \
    icu \
    openssl-3 \
    krb5 \
    zlib \
    libunwind \
    gcc-libs \
    libx11 \
    libxcursor \
    libxext \
    libxfixes \
    libxi \
    libxrandr \
    libxrender \
    libxinerama \
    libxtst \
    libxt \
    libxkbcommon \
    libice \
    libsm \
    fontconfig \
    freetype2 \
    mesa \
    dbus \
    xorg-server-xvfb \
    desktop-file-utils \
    ttf-dejavu
echo "---------------------------------------------------------------"

install_pinned_helper quick-sharun "$QUICK_SHARUN_REF" "$QUICK_SHARUN_SHA256" "$QUICK_SHARUN_URL"
install_pinned_helper get-debloated-pkgs "$GET_DEBLOATED_PKGS_REF" "$GET_DEBLOATED_PKGS_SHA256" "$GET_DEBLOATED_PKGS_URL"

# Arch's stock mesa pulls in libgallium linked against libLLVM. quick-sharun
# rejects that because it would add a very large library that only helps the
# software rasterizer. Use pkgforge's debloated Mesa packages instead.
echo "Installing debloated Mesa packages (no libLLVM dependency)..."
echo "---------------------------------------------------------------"
get-debloated-pkgs --add-mesa --prefer-nano
echo "---------------------------------------------------------------"

echo "==> Reading required .NET SDK from global.json..."

GLOBAL_JSON="$REPO_ROOT/global.json"

if [ ! -f "$GLOBAL_JSON" ]; then
    echo "ERROR: global.json not found at $GLOBAL_JSON" >&2
    exit 1
fi

SDK_VERSION=$(sed -n \
    's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
    "$GLOBAL_JSON" | head -n 1)

if [ -z "$SDK_VERSION" ]; then
    echo "ERROR: Could not read sdk.version from global.json." >&2
    exit 1
fi

echo "==> Installing .NET SDK $SDK_VERSION..."

DOTNET_INSTALL_DIR="/usr/share/dotnet"

curl -fsSL https://dot.net/v1/dotnet-install.sh \
    -o /tmp/dotnet-install.sh

sh /tmp/dotnet-install.sh \
    --version "$SDK_VERSION" \
    --install-dir "$DOTNET_INSTALL_DIR"

export DOTNET_ROOT="$DOTNET_INSTALL_DIR"
export PATH="$DOTNET_INSTALL_DIR:$PATH"

echo "==> Verifying selected .NET SDK..."
SELECTED_VERSION=$(cd "$REPO_ROOT" && dotnet --version)

if [ "$SELECTED_VERSION" != "$SDK_VERSION" ]; then
    echo "ERROR: Expected .NET SDK $SDK_VERSION, got $SELECTED_VERSION." >&2
    exit 1
fi

dotnet --list-sdks
echo "==> .NET SDK $SELECTED_VERSION ready."
echo "---------------------------------------------------------------"
echo "Dependencies are ready."
