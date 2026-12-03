#!/usr/bin/env python3
"""Điền tag ID3 còn thiếu cho file nhạc từ tên file.

Nhiều file rip từ YouTube chỉ có tên file, không có tag, nên các trình phát
như Amberol hiển thị "Unknown title". Script này chỉ ghi metadata (title/
artist/album), không đụng đến dữ liệu âm thanh, và bỏ qua file đã có title.

Cách dùng:
    fix-music-tags.py                # quét ~/Music
    fix-music-tags.py file1.mp3 ...  # xử lý file cụ thể
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

MUSIC = Path.home() / "Music"
ALBUM_FALLBACK = "Singles"
AUDIO_EXTS = {".mp3", ".flac", ".m4a", ".ogg", ".opus", ".wav", ".aiff", ".wv"}


def log(msg: str) -> None:
    print(msg, flush=True)
    state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "music-tags"
    state.mkdir(parents=True, exist_ok=True)
    with (state / "log").open("a", encoding="utf-8") as f:
        f.write(msg + "\n")


def has_title(path: Path) -> bool:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format_tags=title",
         "-of", "default=nw=1:nk=1", str(path)],
        capture_output=True, text=True,
    ).stdout.strip()
    return bool(out)


def parse_name(path: Path) -> tuple[str, str]:
    name = path.stem
    # Bỏ các khối [Official Audio], [9vaLkYElidg], (Official Video)...
    name = re.sub(r"\[[^\]]*\]", "", name)
    name = re.sub(r"【[^】]*】", "", name)
    name = name.replace("｜", " - ").replace("|", " - ")
    name = re.sub(r"\s+", " ", name).strip(" -_")
    # "Bài hát - Nghệ sĩ" là kiểu đặt tên phổ biến nhất
    if " - " in name:
        title, artist = name.split(" - ", 1)
        return title.strip(), artist.strip()
    return name, ""


def write_tags(path: Path, title: str, artist: str, album: str) -> bool:
    tmp = Path(tempfile.mkstemp(prefix=".tag-", suffix=path.suffix, dir=path.parent)[1])
    try:
        cmd = [
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
            "-i", str(path), "-map", "0", "-c", "copy", "-map_metadata", "0",
            "-metadata", f"title={title}",
            "-metadata", f"artist={artist}",
            "-metadata", f"album={album}",
            "-id3v2_version", "3",
            str(tmp),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0 or not tmp.exists() or tmp.stat().st_size == 0:
            return False
        shutil.copystat(path, tmp)
        os.replace(tmp, path)
        return True
    finally:
        tmp.unlink(missing_ok=True)


def main(argv: list[str]) -> int:
    if argv:
        files = [Path(a).expanduser() for a in argv]
    else:
        files = sorted(p for p in MUSIC.iterdir() if p.suffix.lower() in AUDIO_EXTS)

    changed = 0
    for path in files:
        if not path.is_file() or path.suffix.lower() not in AUDIO_EXTS:
            continue
        if has_title(path):
            log(f"skip (đã có tag): {path.name}")
            continue
        title, artist = parse_name(path)
        if not title:
            log(f"skip (không đoán được tên): {path.name}")
            continue
        if write_tags(path, title, artist, ALBUM_FALLBACK):
            log(f"tagged: {path.name} -> {title!r} / {artist!r}")
            changed += 1
        else:
            log(f"ERROR: không ghi được tag cho {path.name}")
    log(f"xong, {changed} file được cập nhật")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
