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
    "https://iptv-epg.org/files/epg-gb.xml.gz",
    "https://iptv-epg.org/files/epg-in.xml.gz",
    "https://iptv-epg.org/files/epg-pk.xml.gz",
    "https://iptv-epg.org/files/epg-eg.xml.gz",
    "https://iptv-epg.org/files/epg-tr.xml.gz",
    "https://epgshare01.online/epgshare01/epg_ripper_US1.xml.gz",
    "https://epgshare01.online/epgshare01/epg_ripper_US_LOCALS2.xml.gz",
]

M3U_PATH = "playlists/global.m3u"
OUT_XML_GZ = "playlists/epg.xml.gz"
OUT_JSON = "playlists/epg.json"
TVG_ID_RE = re.compile(r'tvg-id="([^"]+)"')
NON_ALNUM_RE = re.compile(r"[^a-z0-9]+")
QUALITY_TAG_RE = re.compile(r"\b(4k|uhd|fhd|1080p|720p|hd|sd|east|west)\b", re.IGNORECASE)

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE


def strip_at_suffix(tvg_id: str) -> str:
    return tvg_id.split("@")[0].strip().lower()


def normalize_name(name: str) -> str:
    cleaned = QUALITY_TAG_RE.sub("", name.lower())
    return NON_ALNUM_RE.sub("", cleaned)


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


def collect_playlist_channels(path: str):
    exact_map: dict[str, str] = {}
    base_map: dict[str, str] = {}
    name_map: dict[str, str] = {}

    if not os.path.isfile(path):
        return exact_map, base_map, name_map

    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            if not line.startswith("#EXTINF"):
                continue
            m = TVG_ID_RE.search(line)
            if not m or not m.group(1).strip():
                continue
            tvg_id = m.group(1).strip()
            exact_map[tvg_id.lower()] = tvg_id
            base_map[strip_at_suffix(tvg_id)] = tvg_id

            comma_idx = line.rfind(",")
            if comma_idx != -1:
                disp = normalize_name(line[comma_idx + 1:].strip())
                if len(disp) >= 3 and disp not in name_map:
                    name_map[disp] = tvg_id

    return exact_map, base_map, name_map


def main() -> None:
    exact_map, base_map, name_map = collect_playlist_channels(M3U_PATH)
    print(f"Indexed {len(exact_map)} tvg-ids and {len(name_map)} channel names from {M3U_PATH}")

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
            with urllib.request.urlopen(req, timeout=35, context=ctx) as resp:
                raw_bytes = resp.read()
            xml_bytes = gzip.decompress(raw_bytes) if url.endswith(".gz") else raw_bytes

            # Map this file's XMLTV channel ID -> our playlist's canonical tvg-id
            source_id_map: dict[str, str] = {}

            for _, elem in ET.iterparse(io.BytesIO(xml_bytes), events=("end",)):
                if elem.tag == "channel":
                    cid = (elem.attrib.get("id") or "").strip()
                    canonical = (
                        exact_map.get(cid.lower())
                        or base_map.get(strip_at_suffix(cid))
                    )
                    if not canonical:
                        for dn in elem.findall("display-name"):
                            norm = normalize_name((dn.text or "").strip())
                            if norm in name_map:
                                canonical = name_map[norm]
                                break

                    if canonical:
                        source_id_map[cid] = canonical
                        if canonical not in added_channels:
                            elem.attrib["id"] = canonical
                            tv_root.append(elem)
                            added_channels.add(canonical)
                        else:
                            elem.clear()
                    else:
                        elem.clear()

                elif elem.tag == "programme":
                    cid = (elem.attrib.get("channel") or "").strip()
                    canonical = (
                        source_id_map.get(cid)
                        or exact_map.get(cid.lower())
                        or base_map.get(strip_at_suffix(cid))
                    )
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

    for cid in json_schedule:
        json_schedule[cid].sort(key=lambda x: x[0])

    os.makedirs("playlists", exist_ok=True)

    xml_out = ET.tostring(tv_root, encoding="utf-8", xml_declaration=True)
    with gzip.open(OUT_XML_GZ, "wb") as f:
        f.write(xml_out)

    with open(OUT_JSON, "w", encoding="utf-8") as f:
        json.dump(json_schedule, f, separators=(",", ":"))

    total_progs = sum(len(v) for v in json_schedule.values())
    print(f"Saved {OUT_XML_GZ} & {OUT_JSON}: {len(json_schedule)} matched channels, {total_progs} programs.")


if __name__ == "__main__":
    main()
