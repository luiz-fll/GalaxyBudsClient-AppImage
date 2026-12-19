# GalaxyBudsClient AppImage

This directory contains the recipe for building an x86_64 AppImage of
GalaxyBudsClient with
[`pkgforge-dev/Anylinux-AppImages`](https://github.com/pkgforge-dev/Anylinux-AppImages)
(`quick-sharun`).

## Build

AppImages must be built and deployed on Arch Linux. On a non-Arch host, do the
build inside the pkgforge Arch Linux container via Podman. Run from the
repository root:

```sh
podman run --rm -it \
  -v "$PWD":/src:Z \
  -w /src \
  ghcr.io/pkgforge-dev/archlinux:latest bash

sh meta/appimage/get-dependencies.sh
sh meta/appimage/make-appimage.sh
```

If the SELinux-labeled bind mount fails, replace `:Z` with
`--security-opt label=disable`.

`get-dependencies.sh` installs the required Arch packages, bootstraps pinned
`quick-sharun`/`get-debloated-pkgs` helpers into `/usr/local/bin` when they are
not already provided, and installs pkgforge's debloated Mesa packages (Arch's
stock Mesa would pull in a large `libgallium` dependency on `libLLVM`).
`make-appimage.sh` restores and publishes the self-contained single-file
`net11.0` `linux-x64` binary, installs it to `/usr/bin/GalaxyBudsClient`,
deploys the AppDir with `quick-sharun` (explicitly passing OpenSSL 3 because
.NET loads it lazily), builds the AppImage, and runs a smoke test. The smoke
test runs under Xvfb and needs at least one installed font in the container
(`ttf-dejavu` is installed by `get-dependencies.sh`); fonts are not bundled
into the AppImage.

Do not copy libraries into the AppDir manually, and do not strip or patch the
.NET single-file binary yourself. If app-specific libraries are missing, pass
their Arch paths as additional arguments to `quick-sharun` in
`make-appimage.sh`.

### Outputs

- `meta/appimage/AppDir/` — staged AppDir (ignored by Git)
- `meta/appimage/dist/GalaxyBudsClient-<version>-anylinux-x86_64.AppImage` —
  built AppImage (ignored by Git)

`VERSION` is read from `GalaxyBudsClient/Application.props` and can be
overridden in the environment.

Additional environment options:

- `UPINFO` — update information for release/zsync builds. If unset (and
  `GITHUB_REPOSITORY` is unset), `quick-sharun` warns but still builds.
- `TEST_MODE=full|simple|none` — smoke test performed after building
  (default: `full`). Use `simple` if the container environment cannot keep the
  GUI alive for the full Xvfb test (for example, due to missing Bluetooth or
  session services); `none` skips the test.

## Testing on the host

No legacy `libfuse2` package is required: `pkgforge-dev/appimagetool` uses
`uruntime`, which supports FUSE mounting and automatic extraction fallback.
Still test a normal launch first:

```sh
chmod +x meta/appimage/dist/*.AppImage
./meta/appimage/dist/GalaxyBudsClient-*.AppImage
```

If normal launch fails with a mount/runtime error, try:

```sh
APPIMAGE_EXTRACT_AND_RUN=1 ./meta/appimage/dist/GalaxyBudsClient-*.AppImage
# or
./meta/appimage/dist/GalaxyBudsClient-*.AppImage --appimage-extract-and-run
```

Application logs are written to
`~/.local/share/GalaxyBudsClient/application.log` (the previous log is
`application-prev.log`).

### Flatpak conflict

Do not run the Flatpak version and the AppImage at the same time. Both use the
session D-Bus single-instance name `me.timschneeberger.GalaxyBudsClient` and
compete for the same earbud Bluetooth connection, tray icon, and hotkeys. Quit
any running Flatpak instance before testing:

```sh
flatpak ps
flatpak kill me.timschneeberger.GalaxyBudsClient   # only if running
```

The AppImage stores its settings in `~/.local/share/GalaxyBudsClient`, separate
from the Flatpak's sandboxed data directory. Autostart is also separate: the
AppImage writes `~/.config/autostart/galaxybudsclient.desktop`, while the
Flatpak uses the Background portal.

### Metadata

- Desktop entry: `me.timschneeberger.GalaxyBudsClient.desktop`
- Icon: `me.timschneeberger.GalaxyBudsClient.png` (256×256; kept small so the
  optional DwarFS metadata sidecar fits its fixed 128 KiB slot)

Validate the desktop entry with:

```sh
desktop-file-validate meta/appimage/me.timschneeberger.GalaxyBudsClient.desktop
```
