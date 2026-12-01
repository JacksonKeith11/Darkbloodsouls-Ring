#!/usr/bin/env python3
"""Install Godot's Windows export templates without downloading the whole 1.3 GB archive.

    python3 tools/fetch-templates.py [VERSION]        (default 4.7.2)

The .tpz is a zip, so this reads its directory and only the files it needs over HTTP range
requests: version.txt and the Windows release and debug templates (about 200 MB together).
They go to ~/.local/share/godot/export_templates/<VERSION>.stable/, where Godot looks.
Used by .github/workflows/release.yml and for local builds (see docs/release.md).
"""
import io
import os
import sys
import time
import urllib.request
import zipfile

VERSION = sys.argv[1] if len(sys.argv) > 1 else "4.7.2"
URL = (f"https://github.com/godotengine/godot/releases/download/{VERSION}-stable/"
       f"Godot_v{VERSION}-stable_export_templates.tpz")
OUT = os.path.expanduser(f"~/.local/share/godot/export_templates/{VERSION}.stable")
WANT = ["templates/version.txt", "templates/windows_release_x86_64.exe", "templates/windows_debug_x86_64.exe"]


def _open(req: urllib.request.Request):
    for attempt in range(5):
        try:
            return urllib.request.urlopen(req, timeout=60)
        except OSError as e:
            if attempt == 4:
                raise
            print(f"  retrying after {e}", file=sys.stderr)
            time.sleep(2 ** attempt)


class HttpFile(io.RawIOBase):
    """A read-only, seekable file over HTTP range requests."""

    def __init__(self, url: str):
        r = _open(urllib.request.Request(url, method="HEAD"))
        self.url = r.url  # after GitHub's redirect to its download host
        self.size = int(r.headers["Content-Length"])
        self.pos = 0

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self.pos

    def seek(self, offset: int, whence: int = 0) -> int:
        self.pos = [offset, self.pos + offset, self.size + offset][whence]
        return self.pos

    def readinto(self, b) -> int:
        if self.pos >= self.size or len(b) == 0:
            return 0
        end = min(self.pos + len(b), self.size) - 1
        data = _open(urllib.request.Request(self.url, headers={"Range": f"bytes={self.pos}-{end}"})).read()
        b[:len(data)] = data
        self.pos += len(data)
        return len(data)


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    print(f"reading {URL}")
    z = zipfile.ZipFile(io.BufferedReader(HttpFile(URL), buffer_size=8 << 20))
    for name in WANT:
        dst = os.path.join(OUT, os.path.basename(name))
        info = z.getinfo(name)
        if os.path.exists(dst) and os.path.getsize(dst) == info.file_size:
            print(f"have {dst}")
            continue
        with z.open(info) as src, open(dst + ".part", "wb") as f:
            while chunk := src.read(8 << 20):
                f.write(chunk)
        os.replace(dst + ".part", dst)
        print(f"got {dst} ({info.file_size // (1 << 20)} MB)")
    found = open(os.path.join(OUT, "version.txt")).read().strip()
    if found != f"{VERSION}.stable":
        sys.exit(f"version.txt says {found!r}, expected {VERSION}.stable")


if __name__ == "__main__":
    main()
