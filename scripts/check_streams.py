import concurrent.futures
import json
import os
import ssl
import time
import urllib.request

# Each preset key maps to its iptv-org source URL
SOURCE_PLAYLISTS = {
    "eng": "https://iptv-org.github.io/iptv/languages/eng.m3u",
    "urd": "https://iptv-org.github.io/iptv/languages/urd.m3u",
    "ara": "https://iptv-org.github.io/iptv/languages/ara.m3u",
    "us": "https://iptv-org.github.io/iptv/countries/us.m3u",
    "uk": "https://iptv-org.github.io/iptv/countries/uk.m3u",
    "in": "https://iptv-org.github.io/iptv/countries/in.m3u",
    "pk": "https://iptv-org.github.io/iptv/countries/pk.m3u",
    "sa": "https://iptv-org.github.io/iptv/countries/sa.m3u",
    "eg": "https://iptv-org.github.io/iptv/countries/eg.m3u",
    "tr": "https://iptv-org.github.io/iptv/countries/tr.m3u",
}

OUTPUT_DIR = "playlists"
TIMEOUT_SEC = 4
MAX_WORKERS = 60

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE


def fetch_text(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=15, context=ctx) as resp:
        return resp.read().decode("utf-8", errors="ignore")


def parse_entries(text: str) -> list[tuple[str, str]]:
    entries: list[tuple[str, str]] = []
    seen_local: set[str] = set()
    extinf = None
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("#EXTINF"):
            extinf = line
        elif not line.startswith("#") and extinf:
            if line not in seen_local:
                seen_local.add(line)
                entries.append((extinf, line))
            extinf = None
    return entries


def check_url(url: str) -> tuple[str, int] | None:
    try:
        start = time.perf_counter()
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=TIMEOUT_SEC, context=ctx) as resp:
            if 200 <= resp.status < 400:
                chunk = resp.read(256)
                if chunk:
                    latency_ms = int((time.perf_counter() - start) * 1000)
                    return (url, latency_ms)
    except Exception:
        return None
    return None


def write_m3u(path: str, entries: list[tuple[str, str]]) -> None:
    with open(path, "w", encoding="utf-8") as f:
        f.write("#EXTM3U\n")
        for extinf, url in entries:
            f.write(f"{extinf}\n{url}\n")


def main() -> None:
    per_list_entries: dict[str, list[tuple[str, str]]] = {}
    unique_urls: set[str] = set()

    for key, src in SOURCE_PLAYLISTS.items():
        try:
            text = fetch_text(src)
            entries = parse_entries(text)
            per_list_entries[key] = entries
            for _, url in entries:
                unique_urls.add(url)
            print(f"Fetched {key}: {len(entries)} channels")
        except Exception as e:
            print(f"Skipping {key} ({src}): {e}")
            per_list_entries[key] = []

    print(f"Testing {len(unique_urls)} unique streams across all presets...")
    working_latencies: dict[str, int] = {}

    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as pool:
        for result in pool.map(check_url, unique_urls):
            if result is not None:
                url, ms = result
                working_latencies[url] = ms

    print(f"Total working unique streams: {len(working_latencies)} / {len(unique_urls)}")
    os.makedirs(OUTPUT_DIR, exist_ok=True)

    # Save response times for normalize_groups.py to sort fastest streams first
    with open(os.path.join(OUTPUT_DIR, "latencies.json"), "w", encoding="utf-8") as f:
        json.dump(working_latencies, f)

    global_entries: list[tuple[str, str]] = []
    seen_global: set[str] = set()

    for key, entries in per_list_entries.items():
        clean = [(extinf, url) for extinf, url in entries if url in working_latencies]
        write_m3u(os.path.join(OUTPUT_DIR, f"{key}.m3u"), clean)
        print(f"Saved playlists/{key}.m3u ({len(clean)} working)")
        for extinf, url in clean:
            if url not in seen_global:
                seen_global.add(url)
                global_entries.append((extinf, url))

    # Write combined master list as both global.m3u and zivo_clean.m3u (for Startup Show / TiviMate)
    write_m3u(os.path.join(OUTPUT_DIR, "global.m3u"), global_entries)
    write_m3u(os.path.join(OUTPUT_DIR, "zivo_clean.m3u"), global_entries)
    print(f"Saved playlists/global.m3u & zivo_clean.m3u ({len(global_entries)} working)")


if __name__ == "__main__":
    main()
