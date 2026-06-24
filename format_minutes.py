#!/usr/bin/env python3
"""
format_minutes.py — whisper.cpp JSON çıktısını "dakika dakika" transkripte çevirir.

whisper-cli'nin `-oj` ile ürettiği JSON'u okur ve her konuşma segmentini başlangıç
dakikasına göre gruplayıp [MM:SS] başlıklı bloklar hâlinde Markdown (.md) ve düz
metin (.txt) olarak yazar.

Sadece Python standart kütüphanesini kullanır — pip/venv gerekmez (python3.9+).

Kullanım:
    python3 format_minutes.py --json girdi.json \
        --out-md cikti.dakika.md --out-txt cikti.dakika.txt --title "Toplantı"
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

# whisper.cpp'nin konuşma dışı (sessizlik/müzik) için ürettiği işaretler — atlanır.
_NON_SPEECH = {
    "[blank_audio]",
    "[ses yok]",
    "[müzik]",
    "[music]",
    "(müzik)",
    "(music)",
    "[sessizlik]",
    "[silence]",
}

_WS = re.compile(r"\s+")


def fmt_clock(ms: int) -> str:
    """Milisaniyeyi HH:MM:SS (saat 0 ise MM:SS) biçimine çevirir."""
    if ms < 0:
        ms = 0
    s = ms // 1000
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{sec:02d}" if h else f"{m:02d}:{sec:02d}"


def clean(text: str) -> str:
    """Segment metnini temizler: kenar boşlukları + çoklu boşlukları sadeleştirir."""
    return _WS.sub(" ", text).strip()


def load_segments(json_path: Path) -> list[dict]:
    """whisper.cpp JSON dosyasından transkript segmentlerini döndürür."""
    try:
        data = json.loads(json_path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        sys.exit(f"Hata: JSON bulunamadı: {json_path}")
    except json.JSONDecodeError as e:
        sys.exit(f"Hata: JSON çözümlenemedi ({json_path}): {e}")
    segs = data.get("transcription")
    if not isinstance(segs, list):
        sys.exit(f"Hata: beklenen 'transcription' dizisi yok: {json_path}")
    return segs


def bucket_by_minute(segments: list[dict]) -> dict[int, list[str]]:
    """Segmentleri başlangıç dakikalarına (offsets.from // 60000) göre gruplar."""
    buckets: dict[int, list[str]] = {}
    for seg in segments:
        offsets = seg.get("offsets") or {}
        start_ms = offsets.get("from")
        if start_ms is None:
            continue
        text = clean(str(seg.get("text", "")))
        if not text or text.lower() in _NON_SPEECH:
            continue
        minute = int(start_ms) // 60_000
        buckets.setdefault(minute, []).append(text)
    return buckets


def render_md(buckets: dict[int, list[str]], title: str, all_minutes: bool) -> str:
    lines = [f"# {title}", ""]
    lines += _render_blocks(buckets, all_minutes, header_prefix="## ")
    return "\n".join(lines).rstrip() + "\n"


def render_txt(buckets: dict[int, list[str]], title: str, all_minutes: bool) -> str:
    lines = [title, "=" * len(title), ""]
    lines += _render_blocks(buckets, all_minutes, header_prefix="")
    return "\n".join(lines).rstrip() + "\n"


def _render_blocks(buckets: dict[int, list[str]], all_minutes: bool, header_prefix: str) -> list[str]:
    if not buckets:
        return ["_(Konuşma bulunamadı.)_" if header_prefix else "(Konuşma bulunamadı.)"]
    last = max(buckets)
    minutes = range(0, last + 1) if all_minutes else sorted(buckets)
    out: list[str] = []
    for minute in minutes:
        texts = buckets.get(minute, [])
        if not texts and not all_minutes:
            continue
        out.append(f"{header_prefix}[{fmt_clock(minute * 60_000)}]")
        out.append(" ".join(texts) if texts else "—")
        out.append("")
    return out


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(
        description="whisper.cpp JSON çıktısını dakika dakika .md/.txt'ye çevirir."
    )
    p.add_argument("--json", required=True, type=Path, help="whisper-cli -oj JSON dosyası")
    p.add_argument("--out-md", type=Path, help="Markdown çıktı yolu (varsayılan: <json>.dakika.md)")
    p.add_argument("--out-txt", type=Path, help="Düz metin çıktı yolu (varsayılan: <json>.dakika.txt)")
    p.add_argument("--title", default=None, help="Başlık (varsayılan: dosya adı)")
    p.add_argument(
        "--all-minutes",
        action="store_true",
        help="Konuşma olmayan dakikalar için de boş [MM:SS] başlığı yaz",
    )
    args = p.parse_args(argv)

    json_path: Path = args.json
    stem = json_path.with_suffix("")  # .json'u at
    title = args.title or stem.name
    out_md = args.out_md or Path(f"{stem}.dakika.md")
    out_txt = args.out_txt or Path(f"{stem}.dakika.txt")

    segments = load_segments(json_path)
    buckets = bucket_by_minute(segments)

    out_md.write_text(render_md(buckets, title, args.all_minutes), encoding="utf-8")
    out_txt.write_text(render_txt(buckets, title, args.all_minutes), encoding="utf-8")

    n_min = len(buckets)
    n_seg = sum(len(v) for v in buckets.values())
    print(f"Dakika dakika transkript yazıldı: {n_seg} segment, {n_min} dakika bloğu")
    print(f"  • {out_md}")
    print(f"  • {out_txt}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
