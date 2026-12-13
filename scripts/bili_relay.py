#!/usr/bin/env python3
"""Minimal BiliNovel / Linovelib relay prototype for Shiori on legacy iOS 7/8/9.

Usage:
    python3 scripts/bili_relay.py --host 0.0.0.0 --port 8765

Endpoints:
    GET /health
    GET /bili/book/<id>
    GET /bili/chapter/<id>/<cid>
"""
import argparse
import html as html_lib
import json
import re
import subprocess
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

UPSTREAM = "https://www.linovelib.com"
UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"


def fetch_html(url: str) -> str:
    return subprocess.check_output(
        ["curl", "-sS", "-L", "-m", "15", "-H", f"User-Agent: {UA}", "-H", f"Referer: {UPSTREAM}/", url]
    ).decode("utf-8", errors="replace")


def strip_tags(s: str) -> str:
    return html_lib.unescape(re.sub(r"<[^>]+>", "", s)).strip()


def meta_prop(page: str, prop: str) -> str:
    m = re.search(rf'property="{re.escape(prop)}"[^>]*content="([^"]*)"', page, re.I)
    return html_lib.unescape(m.group(1)).strip() if m else ""


def handle_book(bid: str) -> dict:
    det = fetch_html(f"{UPSTREAM}/novel/{bid}.html")
    cat = fetch_html(f"{UPSTREAM}/novel/{bid}/catalog")
    chapters = []
    vol = "正文"
    v_idx, c_idx = 0, 0
    seen = set()
    pat = re.compile(
        r'<h2[^>]*class="v-line"[^>]*>(.*?)</h2>|<a[^>]*href="/novel/\d+/(\d+)\.html"[^>]*>(.*?)</a>',
        re.S | re.I,
    )
    for m in pat.finditer(cat):
        if m.group(1) is not None:
            t = strip_tags(m.group(1))
            if t:
                vol = t
                v_idx += 1
                c_idx = 0
        else:
            cid, ct = m.group(2), strip_tags(m.group(3))
            if cid and ct and cid not in seen:
                seen.add(cid)
                if v_idx == 0:
                    v_idx = 1
                c_idx += 1
                chapters.append(
                    {
                        "id": cid,
                        "title": ct,
                        "volumeTitle": vol,
                        "volumeID": f"v{v_idx}",
                        "volumeIndex": v_idx,
                        "chapterIndex": c_idx,
                    }
                )
    return {
        "id": f"bili-{bid}",
        "title": meta_prop(det, "og:title") or f"哔哩轻小说 {bid}",
        "author": meta_prop(det, "og:novel:author"),
        "summary": meta_prop(det, "og:description"),
        "coverURL": meta_prop(det, "og:image"),
        "status": meta_prop(det, "og:novel:status"),
        "tags": ["哔哩轻小说"],
        "chapters": chapters,
    }


def handle_chapter(bid: str, cid: str) -> dict:
    page = fetch_html(f"{UPSTREAM}/novel/{bid}/{cid}.html")
    body = ""
    for pat in (
        r'<div[^>]*id="acontent"[^>]*>(.*?)</div>',
        r'<div[^>]*class="[^"]*bcontent[^"]*"[^>]*>(.*?)</div>',
        r'<div[^>]*id="TextContent"[^>]*>(.*?)</div>',
    ):
        m = re.search(pat, page, re.S | re.I)
        if m:
            body = m.group(1)
            break
    paragraphs = []
    images = []
    for m in re.finditer(r"<p[^>]*>(.*?)</p>|<img[^>]+>", body, re.S | re.I):
        full = m.group(0)
        im = re.search(r'(?:data-src|data-original|src)=["\']([^"\']+)["\']', full, re.I)
        if im:
            u = im.group(1)
            if u.startswith("//"):
                u = "https:" + u
            images.append(u)
        if m.group(1) is not None:
            t = strip_tags(m.group(1))
            if t:
                paragraphs.append(t)
    return {"paragraphs": paragraphs, "images": images}


class Handler(BaseHTTPRequestHandler):
    def send_json(self, code: int, obj: dict):
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/health":
            return self.send_json(200, {"ok": True, "upstream": UPSTREAM})
        m = re.match(r"^/bili/book/(\d+)$", self.path)
        if m:
            try:
                return self.send_json(200, handle_book(m.group(1)))
            except Exception as e:
                return self.send_json(502, {"error": str(e)})
        m = re.match(r"^/bili/chapter/(\d+)/(\d+)$", self.path)
        if m:
            try:
                return self.send_json(200, handle_chapter(m.group(1), m.group(2)))
            except Exception as e:
                return self.send_json(502, {"error": str(e)})
        return self.send_json(404, {"error": "not found"})


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8765)
    args = ap.parse_args()
    print(f"BiliNovel relay listening on http://{args.host}:{args.port}")
    ThreadingHTTPServer((args.host, args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
