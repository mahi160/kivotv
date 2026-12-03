#!/usr/bin/env python3
"""List the BDIX live-TV servers this network can reach, fastest first.

Usage: python3 probe.py [--all]
  --all  also print unreachable servers
"""
import concurrent.futures as cf
import html
import re
import socket
import sys
import time
import urllib.parse
import urllib.request

LIST_URL = "https://sites.google.com/view/bdixftpserverlist/live-tv-servers"
UA = {"User-Agent": "Mozilla/5.0"}


def fetch(url, timeout, limit=-1):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.status, r.read(limit).decode("utf-8", "replace")


def servers():
    """(name, url) pairs from the list page, e.g. 'CARNIVAL INTERNET (NAGORDOLA)'."""
    _, page = fetch(LIST_URL, 30)
    text = html.unescape(re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", page)))
    found = re.findall(r"\d+\.\s+([A-Z0-9][^\n]{0,80}?)\s+(https?://\S+)", text)
    return sorted(
        {(re.sub(r"\s*LIVE TV S\w*$", "", n.strip()), u.rstrip("/")) for n, u in found},
        key=lambda x: x[0],
    )


def private(host):
    try:
        ip = socket.gethostbyname(host)
    except OSError:
        return "no-dns"
    a, b = (int(x) for x in ip.split(".")[:2])
    return ip + (" (private)" if a == 10 or (a == 172 and 16 <= b <= 31) or (a == 192 and b == 168) else "")


def probe(entry):
    name, url = entry
    start = time.monotonic()
    try:
        status, body = fetch(url, 6, 200_000)
    except urllib.error.HTTPError as e:
        status, body = e.code, ""
    except Exception:
        status, body = None, ""
    ms = int((time.monotonic() - start) * 1000)
    title = re.search(r"<title>([^<]*)", body, re.I)
    return {
        "name": name,
        "url": url,
        "status": status,
        "ms": ms,
        "ip": private(urllib.parse.urlparse(url).hostname or ""),
        "title": html.unescape(title.group(1)).strip()[:40] if title else "",
    }


def main():
    with cf.ThreadPoolExecutor(32) as ex:
        rows = list(ex.map(probe, servers()))
    up = sorted((r for r in rows if r["status"]), key=lambda r: r["ms"])
    down = [r for r in rows if not r["status"]]
    print(f"{len(up)} reachable / {len(rows)} listed\n")
    for r in up:
        print(f"{r['status']}  {r['ms']:>5} ms  {r['name']:<45} {r['url']:<40} {r['ip']:<26} {r['title']}")
    if "--all" in sys.argv:
        print("\nunreachable:")
        for r in down:
            print(f"  {r['name']:<45} {r['url']:<40} {r['ip']}")


if __name__ == "__main__":
    main()
