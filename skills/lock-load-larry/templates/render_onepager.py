#!/usr/bin/env python3
"""Fill template-onepager.html from YAML or JSON, embed a QR code, render a
one-page A4 PDF with Chromium, and fail if the PDF is not exactly one page.

Usage:
  python render_onepager.py --data example-full-send.json \\
      --template template-onepager.html \\
      --out-html full-send-performance-onepager.html \\
      --out-pdf full-send-performance-onepager.pdf \\
      --preview preview.png
"""
from __future__ import annotations

import argparse
import base64
import io
import json
import re
import subprocess
import sys
from pathlib import Path

try:
    import yaml  # type: ignore
except ImportError:
    yaml = None

import qrcode
from qrcode.constants import ERROR_CORRECT_H

DEFAULT_FONT = Path(
    "/usr/share/fonts/truetype/sand-box/google/IBM Plex Sans/"
    "IBMPlexSans-VariableFont_wdth,wght.ttf"
)
CHROME_CANDIDATES = (
    "google-chrome",
    "chromium",
    "chromium-browser",
    "chrome",
)

LIST_KEYS = ("WHO_WE_ARE", "WHAT_WE_OFFER", "WHAT_WE_ASK")
HTML_KEYS = {
    "TAGLINE",
    "INTRO",
    "WHO_WE_ARE",
    "WHAT_WE_OFFER",
    "WHAT_WE_ASK",
    "PREFERRED_TERMS",
    "LEGAL_DETAILS",
    "DISCLAIMER",
    "PROOF_NOTE",
    "FONT_B64",
    "QR_BASE64",
    "WHO_WE_ARE_ITEMS",
}


def load_data(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    if path.suffix.lower() in {".yaml", ".yml"}:
        if yaml is None:
            raise SystemExit(
                "PyYAML is required for .yaml/.yml input. Install with: pip install pyyaml"
            )
        data = yaml.safe_load(text)
    else:
        data = json.loads(text)
    if not isinstance(data, dict):
        raise SystemExit(f"{path} must contain a JSON/YAML object")
    return data


def html_escape(value: str) -> str:
    return (
        value.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def as_text(value) -> str:
    if value is None:
        return ""
    if isinstance(value, (int, float)):
        return str(value)
    return str(value)


def website_parts(data: dict) -> tuple[str, str]:
    display = as_text(data.get("WEBSITE", "")).strip()
    url = as_text(data.get("WEBSITE_URL", "")).strip()
    if display and not url:
        url = display if re.match(r"^https?://", display, re.I) else f"https://{display}"
    if url and not display:
        display = re.sub(r"^https?://", "", url, flags=re.I).rstrip("/")
    if display.startswith("https://") or display.startswith("http://"):
        display = re.sub(r"^https?://", "", display, flags=re.I).rstrip("/")
    return display, url


def phone_href(phone: str, explicit: str = "") -> str:
    if explicit:
        return explicit
    digits = re.sub(r"[^\d+]", "", phone)
    return f"tel:{digits}" if digits else ""


def registry_label(url: str, explicit: str = "") -> str:
    if explicit:
        return explicit
    return re.sub(r"^https?://", "", url, flags=re.I)


def list_html(items) -> str:
    if not items:
        return ""
    if isinstance(items, str):
        items = [items]
    lines = []
    for item in items:
        text = as_text(item).strip()
        if not text:
            continue
        lines.append(f"          <li>{text}</li>")
    return "\n".join(lines)


def qr_base64(url: str) -> str:
    if not url:
        raise SystemExit("PROOF_LINK_URL is required to generate the QR code")
    qr = qrcode.QRCode(
        version=None,
        error_correction=ERROR_CORRECT_H,
        box_size=12,
        border=2,
    )
    qr.add_data(url)
    qr.make(fit=True)
    img = qr.make_image(fill_color="#12141A", back_color="#FFFFFF")
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def find_chrome(explicit: str | None) -> str:
    if explicit:
        return explicit
    import shutil

    for name in CHROME_CANDIDATES:
        found = shutil.which(name)
        if found:
            return found
    raise SystemExit("Chromium/Chrome not found. Pass --chrome PATH.")


def render_pdf(chrome: str, html_path: Path, pdf_path: Path) -> None:
    cmd = [
        chrome,
        "--headless=new",
        "--disable-gpu",
        "--no-sandbox",
        "--disable-dev-shm-usage",
        "--no-pdf-header-footer",
        f"--print-to-pdf={pdf_path}",
        f"file://{html_path.resolve()}",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout or "")
        sys.stderr.write(proc.stderr or "")
        raise SystemExit(f"Chrome failed with exit code {proc.returncode}")


def pdf_pages(pdf_path: Path) -> tuple[int, str]:
    proc = subprocess.run(
        ["pdfinfo", str(pdf_path)], capture_output=True, text=True, check=True
    )
    match = re.search(r"^Pages:\s+(\d+)", proc.stdout, re.M)
    if not match:
        raise SystemExit(f"Could not read page count from pdfinfo:\n{proc.stdout}")
    return int(match.group(1)), proc.stdout


def fill_template(template: str, values: dict) -> str:
    def repl(match: re.Match) -> str:
        key = match.group(1)
        if key not in values:
            raise SystemExit(f"Template placeholder {{{{{key}}}}} was not provided")
        return values[key]

    return re.sub(r"\{\{([A-Z0-9_]+)\}\}", repl, template)


def build_values(data: dict, font_path: Path) -> dict:
    values = {}
    for key, raw in data.items():
        if key in LIST_KEYS:
            continue
        text = as_text(raw)
        values[key] = text if key in HTML_KEYS else html_escape(text)

    for key in LIST_KEYS:
        values[key] = list_html(data.get(key) or [])

    website, website_url = website_parts(data)
    values["WEBSITE"] = html_escape(website)
    values.setdefault("WEBSITE_URL", html_escape(website_url))
    if "WEBSITE_URL" in data:
        values["WEBSITE_URL"] = html_escape(as_text(data["WEBSITE_URL"]))

    phone = as_text(data.get("PHONE", ""))
    values["PHONE"] = html_escape(phone)
    values["PHONE_HREF"] = html_escape(
        phone_href(phone, as_text(data.get("PHONE_HREF", "")))
    )

    values["REGISTRY_LINK_LABEL"] = html_escape(
        registry_label(
            as_text(data.get("REGISTRY_LINK", "")),
            as_text(data.get("REGISTRY_LINK_LABEL", "")),
        )
    )

    preferred = as_text(data.get("PREFERRED_TERMS", "")).strip()
    values["PREFERRED_TERMS"] = preferred
    values["PREFERRED_TERMS_EMPTY"] = "false" if preferred else "true"

    if not data.get("QR_BASE64"):
        values["QR_BASE64"] = qr_base64(as_text(data.get("PROOF_LINK_URL", "")))
    else:
        values["QR_BASE64"] = as_text(data["QR_BASE64"])

    if not font_path.is_file():
        raise SystemExit(f"Font not found: {font_path}")
    values["FONT_B64"] = base64.b64encode(font_path.read_bytes()).decode("ascii")

    values.setdefault("DOCUMENT_TITLE", html_escape(as_text(data.get("BRAND", "One-pager"))))
    values.setdefault("KICKER_LEFT", "")
    values.setdefault("KICKER_RIGHT", "")
    values.setdefault("PROOF_NOTE", "")
    values.setdefault("LEGAL_DETAILS", "")
    values.setdefault("PHONE_HREF", "")
    values.setdefault("WEBSITE_URL", "")
    return values


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", required=True, type=Path, help="JSON or YAML content file")
    parser.add_argument("--template", required=True, type=Path, help="HTML template path")
    parser.add_argument("--out-html", required=True, type=Path)
    parser.add_argument("--out-pdf", required=True, type=Path)
    parser.add_argument("--preview", type=Path, help="Optional PNG preview via pdftoppm")
    parser.add_argument("--font", type=Path, default=DEFAULT_FONT)
    parser.add_argument("--chrome", help="Path to Chromium/Chrome")
    args = parser.parse_args(argv)

    data = load_data(args.data)
    template = args.template.read_text(encoding="utf-8")
    values = build_values(data, args.font)
    html = fill_template(template, values)
    leftover = sorted(set(re.findall(r"\{\{([A-Z0-9_]+)\}\}", html)))
    if leftover:
        raise SystemExit(f"Unfilled placeholders remain: {', '.join(leftover)}")

    args.out_html.parent.mkdir(parents=True, exist_ok=True)
    args.out_html.write_text(html, encoding="utf-8")
    print(f"Wrote {args.out_html} ({args.out_html.stat().st_size} bytes)")

    chrome = find_chrome(args.chrome)
    args.out_pdf.parent.mkdir(parents=True, exist_ok=True)
    render_pdf(chrome, args.out_html, args.out_pdf)
    pages, info = pdf_pages(args.out_pdf)
    print(info.rstrip())
    print(f"Wrote {args.out_pdf} ({args.out_pdf.stat().st_size} bytes)")
    if pages != 1:
        raise SystemExit(f"Expected a 1-page PDF, got {pages} pages")
    print("OK: PDF is exactly 1 page")

    if args.preview:
        stem = args.preview.with_suffix("")
        subprocess.run(
            ["pdftoppm", "-png", "-r", "150", "-singlefile", str(args.out_pdf), str(stem)],
            check=True,
        )
        print(f"Wrote {args.preview}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
