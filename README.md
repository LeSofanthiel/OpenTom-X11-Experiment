# OpenTom

OpenTom is a small open source Linux distribution for TomTom(TM) devices. This fork aims to modernise aspects of the build system and allow for building OpenTom on more modern devices. This fork only keeps the core applications. The extras packages have been removed.

This fork replaces the NanoWindows (Microwindows/nano-X + nxlib) graphics stack with a real X11 stack:

- **X server**: KDrive `Xfbdev` from xorg-server 1.3.0.0 (2007-era, cross-compiled with the original TomTom gcc-3.3.4 toolchain), drawing directly on `/dev/fb` -- no kernel VT required (the Barcelona kernel has `CONFIG_VT` disabled)
- **Touch input**: the server's built-in tslib driver, so `/etc/pointercal`, `ts_calibrate` on first boot and the `TSLIB_*` environment variables keep working exactly as before
- **Window manager**: JWM 2.3.7 (tray + root menu, replaces `nanowm` + `nxmenu`)
- **Fonts**: classic X11 core bitmap fonts (BDF), subset at build time from the `font-misc-misc`/`font-cursor-misc` tarballs into `opentom_dist/fonts/misc` by `src/tools/subset_fonts.py`
- **Applications**: the FLTK apps (flxplorer, editor, flkill, ...) and the SDL apps (imgv) are built against the real `libX11`/`libXext` instead of the nxlib X11-emulation shim; the Nano-X-native apps (nxmenu, nxterminal, nanobrick, nxtetravex, the pixil keyboard, ...) were removed

This repo was verified working on the TomTom XL IQ Routes on December 1, 2026 (Nano-X stack). The X11/JWM stack in this branch is a work in progress.

[![Build OpenTom](https://github.com/LeSofanthiel/OpenTom-X11-Experiment/actions/workflows/build.yml/badge.svg)](https://github.com/LeSofanthiel/OpenTom-X11-Experiment/actions/workflows/build.yml)

## Building with Docker (recommended)

```sh
./docker-build.sh
```

This builds the builder image, then runs the full base build
(`make base`) inside the container. The build will take ~5 minutes
and produces:

- `build/ttsystem` -- the boot image (kernel + initramfs)
- `opentom_dist/` -- the application tree that goes on the storage card

Other make targets can be passed directly:

```sh
./docker-build.sh ttsystem    # only rebuild the boot image
./docker-build.sh clean_all   # clean the whole build tree
```

Useful environment variables:

| Variable        | Default          | Purpose                              |
| --------------- | ---------------- | ------------------------------------ |
| `OPENTOM_IMAGE` | `opentom-builder`| Name of the builder image            |
| `JOBS`          | `-j$(nproc)`     | Parallelism passed to `make`         |

For an interactive shell inside the build environment (e.g. for `make
menuconfig`):

```sh
docker build -t opentom-builder .
docker run --rm -it -v "$PWD:/work" -w /work opentom-builder linux32 bash
source get_cross_env.sh
```

> The build runs under `linux32` on purpose: a few ancient `configure` scripts
> shipped in the 1998-2006 source tarballs (libjpeg-6b, glib-1.2) reject
> `x86_64` hosts, and `linux32` makes the system report an i686 machine.

## Building without Docker (legacy)

Docker is strongly recommended, but the classic native build should still work on a
Debian (or derivative) host:

- `sudo dpkg --add-architecture i386` and install:
  `build-essential gawk m4 bison flex gettext autoconf automake autotools-dev
  libtool pkg-config curl patch cpio bzip2 chrpath imagemagick fluid
  python3
  libx11-dev x11proto-dev libglib2.0-dev libncurses-dev kmod
  libc6:i386 libstdc++6:i386 zlib1g:i386`
- Run `source get_cross_env.sh && linux32 make`

## Continuous integration

GitHub Actions builds the base distribution on every push and pull request
(`.github/workflows/build.yml`). Each run publishes:

- artifact `opentom-dist` containing `ttsystem` + `opentom_dist.tar.gz`
- a **GitHub release** (same files) whenever you push a version tag:

```sh
git tag v2026.1 && git push origin v2026.1
```

You can also trigger a manual build (with a custom make target) from the
*Actions* tab via *Run workflow*.

## Installing on the TomTom

**Back up the original contents of your GPS storage first.**

1. Backup your old `ttsystem` file
2. Replace `ttsystem` with the OpenTom `ttsystem`
3. Copy the contents of `opentom_dist/` to a (new) folder called `opentom` on
   the storage.
4. Eject the storage device from your computer. OpenTom will then load.

### On the TomTom side

- The IP the GPS uses is usually `192.168.1.10` (if it does not work, try
  `192.168.1.200`).
- When the device boots with OpenTom you can log in over Telnet as `root` via
  USB (Linux hosts work the best).
- Use the built-in FTP server to update files.
- `strace` and `gdb` are available for debugging.
- X server messages go to `/mnt/sdcard/opentom/logs/X.log`, JWM messages to
  `logs/jwm.log`; the startup log is `logs/start.log`.
- If the touchscreen needs recalibrating, delete `opentom/etc/pointercal`
  and reboot: `ts_calibrate` runs before the X server starts.

## The X11 stack

The graphics stack (all cross-built with the 2006 TomTom toolchain):

```
tslib 1.0  -->  Xfbdev (xorg-server 1.3.0.0, kdrive)  -->  /dev/fb (TTGFB)
                      |
                      |-- JWM 2.3.7 (window manager, tray, root menu)
                      |-- FLTK 1.3.2 apps (flxplorer, editor, flkill, ...)
                      `-- SDL 1.2.15 apps (imgv) -- SDL's X11 video backend
```

- The X11 client libraries are the X11R7-era versions (`libX11` 1.0.3,
  `libXext` 1.0.2, `libXrender` 0.9.2, `libXfont` 1.2.7, `libxkbfile` 1.0.4,
  `libfontenc` 1.0.4, `libXau`/`libXdmcp`), which have no xcb dependency.
- `patchs/xorg-server-1.3.0.0_opentom.patch` adapts the kdrive server to
  VT-less kernels and registers the tslib driver as the primary pointer.
- `patchs/libX11-1.0.3_opentom_cross.patch` builds the `makekeys` host
  utility with the host compiler when cross-compiling.
- Fonts: BDF sources from `font-misc-misc`/`font-cursor-misc`, subset to
  ISO8859-1 (+ ISO10646 variants of the common sizes), with a `fonts.dir`
  that also advertises helvetica/courier/times family names so FLTK's
  built-in font patterns resolve.
- `start.sh` supervises `Xfbdev` + `jwm` in a restart loop (like the old
  nano-X loop) and is also where `DISPLAY`, `LD_LIBRARY_PATH` and the
  tslib environment are set.

## Modifying `ttsystem`

- Kernel: open a container shell (see above), `cd kernel && make menuconfig`
- Busybox: `cd build/busybox-1.22.1 && make menuconfig`
- Initramfs: edit files under `initramfs/`, then `touch initramfs/etc/rc`
- Rebuild with `./docker-build.sh ttsystem`

## Adding a new application

- Drop the sources into `src/` (libraries) or `applications/src/` (apps), or
  add an entry to `configs/sources.txt` if it needs to be downloaded.
- Build with `./configure --prefix=$ARM_APPROOT --host=$T_ARCH`.
- Copy the executable into `opentom_dist/bin`.
- Run `make verif_dist` from `$ROOT` to pull in any new shared libraries.
- `make -C applications patch-<my_app_dir_name>` can generate a patch from
  your changes.
- Add it to the JWM root menu (`src/opentom_skel/etc/system.jwmrc`).

## Source tarballs and mirrors

All upstream archives are listed in `configs/sources.txt`, one line per file:

```
<expected-filename>|<url1>|<url2>|...
```

`src/tools/get_source.sh` tries the URLs in order and keeps the first
download that passes an archive magic-byte check (so an HTML error page with
HTTP 200 is rejected instead of poisoning the build). Many 2001-2011 URLs are
dead in 2026; working mirrors (Debian archive, GNOME, SourceForge, Savannah
mirrors, Fedora archive, archive.org, x.org) are already wired in, and the
tarball whose original host vanished (`expat-2.1.0.tar.gz`) is vendored in
`Downloads/`.

The X11 packages come from `www.x.org/releases/individual/...` (x.org keeps
every old release); the Debian archive is the fallback where it carries the
exact version.

If a URL rots in the future, just add another mirror to the end of the
corresponding line -- the build picks it up automatically.

## License

See `opentom-license.txt`
