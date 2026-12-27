import concurrent.futures
import os
import urllib.request
import ssl

# Lists to combine, deduplicate, and verify daily
SOURCE_PLAYLISTS = [
    "https://iptv-org.github.io/iptv/languages/eng.m3u",
    "https://iptv-org.github.io/iptv/languages/urd.m3u",
    "https://iptv-org.github.io/iptv/languages/ara.m3u",
    "https://iptv-org.github.io/iptv/countries/us.m3u",
    "https://iptv-org.github.io/iptv/countries/uk.m3u",
    "https://iptv-org.github.io/iptv/countries/in.m3u",
    "https://iptv-org.github.io/iptv/countries/pk.m3u",
    "https://iptv-org.github.io/iptv/countries/sa.m3u",
    "https://iptv-org.github.io/iptv/countries/eg.m3u",
    "https://iptv-org.github.io/iptv/countries/tr.m3u",
]

OUTPUT_FILE = "playlists/zivo_clean.m3u"
TIMEOUT_SEC = 4
MAX_WORKERS = 60

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE


def fetch_text(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=15, context=ctx) as resp:
        return resp.read().decode("utf-8", errors="ignore")


def check_channel(entry: tuple[str, str]) -> tuple[str, str] | None:
    extinf, url = entry
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=TIMEOUT_SEC, context=ctx) as resp:
            if 200 <= resp.status < 400:
                chunk = resp.read(256)
                if chunk:
                    return (extinf, url)
    except Exception:
        return None
    return None


def main() -> None:
    seen_urls: set[str] = set()
    candidates: list[tuple[str, str]] = []

    for src in SOURCE_PLAYLISTS:
        try:
            text = fetch_text(src)
        except Exception as e:
            print(f"Skipping {src}: {e}")
            continue

        extinf = None
        for raw_line in text.splitlines():
            line = raw_line.strip()
            if not line:
                continue
            if line.startswith("#EXTINF"):
                extinf = line
            elif not line.startswith("#") and extinf:
                if line not in seen_urls:
                    seen_urls.add(line)
                    candidates.append((extinf, line))
                extinf = None

    print(f"Testing {len(candidates)} unique streams...")
    working: list[tuple[str, str]] = []

    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as pool:
        for result in pool.map(check_channel, candidates):
            if result is not None:
                working.append(result)

    print(f"Working streams found: {len(working)} / {len(candidates)}")
    os.makedirs(os.path.dirname(OUTPUT_FILE), exist_ok=True)
    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
        f.write("#EXTM3U\n")
        for extinf, url in working:
            f.write(f"{extinf}\n{url}\n")


if __name__ == "__main__":
    main()
