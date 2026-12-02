#! /bin/bash
#
# Fetch a source archive listed in configs/sources.txt.
#
# Usage: get_source.sh <expected-filename>
#
# sources.txt format: <expected-filename>|<url1>|<url2>|...
#   - URLs are tried in order; the first one that yields a real archive
#     (verified via magic bytes) is kept as $DOWNLOADS/<filename>.
#   - Files already present in $DOWNLOADS are used as-is (this is how
#     the vendored tarballs committed to the repository are picked up).
#
# Special case: libjpeg-6b.tar.gz is repacked from the pristine
# jpegsrc.v6b tarball, because its 1998 config.guess does not work
# unmodified on modern hosts.
#
# Environment (from get_cross_env.sh): $DOWNLOADS, $CONFIGS

# get_source.sh inherits the cross environment, whose PATH starts with
# $ARM_APPROOT/bin. Once the `curl` package itself has been built and
# installed into the ARM sysroot, an unsqualified `curl` would resolve
# to that ARM binary and fail with "cannot execute binary file: Exec
# format error". This script only ever needs host tools, so pin a
# clean, host-only PATH for everything below.
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

set -u

target="${1:-}"

if [ -z "$target" ]; then
        echo "Usage: $0 <expected-filename>"
        exit 1
fi

mkdir -p "$DOWNLOADS"

# Vendored / already downloaded?
if [ -f "$DOWNLOADS/$target" ]; then
        exit 0
fi

echo "Searching how to get $target ..."

entry=$(awk -F'|' -v t="$target" '$1 == t {print; exit}' "$CONFIGS/sources.txt" 2>/dev/null)
if [ -z "$entry" ]; then
        echo "ERROR: no entry for '$target' in $CONFIGS/sources.txt"
        exit 1
fi

name=$(printf '%s\n' "$entry" | cut -d'|' -f1)
urls=$(printf '%s\n' "$entry" | cut -d'|' -f2- | tr '|' ' ')

if [ "$name" != "$target" ]; then
        echo "ERROR: sources.txt entry mismatch for $target"
        exit 1
fi

# Verify the first bytes of a downloaded file look like a real archive
# (old mirrors love to serve HTML error pages with HTTP 200).
verify_magic() {
        local f="$1"
        local sig
        sig=$(head -c 6 "$f" | od -An -tx1 | tr -d ' \n')
        case "$sig" in
                1f8b*)         return 0 ;;  # gzip  (.tar.gz / .tgz)
                425a68*)       return 0 ;;  # bzip2 (.tar.bz2)
                504b*)         return 0 ;;  # zip   (.zip)
                fd377a585a00*) return 0 ;;  # xz    (.tar.xz)
                *)             return 1 ;;
        esac
}

# fetch <output-file> <url>... : download with fallbacks
fetch() {
        local out="$1"; shift
        local url tmp="$out.part"
        for url in "$@"; do
                echo "Trying $url"
                rm -f "$tmp"
                if curl -fL --retry 3 --retry-delay 3 --connect-timeout 30 \
                         --max-time 3600 -o "$tmp" "$url"; then
                        if verify_magic "$tmp"; then
                                mv "$tmp" "$out"
                                echo "Saved $(pwd)/$out"
                                return 0
                        fi
                        echo "WARNING: $url returned non-archive data (bad magic bytes)"
                else
                        echo "WARNING: download failed from $url"
                fi
                rm -f "$tmp"
        done
        return 1
}

cd "$DOWNLOADS" || exit 1

if [ "$urls" = "SPECIAL" ]; then
        case "$target" in
                libjpeg-6b.tar.gz)
                        # libjpeg v6b ships a 1998 config.guess that cannot handle
                        # modern hosts; patch it and repack as libjpeg-6b.tar.gz.
                        fetch jpegsrc.v6b.tar.gz \
                                https://downloads.sourceforge.net/project/libjpeg/libjpeg/6b/jpegsrc.v6b.tar.gz \
                                https://www.ijg.org/files/jpegsrc.v6b.tar.gz \
                                || exit 1
                        rm -Rf jpeg-6b libjpeg-6b
                        tar -zxf jpegsrc.v6b.tar.gz \
                                && sed -i 's/${CC-cc}/gcc/g' jpeg-6b/config.guess \
                                && mv jpeg-6b libjpeg-6b \
                                && tar -czf libjpeg-6b.tar.gz libjpeg-6b \
                                || exit 1
                        rm -Rf libjpeg-6b
                        exit 0
                        ;;
                *)
                        echo "ERROR: no special recipe for $target"
                        exit 1
                        ;;
        esac
fi

# shellcheck disable=SC2086 # URLs are space-separated by design
if fetch "$target" $urls; then
        exit 0
fi

echo "ERROR: could not download $target"
exit 1
