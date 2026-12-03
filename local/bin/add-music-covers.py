#!/usr/bin/env python3
"""Gắn ảnh bìa cho file nhạc.

- Nếu tên file có ID video YouTube ([xxxxxxxxxxx]) thì tải thumbnail YouTube
  (maxres -> sd -> hq) và nhúng làm ảnh bìa.
- Nếu không có ID thì tạo bìa gradient tối giản kèm tên bài.
- Bỏ qua file đã có ảnh bìa. Chỉ thêm metadata/ảnh, không đổi dữ liệu âm thanh.

Cách dùng:
    add-music-covers.py                # quét ~/Music
    add-music-covers.py file1.mp3 ...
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
AUDIO_EXTS = {".mp3", ".flac", ".m4a", ".ogg", ".opus", ".wav"}
YT_ID = re.compile(r"\[([A-Za-z0-9_-]{11})\]")
THUMB_QUALITIES = ("maxresdefault", "sddefault", "hqdefault")
COVER_FONT = "/usr/share/fonts/ttf-readex-pro/ReadexPro-Regular.ttf"


def state_dir() -> Path:
    d = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "music-tags"
    d.mkdir(parents=True, exist_ok=True)
    return d


def log(msg: str) -> None:
    print(msg, flush=True)
    with (state_dir() / "covers.log").open("a", encoding="utf-8") as f:
        f.write(msg + "\n")


def has_cover(path: Path) -> bool:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries",
         "stream=codec_name", "-of", "csv=p=0", str(path)],
        capture_output=True, text=True,
    ).stdout.strip()
    return bool(out)


def get_title(path: Path) -> str:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format_tags=title",
         "-of", "default=nw=1:nk=1", str(path)],
        capture_output=True, text=True,
    ).stdout.strip()
    if out:
        return out
    name = re.sub(r"\[[^\]]*\]", "", path.stem)
    name = name.replace("｜", " - ").replace("|", " - ")
    return re.sub(r"\s+", " ", name).strip(" -_")


def download_thumbnail(video_id: str, dest: Path) -> bool:
    for quality in THUMB_QUALITIES:
        url = f"https://i.ytimg.com/vi/{video_id}/{quality}.jpg"
        res = subprocess.run(
            ["curl", "-sfL", "--max-time", "25", "-A", "Mozilla/5.0", url, "-o", str(dest)],
            capture_output=True,
        )
        if res.returncode == 0 and dest.exists() and dest.stat().st_size > 5000:
            return True
        dest.unlink(missing_ok=True)
    return False


def make_gradient_cover(title: str, dest: Path) -> bool:
    title = title.replace("\\", "").replace("'", "")
    res = subprocess.run([
        "magick", "-size", "1000x1000", "xc:#131216",
        "-fill", "#7b68b8", "-draw", "circle 280,240 280,40", "-blur", "0x170",
        "-fill", "#2f6f78", "-draw", "circle 820,790 820,590", "-blur", "0x180",
        "-fill", "none", "-stroke", "rgba(255,255,255,0.16)", "-strokewidth", "2",
        "-draw", "circle 500,470 500,120",
        "-fill", "rgba(255,255,255,0.07)", "-stroke", "none",
        "-draw", "circle 500,470 500,300",
        "-font", COVER_FONT, "-pointsize", "58", "-fill", "rgba(255,255,255,0.95)",
        "-gravity", "southwest", "-annotate", "+64+92", title,
        str(dest),
    ], capture_output=True, text=True)
    return res.returncode == 0 and dest.exists() and dest.stat().st_size > 5000


def embed_cover(path: Path, cover: Path) -> bool:
    tmp = Path(tempfile.mkstemp(prefix=".cover-", suffix=path.suffix, dir=path.parent)[1])
    try:
        cmd = [
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
            "-i", str(path), "-i", str(cover),
            "-map", "0:a", "-map", "1:v", "-c", "copy", "-map_metadata", "0",
            "-id3v2_version", "3",
            "-metadata:s:v", "title=Album cover",
            "-metadata:s:v", "comment=Cover (front)",
            "-disposition:v", "attached_pic",
            str(tmp),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0 or not tmp.exists() or tmp.stat().st_size == 0:
            if res.stderr:
                log(res.stderr.strip()[:400])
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
    with tempfile.TemporaryDirectory(prefix="covers-") as tmpdir:
        for path in files:
            if not path.is_file() or path.suffix.lower() not in AUDIO_EXTS:
                continue
            if has_cover(path):
                log(f"skip (đã có bìa): {path.name}")
                continue
            cover = Path(tmpdir) / (path.stem[:40] + ".jpg")
            match = YT_ID.search(path.name)
            if match and download_thumbnail(match.group(1), cover):
                source = f"YouTube {match.group(1)}"
            elif make_gradient_cover(get_title(path), cover):
                source = "gradient"
            else:
                log(f"ERROR: không tạo được bìa cho {path.name}")
                continue
            if embed_cover(path, cover):
                log(f"bìa ({source}): {path.name}")
                changed += 1
            else:
                log(f"ERROR: không nhúng được bìa cho {path.name}")
    log(f"xong, {changed} file được thêm bìa")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
