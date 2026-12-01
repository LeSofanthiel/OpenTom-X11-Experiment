# OpenTom (Working-2026)

**OpenTom** is a tiny, open source Linux distribution for TomTom™ devices,
originally created by [Clément Gerardin](http://opentom.free.fr), later revived by
[george-hopkins](https://github.com/george-hopkins/opentom) and
[micky-it](https://github.com/micky-it/Working-2021-OpenTom), and now modernised
to build reproducibly with **Docker** and **GitHub Actions**.

Tested device: **TomTom XL IQ Routes**. This fork keeps only the **base
distribution** (kernel + busybox + Nano-X/FLTK stack + core applications); the
old "extras" packages (games, espeak, navit, ...) have been removed from the
build system.

[![Build OpenTom](https://github.com/LeSofanthiel/Working-2026-OpenTom/actions/workflows/build.yml/badge.svg)](https://github.com/LeSofanthiel/Working-2026-OpenTom/actions/workflows/build.yml)

## Requirements

- **Docker** — that's it. All build dependencies (including the 32-bit runtime
  needed by the 2006-era TomTom cross toolchain) live inside the container.

## Building with Docker (recommended)

```sh
./docker-build.sh
```

This builds the builder image, then runs the full base build
(`make base`) inside the container. A full build takes roughly 30-60 minutes
and produces:

- `build/ttsystem` — the boot image (kernel + initramfs)
- `opentom_dist/` — the application tree that goes on the storage card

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

Docker is strongly recommended, but the classic native build still works on a
Debian/Ubuntu-like host:

- `sudo dpkg --add-architecture i386` and install:
  `build-essential gawk m4 bison flex gettext autoconf automake autotools-dev
  libtool pkg-config curl patch cpio bzip2 chrpath imagemagick fluid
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

1. Copy `build/ttsystem` to the root folder of the GPS storage.
2. Copy the contents of `opentom_dist/` to a (new) folder called `opentom` on
   the storage.
3. Unplug, reboot the device — OpenTom should start instead of the original
   firmware.

### On the TomTom side

- The IP the GPS uses is usually `192.168.1.10` (if it does not work, try
  `192.168.1.200`).
- When the device boots with OpenTom you can log in over Telnet as `root` via
  USB (Linux hosts give the best compatibility).
- Use the built-in FTP server to update files.
- `strace` and `gdb` are available for debugging.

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

## Source tarballs and mirrors

All upstream archives are listed in `configs/sources.txt`, one line per file:

```
<expected-filename>|<url1>|<url2>|...
```

`src/tools/get_source.sh` tries the URLs in order and keeps the first
download that passes an archive magic-byte check (so an HTML error page with
HTTP 200 is rejected instead of poisoning the build). Many 2001-2011 URLs are
dead in 2026; working mirrors (Debian archive, GNOME, SourceForge, Savannah
mirrors, Fedora archive, archive.org) are already wired in, and the three
tarballs whose original FTP host vanished (`microwin_9ffcd17.tgz`,
`nxlib_7adaf0e.tgz`, `expat-2.1.0.tar.gz`) are vendored in `Downloads/`.

If a URL rots in the future, just add another mirror to the end of the
corresponding line — the build picks it up automatically.

## What changed vs. Working-2021

- **Docker build environment** (`Dockerfile`) with every host dependency,
  including i386 multiarch runtime for the prebuilt gcc-3.3.4 toolchain.
- **GitHub Actions CI** replacing the retired CircleCI 1.0 config
  (`circle.yml`), with artifact upload and tag-triggered releases.
- **`docker-build.sh`** wrapper: builds the image, runs the build under
  `linux32`, passes through `JOBS`.
- **`configs/sources.txt`** rewritten as a manifest with mirror fallbacks;
  **`get_source.sh`** now verifies downloads with magic bytes.
- **Extras stripped**: games, espeak/portaudio, navit, ctorrent, libzip,
  openssl, gtk/gdb recipes removed from both Makefiles (the vendored
  `applications/src` apps are untouched).
- `JOBS` now defaults to the number of CPU cores instead of hard-coded `-j6`.

## Support

- Original project documentation lives in `docs/`.
- Check [opentom.free.fr](http://opentom.free.fr), the
  [original repository](https://github.com/george-hopkins/opentom) and
  [micky-it's Working-2021](https://github.com/micky-it/Working-2021-OpenTom)
  for history and patches.

## License

See `opentom-license.txt`.
