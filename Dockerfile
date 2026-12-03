########################################################################
# OpenTom build environment
#
# Reproducible build container for the TomTom XL (IQ Routes) OpenTom
# distribution. The cross toolchain is the prebuilt 32-bit (i386)
# gcc-3.3.4 / glibc-2.3.2 toolchain from TomTom's GPL drop, so this
# image installs the i386 runtime libraries, and docker-build.sh runs
# the whole build under `linux32` so ancient config.guess scripts
# (libjpeg-6b, glib-1.2, ...) see an i686 host.
#
# Build:  docker build -t opentom-builder .
# Usage:  ./docker-build.sh
########################################################################

FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN set -eux; \
    dpkg --add-architecture i386; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        build-essential \
        gawk m4 bison flex gettext \
        autoconf automake autotools-dev libtool pkg-config \
        curl ca-certificates patch cpio file bzip2 \
        chrpath \
        imagemagick \
        fluid \
        python3 \
        libx11-dev x11proto-dev \
        libglib2.0-dev \
        libncurses-dev \
        kmod \
        libc6:i386 libstdc++6:i386 zlib1g:i386 \
    ; \
    rm -rf /var/lib/apt/lists/*

WORKDIR /work

CMD ["/bin/bash"]
