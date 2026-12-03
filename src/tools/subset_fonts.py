#!/usr/bin/env python3
"""subset_fonts.py - generate the X11 core font set for the OpenTom dist.

Usage:
    subset_fonts.py <output-dir> <font-misc-misc.tar.bz2> <font-cursor-misc.tar.bz2>

Reads the ISO10646-1 BDF sources shipped in the upstream X11 font
packages (font-misc-misc, font-cursor-misc) and writes a classic
"misc" font directory:

  - ISO8859-1 subsets (0x20-0xFF) of the usual fixed sizes
  - ISO10646-1 subsets (0x20-0x2FF) of the common sizes (FLTK's
    core-font path prefers iso10646-1 encoding)
  - the cursor font, unmodified

all gzip-compressed (libXfont reads .bdf.gz when built with zlib).

The generated fonts.dir also advertises helvetica/courier/times
family names pointing at the fixed fonts, so FLTK's built-in XLFD
patterns ("-*-helvetica-medium-r-normal--*" ...) resolve to real
fonts, and a fonts.alias provides the classic names (fixed, 6x13,
helvetica, ...).

Only the Python standard library is used.
"""

import gzip
import os
import re
import sys
import tarfile

PLAIN = ["5x7", "5x8", "6x9", "6x10", "6x12", "6x13", "6x13B", "6x13O",
         "7x13", "7x13B", "7x13O", "8x13", "8x13B", "8x13O",
         "9x15", "9x15B", "10x20"]
UTF = ["6x12", "6x13", "6x13B", "6x13O", "7x13", "7x13B", "7x13O", "9x15"]

# extra family rows for fonts.dir: (file, family, weight, slant, px, width)
EXTRA_FAMILIES = [
    ("6x13.bdf.gz", "helvetica", "medium", "r", 13, 60),
    ("6x13B.bdf.gz", "helvetica", "bold", "r", 13, 60),
    ("6x13O.bdf.gz", "helvetica", "medium", "o", 13, 60),
    ("9x15.bdf.gz", "helvetica", "medium", "r", 15, 90),
    ("6x13.bdf.gz", "courier", "medium", "r", 13, 60),
    ("6x13B.bdf.gz", "courier", "bold", "r", 13, 60),
    ("6x13O.bdf.gz", "courier", "medium", "o", 13, 60),
    ("6x13.bdf.gz", "times", "medium", "r", 13, 60),
    ("6x13B.bdf.gz", "times", "bold", "r", 13, 60),
    ("6x13O.bdf.gz", "times", "medium", "i", 13, 60),
    ("6x13u.bdf.gz", "helvetica", "medium", "r", 13, 60),
    ("6x13Bu.bdf.gz", "helvetica", "bold", "r", 13, 60),
    ("6x13Ou.bdf.gz", "helvetica", "medium", "o", 13, 60),
    ("9x15u.bdf.gz", "helvetica", "medium", "r", 15, 90),
    ("6x13u.bdf.gz", "courier", "medium", "r", 13, 60),
    ("6x13Bu.bdf.gz", "courier", "bold", "r", 13, 60),
    ("6x13u.bdf.gz", "times", "medium", "r", 13, 60),
    ("6x13Bu.bdf.gz", "times", "bold", "r", 13, 60),
]

FONTS_ALIAS = """fixed        -misc-fixed-medium-r-semicondensed--13-120-75-75-c-60-iso8859-1
variable     -adobe-helvetica-bold-r-normal--13-120-75-75-p-60-iso8859-1
helvetica    -adobe-helvetica-medium-r-normal--13-120-75-75-p-60-iso8859-1
courier      -adobe-courier-medium-r-normal--13-120-75-75-p-60-iso8859-1
times        -adobe-times-medium-r-normal--13-120-75-75-p-60-iso8859-1
5x7          -misc-fixed-medium-r-normal--7-70-75-75-c-50-iso8859-1
5x8          -misc-fixed-medium-r-normal--8-80-75-75-c-50-iso8859-1
6x9          -misc-fixed-medium-r-normal--9-90-75-75-c-60-iso8859-1
6x10         -misc-fixed-medium-r-normal--10-100-75-75-c-60-iso8859-1
6x12         -misc-fixed-medium-r-semicondensed--12-110-75-75-c-60-iso8859-1
6x13         -misc-fixed-medium-r-semicondensed--13-120-75-75-c-60-iso8859-1
6x13bold     -misc-fixed-bold-r-semicondensed--13-120-75-75-c-60-iso8859-1
7x13         -misc-fixed-medium-r-normal--13-120-75-75-c-70-iso8859-1
7x13bold     -misc-fixed-bold-r-normal--13-120-75-75-c-70-iso8859-1
8x13         -misc-fixed-medium-r-normal--13-120-75-75-c-80-iso8859-1
8x13bold     -misc-fixed-bold-r-normal--13-120-75-75-c-80-iso8859-1
9x15         -misc-fixed-medium-r-normal--15-140-75-75-c-90-iso8859-1
9x15bold     -misc-fixed-bold-r-normal--15-140-75-75-c-90-iso8859-1
10x20        -misc-fixed-medium-r-normal--20-200-75-75-c-100-iso8859-1
cursor       cursor
"""


def parse_bdf(text):
    """Split BDF text into (header_lines, [glyph_block_lines])."""
    lines = text.splitlines(True)
    header, glyphs = [], []
    cur = []
    in_glyphs = False
    for ln in lines:
        if not in_glyphs:
            header.append(ln)
            if ln.startswith("CHARS "):
                in_glyphs = True
        else:
            if ln.startswith("STARTCHAR"):
                if cur:
                    glyphs.append(cur)
                cur = [ln]
            elif ln.startswith("ENDFONT"):
                if cur:
                    glyphs.append(cur)
                    cur = []
            else:
                cur.append(ln)
    if cur:
        glyphs.append(cur)
    return header, glyphs


def glyph_encoding(block):
    for ln in block:
        if ln.startswith("ENCODING"):
            m = re.match(r"ENCODING\s+(-?\d+)", ln)
            if m:
                return int(m.group(1))
    return None


def build_subset(header, glyphs, lo, hi, latin1=False, xlfd_override=None):
    keep = [g for g in glyphs
            if (lambda e: e is not None and lo <= e <= hi)(glyph_encoding(g))]
    out = []
    xlfd = None
    for ln in header:
        if ln.startswith("CHARS "):
            ln = "CHARS %d\n" % len(keep)
        elif ln.startswith("FONT "):
            xlfd = ln[5:].strip()
            if latin1:
                xlfd = xlfd.replace("ISO10646-1", "ISO8859-1")
                ln = "FONT %s\n" % xlfd
        elif latin1 and ln.strip().startswith("CHARSET_REGISTRY"):
            ln = 'CHARSET_REGISTRY "ISO8859"\n'
        elif latin1 and ln.strip().startswith("CHARSET_ENCODING"):
            ln = 'CHARSET_ENCODING "1"\n'
        elif latin1 and ln.strip().startswith("DEFAULT_CHAR"):
            ln = "DEFAULT_CHAR 32\n"
        out.append(ln)
    for g in keep:
        out.extend(g)
    out.append("ENDFONT\n")
    return "".join(out), len(keep), xlfd


def tar_read(tar, name):
    f = tar.extractfile(name)
    return f.read().decode("latin-1")


def main():
    if len(sys.argv) != 4:
        print(__doc__)
        return 1
    outdir, misc_tgz, cursor_tgz = sys.argv[1:4]
    os.makedirs(outdir, exist_ok=True)

    entries = []  # (filename, xlfd) rows for fonts.dir

    with tarfile.open(misc_tgz, "r:*") as tar:
        names = tar.getnames()
        for name in PLAIN:
            path = next((n for n in names if n.endswith("/%s.bdf" % name)), None)
            if not path:
                print("warning: %s.bdf not found in tarball" % name)
                continue
            header, glyphs = parse_bdf(tar_read(tar, path))
            body, n, xlfd = build_subset(header, glyphs, 0x20, 0xFF, latin1=True)
            fname = name + ".bdf.gz"
            with gzip.open(os.path.join(outdir, fname), "wt",
                           encoding="latin-1") as f:
                f.write(body)
            entries.append((fname, xlfd))
            print("%-14s %3d glyphs  %s" % (fname, n, xlfd))

        for name in UTF:
            path = next((n for n in names if n.endswith("/%s.bdf" % name)), None)
            if not path:
                continue
            header, glyphs = parse_bdf(tar_read(tar, path))
            body, n, xlfd = build_subset(header, glyphs, 0x20, 0x2FF)
            fname = name + "u.bdf.gz"
            with gzip.open(os.path.join(outdir, fname), "wt",
                           encoding="latin-1") as f:
                f.write(body)
            entries.append((fname, xlfd))
            print("%-14s %3d glyphs  %s" % (fname, n, xlfd))

    with tarfile.open(cursor_tgz, "r:*") as tar:
        names = tar.getnames()
        path = next((n for n in names if n.endswith("/cursor.bdf")), None)
        if path is None:
            print("error: cursor.bdf not found in %s" % cursor_tgz)
            return 1
        with gzip.open(os.path.join(outdir, "cursor.bdf.gz"), "wt",
                       encoding="latin-1") as f:
            f.write(tar_read(tar, path))
        entries.append(("cursor.bdf.gz", "cursor"))

    for fname, family, weight, slant, px, aw in EXTRA_FAMILIES:
        enc = "ISO10646-1" if fname.endswith("u.bdf.gz") else "ISO8859-1"
        xlfd = "-adobe-%s-%s-%s-normal--%d-120-75-75-P-%d-%s" % (
            family, weight, slant, px, aw, enc)
        entries.append((fname, xlfd))

    with open(os.path.join(outdir, "fonts.dir"), "w") as f:
        f.write("%d\n" % len(entries))
        for fname, xlfd in entries:
            f.write("%s %s\n" % (fname, xlfd))

    with open(os.path.join(outdir, "fonts.alias"), "w") as f:
        f.write(FONTS_ALIAS)

    print("wrote %d fonts.dir entries to %s" % (len(entries), outdir))
    return 0


if __name__ == "__main__":
    sys.exit(main())
