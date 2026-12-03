#!/usr/bin/env python3
"""downloads-sort — tự phân loại file mới tải về ~/Downloads.

File mới (tải xong) được chuyển vào đúng thư mục XDG:
  audio   -> ~/Music
  image   -> ~/Pictures
  video   -> ~/Videos
  tài liệu-> ~/Documents
  nén     -> ~/Downloads/Archives
Các loại khác (cài đặt, AppImage, file lạ...) giữ nguyên trong ~/Downloads.

Chỉ xử lý file xuất hiện SAU khi service khởi động, nên không đụng vào những
file đang có sẵn. Chờ file ổn định (không đổi kích thước) trước khi chuyển để
không cắt ngang lúc trình duyệt còn đang ghi.

Chạy như systemd user service: downloads-sort.service
"""

import os
import shutil
import sys
import time
import subprocess
from pathlib import Path

HOME = Path.home()
STATE = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state")) / "downloads-sort"
LOG = STATE / "log"
DOWNLOADS = HOME / "Downloads"
TARGETS = {
    "music": HOME / "Music",
    "pictures": HOME / "Pictures",
    "videos": HOME / "Videos",
    "documents": HOME / "Documents",
    "archives": DOWNLOADS / "Archives",
}

TMP_SUFFIXES = (
    ".part", ".partial", ".crdownload", ".download", ".opdownload", ".tmp",
    ".temp", ".aria2", ".!qb", ".bc!", ".filepart",
)

EXT = {
    "music": {
        "mp3", "flac", "wav", "ogg", "oga", "opus", "m4a", "aac", "wma",
        "aiff", "aif", "alac", "mid", "midi", "ape", "wv", "dsf",
    },
    "pictures": {
        "jpg", "jpeg", "png", "gif", "webp", "bmp", "tif", "tiff", "svg",
        "avif", "heic", "heif", "raw", "cr2", "cr3", "nef", "arw", "dng",
        "orf", "rw2", "jxl",
    },
    "videos": {
        "mp4", "mkv", "webm", "avi", "mov", "wmv", "flv", "m4v", "mpg",
        "mpeg", "ts", "m2ts", "3gp", "ogv", "vob",
    },
    "documents": {
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "odt", "ods",
        "odp", "txt", "md", "rtf", "epub", "mobi", "azw3", "csv", "djvu",
        "tex", "log",
    },
    "archives": {
        "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "zst", "tgz", "tbz",
        "txz", "lz", "lzma", "cab", "iso", "deb", "rpm", "apk",
    },
}

MIME_PREFIX = {
    "audio/": "music",
    "image/": "pictures",
    "video/": "videos",
}
MIME_EXACT = {
    "application/pdf": "documents",
    "application/msword": "documents",
    "application/rtf": "documents",
    "application/epub+zip": "documents",
    "application/vnd.oasis.opendocument.text": "documents",
    "application/vnd.oasis.opendocument.spreadsheet": "documents",
    "application/vnd.oasis.opendocument.presentation": "documents",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "documents",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": "documents",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation": "documents",
    "application/zip": "archives",
    "application/x-tar": "archives",
    "application/gzip": "archives",
    "application/x-7z-compressed": "archives",
    "application/vnd.rar": "archives",
    "application/x-rar": "archives",
    "application/x-xz": "archives",
    "application/zstd": "archives",
    "application/x-bzip2": "archives",
}
TEXT_MIME = ("text/",)


def log(msg: str) -> None:
    try:
        STATE.mkdir(parents=True, exist_ok=True)
        with LOG.open("a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")
    except OSError:
        pass


def classify(path: Path) -> str | None:
    suffix = path.suffix.lower().lstrip(".")
    for kind, exts in EXT.items():
        if suffix in exts:
            return kind

    # Không rõ đuôi (hoặc đuôi lạ): hỏi MIME.
    try:
        out = subprocess.run(
            ["file", "--brief", "--mime-type", "--", str(path)],
            capture_output=True, text=True, timeout=10,
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return None
    if not out:
        return None
    if out in MIME_EXACT:
        return MIME_EXACT[out]
    for prefix, kind in MIME_PREFIX.items():
        if out.startswith(prefix):
            return kind
    if out.startswith(TEXT_MIME):
        return "documents"
    return None


def unique_destination(directory: Path, name: str) -> Path:
    dest = directory / name
    if not dest.exists():
        return dest
    stem, dot, ext = name.rpartition(".")
    if not dot:
        stem, ext = name, ""
    i = 1
    while True:
        candidate = directory / (f"{stem} ({i}).{ext}" if ext else f"{stem} ({i})")
        if not candidate.exists():
            return candidate
        i += 1


def sort_file(path: Path) -> None:
    kind = classify(path)
    if kind is None:
        log(f"skip (unknown type): {path.name}")
        return
    target_dir = TARGETS[kind]
    if not target_dir.exists():
        log(f"skip (missing target {target_dir}): {path.name}")
        return
    if path.parent == target_dir:
        return
    dest = unique_destination(target_dir, path.name)
    try:
        shutil.move(str(path), str(dest))
        log(f"{kind}: {path.name} -> {dest}")
    except OSError as exc:
        log(f"ERROR moving {path.name}: {exc}")


def is_candidate(path: Path) -> bool:
    if path.is_symlink() or not path.is_file():
        return False
    name = path.name
    if name.startswith("."):
        return False
    if name.lower().endswith(TMP_SUFFIXES):
        return False
    return True


def main() -> int:
    STATE.mkdir(parents=True, exist_ok=True)
    if not DOWNLOADS.is_dir():
        log("Downloads không tồn tại, thoát")
        return 1

    # Watermark: chỉ quan tâm file được tạo/sửa sau thời điểm service chạy.
    since = time.time()
    log(f"start, watching {DOWNLOADS}")

    # (path -> (size, last_change_ts)) để chờ file ghi xong.
    pending: dict[Path, tuple[int, float]] = {}
    # File đã xử lý (kể cả loại không xác định) để không log lại mỗi vòng.
    handled: dict[Path, tuple[int, float]] = {}

    while True:
        now = time.time()
        try:
            entries = [p for p in DOWNLOADS.iterdir() if is_candidate(p)]
        except OSError:
            entries = []

        seen = set()
        for path in entries:
            seen.add(path)
            try:
                st = path.stat()
            except OSError:
                pending.pop(path, None)
                continue
            if st.st_mtime < since - 1 or st.st_size == 0:
                pending.pop(path, None)
                continue
            stamp = (st.st_size, st.st_mtime)
            if handled.get(path) == stamp:
                continue
            prev = pending.get(path)
            if prev is None or prev[0] != st.st_size:
                pending[path] = (st.st_size, now)
            else:
                size, changed = prev
                # Ổn định >= 3 giây thì coi như tải xong.
                if now - changed >= 3.0:
                    pending.pop(path, None)
                    if path.exists():
                        sort_file(path)
                        handled[path] = stamp

        for gone in list(pending):
            if gone not in seen:
                pending.pop(gone, None)
        for gone in list(handled):
            if not gone.exists():
                handled.pop(gone, None)

        time.sleep(1.5)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
