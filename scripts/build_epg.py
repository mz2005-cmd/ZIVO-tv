import datetime
import gzip
import io
import json
import os
import re
import ssl
import urllib.request
import xml.etree.ElementTree as ET

EPG_SOURCES = [
    "https://iptv-epg.org/files/epg-us.xml.gz",
    "https://iptv-epg.org/files/epg-uk.xml.gz",
    "https://iptv-epg.org/files/epg-in.xml.gz",
    "https://iptv-epg.org/files/epg-pk.xml.gz",
    "https://iptv-epg.org/files/epg-eg.xml.gz",
    "https://iptv-epg.org/files/epg-tr.xml.gz",
    "https://epgshare01.online/epgshare01/epg_ripper_US_LOCALS2.xml.gz",
]

M3U_PATH = "playlists/global.m3u"
OUT_XML_GZ = "playlists/epg.xml.gz"
OUT_JSON = "playlists/epg.json"
TVG_ID_RE = re.compile(r'tvg-id="([^"]+)"')

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE


def parse_xmltv_time(raw: str) -> int | None:
    if not raw or len(raw) < 14:
        return None
    try:
        dt = datetime.datetime.strptime(raw[:14], "%Y%m%d%H%M%S")
        offset_sec = 0
        m = re.search(r"([+-])(\d{2})(\d{2})", raw[14:])
        if m:
            sign = 1 if m.group(1) == "+" else -1
            offset_sec = sign * (int(m.group(2)) * 3600 + int(m.group(3)) * 60)
        utc_dt = dt - datetime.timedelta(seconds=offset_sec)
        return int(utc_dt.replace(tzinfo=datetime.timezone.utc).timestamp())
    except Exception:
        return None


def collect_playlist_tvg_ids(path: str) -> set[str]:
    ids: set[str] = set()
    if not os.path.isfile(path):
        return ids
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            if line.startswith("#EXTINF"):
                m = TVG_ID_RE.search(line)
                if m and m.group(1).strip():
                    ids.add(m.group(1).strip())
    return ids


def main() -> None:
    wanted_ids = collect_playlist_tvg_ids(M3U_PATH)
    wanted_lower = {i.lower(): i for i in wanted_ids}
    print(f"Found {len(wanted_ids)} unique tvg-ids in {M3U_PATH}")

    now_ts = int(datetime.datetime.now(datetime.timezone.utc).timestamp())
    min_stop_ts = now_ts - 3600        # keep anything that ended < 1h ago
    max_start_ts = now_ts + 36 * 3600  # keep next 36 hours

    tv_root = ET.Element("tv")
    added_channels: set[str] = set()
    json_schedule: dict[str, list[list]] = {}
    seen_progs: set[tuple[str, int]] = set()

    for url in EPG_SOURCES:
        try:
            print(f"Fetching EPG: {url}")
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(req, timeout=30, context=ctx) as resp:
                raw_bytes = resp.read()
            xml_bytes = gzip.decompress(raw_bytes) if url.endswith(".gz") else raw_bytes

            for _, elem in ET.iterparse(io.BytesIO(xml_bytes), events=("end",)):
                if elem.tag == "channel":
                    cid = (elem.attrib.get("id") or "").strip()
                    canonical = wanted_lower.get(cid.lower())
                    if canonical and canonical not in added_channels:
                        elem.attrib["id"] = canonical
                        tv_root.append(elem)
                        added_channels.add(canonical)
                    else:
                        elem.clear()

                elif elem.tag == "programme":
                    cid = (elem.attrib.get("channel") or "").strip()
                    canonical = wanted_lower.get(cid.lower())
                    if canonical:
                        start_ts = parse_xmltv_time(elem.attrib.get("start", ""))
                        stop_ts = parse_xmltv_time(elem.attrib.get("stop", ""))
                        title_el = elem.find("title")
                        title = (title_el.text or "").strip() if title_el is not None else ""

                        if (
                            start_ts
                            and stop_ts
                            and title
                            and stop_ts >= min_stop_ts
                            and start_ts <= max_start_ts
                            and (canonical, start_ts) not in seen_progs
                        ):
                            seen_progs.add((canonical, start_ts))
                            elem.attrib["channel"] = canonical
                            tv_root.append(elem)
                            json_schedule.setdefault(canonical, []).append([start_ts, stop_ts, title])
                        else:
                            elem.clear()
                    else:
                        elem.clear()
        except Exception as e:
            print(f"Skipping {url}: {e}")

    # Sort each channel's schedule chronologically
    for cid in json_schedule:
        json_schedule[cid].sort(key=lambda x: x[0])

    os.makedirs("playlists", exist_ok=True)

    # 1. Write compressed XMLTV for MYTVOnline+ / TiviMate
    xml_out = ET.tostring(tv_root, encoding="utf-8", xml_declaration=True)
    with gzip.open(OUT_XML_GZ, "wb") as f:
        f.write(xml_out)

    # 2. Write compact JSON for ZIVO Flutter APK
    with open(OUT_JSON, "w", encoding="utf-8") as f:
        json.dump(json_schedule, f, separators=(",", ":"))

    print(f"Saved {OUT_XML_GZ} & {OUT_JSON} covering {len(json_schedule)} channels.")


if __name__ == "__main__":
    main()
