
#!/bin/sh
set -eu

# Build a self-contained x86_64 or ARM64 AppImage of GalaxyBudsClient
# using pkgforge-dev/Anylinux-AppImages quick-sharun.
#
# Must be run inside an Arch Linux container as root; do not run this on
# Fedora or another non-Arch host. Run get-dependencies.sh first.
export DOTNET_ROOT="/usr/share/dotnet"
export PATH="$DOTNET_ROOT:$PATH"

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
PROJECT="$REPO_ROOT/GalaxyBudsClient/GalaxyBudsClient.csproj"
NUGET_CONFIG="$REPO_ROOT/GalaxyBudsClient/nuget.config"

if [ -z "${VERSION:-}" ]; then
    VERSION=$(sed -n 's:.*<Version>\([^<]*\)</Version>.*:\1:p' \
        "$REPO_ROOT/GalaxyBudsClient/Application.props" | head -n 1)
fi
if [ -z "$VERSION" ]; then
    echo "ERROR: Could not determine VERSION from Application.props; set VERSION explicitly." >&2
    exit 1
fi

# Select target architecture.
# Supported values: 64bit (default), ARM64.
ARCH="${ARCH:-64bit}"

case "$ARCH" in
    64bit)
        RID=linux-x64
        EXPECTED_MACHINE=x86_64
        ;;
    ARM64)
        RID=linux-arm64
        EXPECTED_MACHINE=aarch64
        ;;
    *)
        echo "ERROR: Unsupported ARCH '$ARCH' (expected 64bit or ARM64)." >&2
        exit 1
        ;;
esac

# AppImage packaging and smoke tests must run in the target architecture.
HOST_MACHINE=$(uname -m)
if [ "$HOST_MACHINE" != "$EXPECTED_MACHINE" ]; then
    echo "ERROR: Target ARCH=$ARCH requires a $EXPECTED_MACHINE environment." >&2
    echo "Current environment: $HOST_MACHINE" >&2
    echo "Run this build in a container/runner matching the target architecture." >&2
    exit 1
fi

APPDIR="$SCRIPT_DIR/AppDir"
OUTPATH="$SCRIPT_DIR/dist"
APPNAME=GalaxyBudsClient
OUTNAME="${APPNAME}_Linux_${ARCH}.AppImage"
DESKTOP="$SCRIPT_DIR/me.timschneeberger.GalaxyBudsClient.desktop"
ICON="$SCRIPT_DIR/me.timschneeberger.GalaxyBudsClient.png"
UPINFO="${UPINFO:-gh-releases-zsync|luiz-fll|GalaxyBudsClient-AppImage|latest|*${ARCH}.AppImage.zsync}"

export APPDIR OUTPATH ARCH APPNAME VERSION DESKTOP ICON UPINFO OUTNAME

echo "==> Version: $VERSION"
echo "==> Architecture: $ARCH ($RID)"
echo "==> Cleaning previous AppDir and dist..."
rm -rf "$APPDIR" "$OUTPATH"

STAGING=$(mktemp -d "${TMPDIR:-/tmp}/GalaxyBudsClient-publish.XXXXXX")
cleanup() {
    rm -rf "$STAGING"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

echo "==> Restoring NuGet packages for $RID..."
dotnet restore -r "$RID" \
    --configfile "$NUGET_CONFIG" \
    "$PROJECT"

echo "==> Publishing self-contained single-file binary for $RID..."
dotnet publish -r "$RID" \
    -o "$STAGING" -c Release \
    -p:PublishSingleFile=true --self-contained true --no-restore \
    "$PROJECT"

BIN="$STAGING/GalaxyBudsClient"
if [ ! -x "$BIN" ]; then
    echo "ERROR: $BIN was not produced or is not executable." >&2
    exit 1
fi
if ! grep -aq 'DOTNET_BUNDLE_EXTRACT_BASE_DIR' "$BIN"; then
    echo "ERROR: $BIN is not a self-contained single-file .NET binary." >&2
    exit 1
fi

# Anylinux-AppImages requires the application to be installed under /usr
# before quick-sharun deploys it.
echo "==> Installing $BIN to /usr/bin/GalaxyBudsClient..."
install -Dm755 "$BIN" /usr/bin/GalaxyBudsClient

for lib in /usr/lib/libssl.so.3 /usr/lib/libcrypto.so.3; do
    if [ ! -e "$lib" ]; then
        echo "ERROR: Required OpenSSL 3 library missing: $lib" >&2
        exit 1
    fi
done

echo "==> Deploying AppDir with quick-sharun..."
# .NET loads OpenSSL lazily, so quick-sharun's startup trace can miss it.
# Pass it explicitly so TLS/crypto do not rely on the host OpenSSL.
quick-sharun /usr/bin/GalaxyBudsClient \
    /usr/lib/libssl.so.3 \
    /usr/lib/libcrypto.so.3

for f in "$APPDIR/AppRun" "$APPDIR/AppRun.sh" "$APPDIR/.DirIcon" \
    "$APPDIR/bin/GalaxyBudsClient" \
    "$APPDIR/me.timschneeberger.GalaxyBudsClient.desktop" \
    "$APPDIR/me.timschneeberger.GalaxyBudsClient.png"; do
    if [ ! -e "$f" ]; then
        echo "ERROR: Expected AppDir item missing: $f" >&2
        exit 1
    fi
done

desktop_count=$(find "$APPDIR" -maxdepth 1 -type f -name '*.desktop' | wc -l)
if [ "$desktop_count" -ne 1 ]; then
    echo "ERROR: Expected exactly one top-level .desktop file in $APPDIR (found $desktop_count)." >&2
    exit 1
fi

echo "==> Creating AppImage..."
quick-sharun --make-appimage

# Use the expected output name instead of relying on a wildcard that could
# match more than one AppImage.
APPIMAGE="$OUTPATH/$OUTNAME"
if [ ! -f "$APPIMAGE" ]; then
    echo "ERROR: Expected AppImage was not produced: $APPIMAGE" >&2
    echo "Contents of $OUTPATH:"
    ls -la "$OUTPATH" 2>/dev/null || true
    exit 1
fi

case "${TEST_MODE:-full}" in
    full)
        mkdir -p "$STAGING/test-work"
        echo "==> Smoke testing AppImage with quick-sharun --test..."
        (cd "$STAGING/test-work" && quick-sharun --test "$APPIMAGE")
        ;;
    simple)
        echo "==> Smoke testing AppImage with quick-sharun --simple-test..."
        quick-sharun --simple-test "$APPIMAGE"
        ;;
    none)
        echo "==> Skipping AppImage smoke test (TEST_MODE=none)."
        ;;
    *)
        echo "ERROR: Invalid TEST_MODE '$TEST_MODE' (expected full, simple, or none)." >&2
        exit 1
        ;;
esac

echo "==> AppImage ready: $APPIMAGE"
ls -lh "$APPIMAGE"
sha256sum "$APPIMAGE"
