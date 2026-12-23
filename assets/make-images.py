#!/usr/bin/env python3
"""Generate NanoArch branded images from the source logo.

Requires: rsvg-convert, ffmpeg. Outputs are written to assets/generated/.
"""
from __future__ import annotations

import base64
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "generated"
OUT.mkdir(exist_ok=True)

LOGO_SRC = ROOT / "logo-original.png"
LOGO_ALPHA = OUT / "logo-transparent.png"


def run(*args: str) -> None:
    subprocess.run(args, check=True)


def data_uri(path: Path) -> str:
    return "data:image/png;base64," + base64.b64encode(path.read_bytes()).decode()


def render_svg(name: str, svg: str) -> Path:
    svg_path = OUT / f"{name}.svg"
    png_path = OUT / f"{name}.png"
    svg_path.write_text(svg, encoding="utf-8")
    run("rsvg-convert", "-o", str(png_path), str(svg_path))
    return png_path


def svg_page(w: int, h: int, body: str, defs: str = "") -> str:
    return f"""<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"
     width="{w}" height="{h}" viewBox="0 0 {w} {h}">
<defs>
  <radialGradient id="bg" cx="50%" cy="42%" r="78%">
    <stop offset="0%" stop-color="#0c1a30"/>
    <stop offset="48%" stop-color="#070d19"/>
    <stop offset="100%" stop-color="#010307"/>
  </radialGradient>
  <linearGradient id="panel" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0%" stop-color="#0d1b30" stop-opacity="0.78"/>
    <stop offset="100%" stop-color="#060b14" stop-opacity="0.58"/>
  </linearGradient>
  <linearGradient id="line" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0%" stop-color="#2b8cff" stop-opacity="0"/>
    <stop offset="50%" stop-color="#4da6ff" stop-opacity="0.9"/>
    <stop offset="100%" stop-color="#2b8cff" stop-opacity="0"/>
  </linearGradient>
  <filter id="glow" x="-60%" y="-60%" width="220%" height="220%">
    <feGaussianBlur stdDeviation="26"/>
  </filter>
  {defs}
</defs>
{body}
</svg>
"""


def orbit_decor(cx: float, cy: float, rx: float, ry: float, rot: float = -18, op: float = 0.22) -> str:
    return f"""
  <g transform="rotate({rot} {cx} {cy})" fill="none" stroke="#3b9cff">
    <ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" stroke-opacity="{op}" stroke-width="2"/>
    <ellipse cx="{cx}" cy="{cy}" rx="{rx * 0.72:.0f}" ry="{ry * 0.72:.0f}" stroke-opacity="{op * 0.55:.2f}" stroke-width="1.2"/>
    <ellipse cx="{cx}" cy="{cy}" rx="{rx * 1.28:.0f}" ry="{ry * 1.28:.0f}" stroke-opacity="{op * 0.35:.2f}" stroke-width="1"/>
  </g>
  <circle cx="{cx - rx * 0.92:.0f}" cy="{cy + ry * 0.55:.0f}" r="4" fill="#6fc0ff" opacity="0.85"/>
  <circle cx="{cx + rx * 0.98:.0f}" cy="{cy - ry * 0.42:.0f}" r="3" fill="#4da6ff" opacity="0.7"/>
"""


def make_wallpaper() -> Path:
    logo = data_uri(LOGO_ALPHA)
    body = f"""
  <rect width="1920" height="1080" fill="url(#bg)"/>
  {orbit_decor(960, 430, 640, 205, -18, 0.20)}
  <circle cx="960" cy="420" r="250" fill="#1b7fff" opacity="0.16" filter="url(#glow)"/>
  <image x="640" y="105" width="640" height="640" xlink:href="{logo}"/>
  <text x="960" y="792" text-anchor="middle" font-family="Noto Sans, sans-serif" font-weight="600"
        font-size="34" fill="#8fc0f5" letter-spacing="7">LIGHTWEIGHT · LIVE · PERSISTENT</text>
  <rect x="760" y="838" width="400" height="2" fill="url(#line)"/>
  <text x="960" y="1018" text-anchor="middle" font-family="Noto Sans, sans-serif"
        font-size="19" fill="#4f6785" letter-spacing="4">NANOARCH LINUX</text>
"""
    return render_svg("wallpaper", svg_page(1920, 1080, body))


def make_grub_bg() -> Path:
    logo = data_uri(LOGO_ALPHA)
    body = f"""
  <rect width="1920" height="1080" fill="url(#bg)"/>
  {orbit_decor(470, 500, 430, 140, -18, 0.24)}
  <circle cx="470" cy="485" r="230" fill="#1b7fff" opacity="0.16" filter="url(#glow)"/>
  <image x="130" y="185" width="680" height="680" xlink:href="{logo}"/>
  <text x="470" y="880" text-anchor="middle" font-family="Noto Sans, sans-serif" font-weight="600"
        font-size="27" fill="#8fc0f5" letter-spacing="6">LIGHTWEIGHT · LIVE · PERSISTENT</text>
  <text x="470" y="930" text-anchor="middle" font-family="Noto Sans, sans-serif"
        font-size="17" fill="#4f6785" letter-spacing="4">NANOARCH LINUX</text>
  <rect x="860" y="150" width="960" height="790" rx="28" fill="url(#panel)" stroke="#2b6fc4" stroke-opacity="0.35" stroke-width="2"/>
  <rect x="880" y="170" width="920" height="750" rx="20" fill="none" stroke="#4da6ff" stroke-opacity="0.10" stroke-width="1"/>
  <rect x="900" y="196" width="58" height="5" rx="2.5" fill="#4da6ff"/>
  <text x="972" y="205" font-family="Noto Sans, sans-serif" font-weight="600" font-size="21"
        fill="#9cc7f7" letter-spacing="3">STARTUP MENU</text>
  <rect x="902" y="232" width="876" height="1" fill="#2b6fc4" fill-opacity="0.35"/>
  <text x="1340" y="886" text-anchor="middle" font-family="Noto Sans, sans-serif"
        font-size="14" fill="#5d7ea8" letter-spacing="3">UP / DOWN  SELECT   ·   ENTER  BOOT</text>
"""
    return render_svg("grub-background", svg_page(1920, 1080, body))


def make_syslinux_splash() -> Path:
    logo = data_uri(LOGO_ALPHA)
    body = f"""
  <rect width="1024" height="768" fill="url(#bg)"/>
  {orbit_decor(790, 300, 200, 66, -18, 0.24)}
  <circle cx="790" cy="290" r="120" fill="#1b7fff" opacity="0.16" filter="url(#glow)"/>
  <image x="620" y="90" width="340" height="340" xlink:href="{logo}"/>
  <text x="790" y="486" text-anchor="middle" font-family="Noto Sans, sans-serif" font-weight="600"
        font-size="15" fill="#8fc0f5" letter-spacing="3">LIGHTWEIGHT · LIVE · PERSISTENT</text>
  <text x="790" y="516" text-anchor="middle" font-family="Noto Sans, sans-serif"
        font-size="11" fill="#4f6785" letter-spacing="2">NANOARCH LINUX</text>
  <rect x="650" y="552" width="280" height="1.5" fill="url(#line)"/>
  <rect x="0" y="0" width="600" height="768" fill="#02050a" opacity="0.35"/>
"""
    return render_svg("syslinux-splash", svg_page(1024, 768, body))


def make_sddm_bg() -> Path:
    logo = data_uri(LOGO_ALPHA)
    body = f"""
  <rect width="1920" height="1080" fill="url(#bg)"/>
  {orbit_decor(960, 460, 640, 210, -18, 0.16)}
  <circle cx="960" cy="285" r="280" fill="#1b7fff" opacity="0.14" filter="url(#glow)"/>
  <image x="710" y="45" width="500" height="500" xlink:href="{logo}"/>
  <text x="960" y="576" text-anchor="middle" font-family="Noto Sans, sans-serif" font-weight="600"
        font-size="22" fill="#6f98c7" letter-spacing="6">LIGHTWEIGHT · LIVE · PERSISTENT</text>
  <rect x="840" y="604" width="240" height="2" fill="url(#line)"/>
  <text x="960" y="1034" text-anchor="middle" font-family="Noto Sans, sans-serif" font-weight="600"
        font-size="17" fill="#3f5a7d" letter-spacing="5">NANOARCH LINUX</text>
"""
    return render_svg("sddm-background", svg_page(1920, 1080, body))


def resize(src: Path, dst: Path, size: int) -> None:
    run("ffmpeg", "-y", "-loglevel", "error", "-i", str(src),
        "-vf", f"scale={size}:{size}:flags=lanczos", "-frames:v", "1", str(dst))


def main() -> None:
    if not shutil.which("rsvg-convert") or not shutil.which("ffmpeg"):
        raise SystemExit("rsvg-convert and ffmpeg are required")
    # The source PNG already has a transparent background; use it as-is.
    shutil.copyfile(LOGO_SRC, LOGO_ALPHA)

    make_wallpaper()
    make_grub_bg()
    make_syslinux_splash()
    make_sddm_bg()

    resize(LOGO_ALPHA, OUT / "logo-256.png", 256)
    resize(LOGO_ALPHA, OUT / "logo-128.png", 128)
    resize(LOGO_ALPHA, OUT / "logo-64.png", 64)
    print("Branding images generated in", OUT)


if __name__ == "__main__":
    main()
