#!/usr/bin/env python3
# Exercise xdvdfs_extract.py against a synthetic disc image, no game data.
# Run: python3 -I scripts/test-xdvdfs_extract.py
import hashlib
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "xdvdfs_extract.py")
SECTOR = 2048
MAGIC = b"MICROSOFT*XBOX*MEDIA"


def entry(sector, length, attr, name, left=0, right=0, pad_to=0):
    # Directory tables are binary trees: the next entry is reached through a
    # left/right pointer (an offset in 4-byte units), not sequentially.
    raw = name.encode("ascii")
    out = left.to_bytes(2, "little") + right.to_bytes(2, "little") \
        + sector.to_bytes(4, "little") + length.to_bytes(4, "little") \
        + bytes([attr, len(raw)]) + raw
    if pad_to:
        out += b"\0" * (pad_to - len(out))
    return out


def build_image(path):
    # Volume descriptor at 0x10000 (sector 128), so the image needs 132 sectors.
    img = bytearray(132 * SECTOR)
    header = bytearray(SECTOR)
    header[:len(MAGIC)] = MAGIC
    header[SECTOR - len(MAGIC):] = MAGIC
    header[20:24] = (1).to_bytes(4, "little")   # root sector
    header[24:28] = (64).to_bytes(4, "little")  # root table length
    img[0x10000:0x10000 + SECTOR] = header
    # Root table at sector 1: a.bin (sector 2) and sub/ (sector 3).
    # The first entry is padded to 20 bytes so the second sits at left*4.
    root = entry(2, 5, 0, "a.bin", left=5, pad_to=20) + entry(3, 32, 0x10, "sub")
    img[SECTOR:SECTOR + len(root)] = root
    # sub/ table at sector 3: b.bin (sector 4).
    sub = entry(4, 6, 0, "b.bin")
    img[3 * SECTOR:3 * SECTOR + len(sub)] = sub
    img[2 * SECTOR:2 * SECTOR + 5] = b"hello"
    img[4 * SECTOR:4 * SECTOR + 6] = b"world!"
    with open(path, "wb") as f:
        f.write(img)


def manifest(path, a_sha=None, a_size=5, b_sha=None, b_size=6):
    a_sha = a_sha or hashlib.sha256(b"hello").hexdigest()
    b_sha = b_sha or hashlib.sha256(b"world!").hexdigest()
    with open(path, "w", encoding="utf-8") as f:
        f.write("manifest_version\t1\n")
        f.write("%s\t%d\ta.bin\n" % (a_sha, a_size))
        f.write("%s\t%d\tsub/b.bin\n" % (b_sha, b_size))


def run(*args):
    return subprocess.run([sys.executable, "-I", SCRIPT, *args],
                          capture_output=True, text=True)


def main():
    fails = []

    def check(name, cond):
        print(("ok   " if cond else "FAIL ") + name)
        if not cond:
            fails.append(name)

    with tempfile.TemporaryDirectory() as work:
        iso = os.path.join(work, "game.iso")
        build_image(iso)

        r = run("list", iso)
        check("list exits 0", r.returncode == 0)
        check("list shows a.bin", "5\ta.bin" in r.stdout)
        check("list shows sub/b.bin", "6\tsub/b.bin" in r.stdout)

        dest = os.path.join(work, "out")
        r = run("extract", iso, dest)
        check("extract exits 0", r.returncode == 0)
        check("extract wrote a.bin", open(os.path.join(dest, "a.bin"), "rb").read() == b"hello")
        check("extract wrote sub/b.bin", open(os.path.join(dest, "sub", "b.bin"), "rb").read() == b"world!")

        man = os.path.join(work, "manifest.tsv")
        manifest(man)
        r = run("check", dest, man)
        check("check exits 0 on a good tree", r.returncode == 0)
        with open(os.path.join(dest, "a.bin"), "ab") as f:
            f.write(b"!")
        r = run("check", dest, man)
        check("check exits 3 on wrong size", r.returncode == 3)
        os.remove(os.path.join(dest, "a.bin"))
        with open(os.path.join(dest, "a.bin"), "wb") as f:
            f.write(b"HELLO")
        r = run("check", dest, man)
        check("check exits 3 on wrong hash", r.returncode == 3)
        with open(os.path.join(dest, "a.bin"), "wb") as f:
            f.write(b"hello")
        with open(os.path.join(dest, "extra.bin"), "wb") as f:
            f.write(b"x")
        r = run("check", dest, man)
        check("check exits 3 on extra file", r.returncode == 3)
        os.remove(os.path.join(dest, "extra.bin"))

        # Resume: a second extract with a manifest skips present files.
        r = run("extract", iso, dest, man)
        check("extract with manifest exits 0", r.returncode == 0)
        check("extract reports resume", "already present" in r.stderr)

        # Bad manifests: documented exit codes, no tracebacks.
        bad = os.path.join(work, "bad.tsv")
        with open(bad, "w", encoding="utf-8") as f:
            f.write("manifest_version\t1\n" + "a" * 64 + "\t" + chr(178) + "\ta.bin\n")
        r = run("check", dest, bad)
        check("unicode digit size exits 3", r.returncode == 3 and "Traceback" not in r.stderr)
        with open(bad, "w", encoding="utf-8") as f:
            f.write("manifest_version\t1\n" + "g" * 64 + "\t5\ta.bin\n")
        r = run("check", dest, bad)
        check("non-hex sha exits 3", r.returncode == 3 and "Traceback" not in r.stderr)
        with open(bad, "wb") as f:
            f.write(b"manifest_version\t1\n\xff\xfe\n")
        r = run("check", dest, bad)
        check("invalid UTF-8 manifest exits 2", r.returncode == 2 and "Traceback" not in r.stderr)
        # Manifest hash that does not match the image: extract refuses.
        manifest(man, a_sha="0" * 64)
        r = run("extract", iso, os.path.join(work, "out2"), man)
        check("extract hash mismatch exits 3", r.returncode == 3)

    print("FAILURES: %d" % len(fails) if fails else "all checks passed")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
