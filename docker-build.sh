#!/usr/bin/env bash
#
# Build OpenTom inside the Docker builder image.
#
# Usage:
#   ./docker-build.sh              # default target: base
#   ./docker-build.sh base         # full build (kernel, busybox, libs, apps)
#   ./docker-build.sh ttsystem     # just rebuild the boot image
#   ./docker-build.sh clean_all    # clean the whole build tree
#
# Environment:
#   OPENTOM_IMAGE   builder image name     (default: opentom-builder)
#   JOBS            make parallelism       (default: -j$(nproc))
#
# After a successful run:
#   build/ttsystem   boot image        -> copy to the root of the TomTom storage
#   opentom_dist/    application tree  -> copy to <storage>/opentom

set -euo pipefail

cd "$(dirname "$0")"

TARGET="${1:-base}"
IMAGE="${OPENTOM_IMAGE:-opentom-builder}"
JOBS="${JOBS:--j$(nproc)}"

echo "==> Building builder image '$IMAGE'..."
docker build -t "$IMAGE" .

echo "==> Building OpenTom target '$TARGET' (JOBS=$JOBS)..."
# `linux32` makes uname() report an i686 machine: some ancient
# configure scripts (libjpeg-6b, glib-1.2) reject x86_64 hosts.
# Package build output is redirected into logs/ by the Makefile, so
# on failure we print the tail of every log touched during this run
# (the volume makes logs/ visible here after the container exits).
BUILD_START=$(mktemp)
touch "$BUILD_START"
BUILD_RC=0
docker run --rm -t \
	--env "MAKE_TARGET=$TARGET" \
	--env "JOBS=$JOBS" \
	--volume "$PWD:/work" \
	--workdir /work \
	"$IMAGE" \
	linux32 bash -c 'source get_cross_env.sh && make "$MAKE_TARGET"' || BUILD_RC=$?

if [ "$BUILD_RC" -ne 0 ]; then
        echo
        echo "==> Build FAILED (exit $BUILD_RC). Last 40 lines of every log touched this run:"
        for log in $(find logs -name '*.log' -newer "$BUILD_START" 2>/dev/null | sort); do
                echo "---------------- $log ----------------"
                tail -n 40 "$log"
        done
        echo "==> (full logs stay in logs/ in the repo tree)"
        exit "$BUILD_RC"
fi
rm -f "$BUILD_START"

echo
echo "==> Done. Artifacts:"
ls -l build/ttsystem 2>/dev/null || true
echo "    opentom_dist/  (application tree)"
