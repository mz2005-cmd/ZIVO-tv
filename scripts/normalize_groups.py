import glob
import json
import os
import re

GROUP_RE = re.compile(r'group-title="([^"]*)"')
COUNTRY_ATTR_RE = re.compile(r'tvg-country="([^"]*)"')
ID_COUNTRY_RE = re.compile(r'tvg-id="[^"]*\.([a-zA-Z]{2})(?:@|")')

RES_RANK = {"4K": 0, "1080p": 1, "HD": 2, "SD": 3, "Auto": 4}

# Major US markets: call signs (word-boundary matched) + city keywords
US_CITY_MARKERS = {
    "Washington DC": {
        "calls": ("WJLA", "WTTG", "WRC", "WUSA", "WDCW", "WDCA", "WETA", "WHUT", "WFDC", "WZDC"),
        "keywords": ("WASHINGTON DC", "WASHINGTON, DC", "WASHINGTON D.C", "DC NEWS NOW"),
    },
    "New York": {
        "calls": ("WABC", "WNBC", "WCBS", "WNYW", "WPIX", "WNET", "WWOR"),
        "keywords": ("NEW YORK", "NYC"),
    },
    "Los Angeles": {
        "calls": ("KABC", "KNBC", "KCBS", "KTTV", "KTLA", "KCAL", "KCET"),
        "keywords": ("LOS ANGELES",),
    },
    "Chicago": {
        "calls": ("WLS", "WMAQ", "WBBM", "WFLD", "WGN", "WTTW"),
        "keywords": ("CHICAGO",),
    },
    "Philadelphia": {
        "calls": ("WPVI", "WCAU", "KYW", "WTXF", "WPHL", "WHYY"),
        "keywords": ("PHILADELPHIA", "PHILLY"),
    },
    "Dallas": {
        "calls": ("WFAA", "KXAS", "KTVT", "KDFW", "KDAF", "KERA"),
        "keywords": ("DALLAS", "DFW", "FORT WORTH"),
    },
    "Houston": {
        "calls": ("KTRK", "KPRC", "KHOU", "KRIV", "KIAH", "KUHT"),
        "keywords": ("HOUSTON",),
    },
    "Atlanta": {
        "calls": ("WSB", "WXIA", "WANF", "WAGA", "WUPA", "WPBA"),
        "keywords": ("ATLANTA",),
    },
    "Boston": {
        "calls": ("WCVB", "WBTS", "WBZ", "WFXT", "WLVI", "WGBH"),
        "keywords": ("BOSTON",),
    },
    "San Francisco": {
        "calls": ("KGO", "KNTV", "KPIX", "KTVU", "KRON", "KQED"),
        "keywords": ("SAN FRANCISCO", "BAY AREA"),
    },
    "Miami": {
        "calls": ("WPLG", "WTVJ", "WFOR", "WSVN", "WSFL", "WPBT"),
        "keywords": ("MIAMI", "FT LAUDERDALE"),
    },
    "Seattle": {
        "calls": ("KOMO", "KING", "KIRO", "KCPQ", "KSTW", "KCTS"),
        "keywords": ("SEATTLE",),
    },
    "Phoenix": {
        "calls": ("KNXV", "KPNX", "KPHO", "KSAZ", "KASW", "KAET"),
        "keywords": ("PHOENIX",),
    },
    "Detroit": {
        "calls": ("WXYZ", "WDIV", "WWJ", "WJBK", "WKBD", "WTVS"),
        "keywords": ("DETROIT",),
    },
    "Denver": {
        "calls": ("KMGH", "KUSA", "KCNC", "KDVR", "KWGN", "KRMA"),
        "keywords": ("DENVER",),
    },
}

US_CITY_REGEXES = {
    city: re.compile(
        r"\b(?:" + "|".join(re.escape(c) for c in data["calls"]) + r")\b"
    )
    for city, data in US_CITY_MARKERS.items()
}


def load_latencies() -> dict[str, int]:
    for path in ("playlists/latencies.json", "docs/playlists/latencies.json"):
        if os.path.isfile(path):
            try:
                with open(path, "r", encoding="utf-8") as f:
                    return json.load(f)
            except Exception:
                return {}
    return {}


def infer_country(name: str, group: str, fallback: str) -> str:
    s = f"{group.upper()} {name.upper()}"
    if any(k in s for k in ("US|", "USA", "US:")) or s.startswith("US "):
        return "US"
    if any(k in s for k in ("UK|", "UK:")) or s.startswith("UK "):
        return "UK"
    if any(k in s for k in ("CA|", "CANADA", "CA:")) or s.startswith("CA "):
        return "CA"
    if any(k in s for k in ("PK|", "PAKISTAN", "PK:")):
        return "PK"
    if any(k in s for k in ("IN|", "INDIA", "IN:")):
        return "IN"
    if any(k in s for k in ("AR|", "ARAB", "SA|", "UAE")):
        return "AR"
    if any(k in s for k in ("TR|", "TURK")):
        return "TR"
    if any(k in s for k in ("ES|", "SPAIN", "LATINO")):
        return "ES"
    if any(k in s for k in ("FR|", "FRANCE")):
        return "FR"
    if any(k in s for k in ("DE|", "GERMAN")):
        return "DE"
    return fallback if fallback else "OTHER"


def infer_us_city(name: str, group: str, country: str) -> str | None:
    if country != "US":
        return None
    text = f"{name.upper()} {group.upper()}"
    for city, data in US_CITY_MARKERS.items():
        if US_CITY_REGEXES[city].search(text):
            return city
        if any(kw in text for kw in data["keywords"]):
            return city
    return None


def infer_language(name: str, group: str, country: str) -> str:
    s = f"{group.lower()} {name.lower()}"
    if "urdu" in s or country == "PK":
        return "Urdu"
    if "arab" in s or country in ("AR", "SA", "EG", "AE", "QA", "KW"):
        return "Arabic"
    if "hindi" in s or "punjabi" in s or country == "IN":
        return "Hindi"
    if "spanish" in s or "latino" in s or country == "ES":
        return "Spanish"
    if "french" in s or country == "FR":
        return "French"
    if "turk" in s or country == "TR":
        return "Turkish"
    if "eng" in s or country in ("US", "UK", "CA", "AU"):
        return "English"
    return "Other"


def map_category(raw_group: str) -> str:
    g = raw_group.lower()
    if any(k in g for k in ("kid", "animation", "cartoon")):
        return "Kids"
    if any(k in g for k in ("movie", "cinema", "film", "vod")):
        return "Movies"
    if any(k in g for k in ("sport", "cricket", "football", "nfl", "nba", "ppv")):
        return "Sports"
    if "news" in g:
        return "News"
    if "music" in g:
        return "Music"
    return "Entertainment"


def infer_resolution(name: str) -> str:
    u = name.upper()
    if any(k in u for k in ("4K", "UHD", "2160")):
        return "4K"
    if any(k in u for k in ("FHD", "1080")):
        return "1080p"
    if any(k in u for k in ("HD", "720")):
        return "HD"
    if any(k in u for k in ("SD", "480")):
        return "SD"
    return "Auto"


def set_group_title(extinf: str, new_group: str) -> str:
    if GROUP_RE.search(extinf):
        return GROUP_RE.sub(f'group-title="{new_group}"', extinf, count=1)
    return extinf.replace(",", f' group-title="{new_group}",', 1)


def normalize_m3u(filepath: str, latencies: dict[str, int]) -> None:
    with open(filepath, "r", encoding="utf-8", errors="ignore") as f:
        lines = [line.rstrip("\r\n") for line in f]

        header = '#EXTM3U x-tvg-url="https://mz2005-cmd.github.io/ZIVO-tv/playlists/epg.xml.gz" url-tvg="https://mz2005-cmd.github.io/ZIVO-tv/playlists/epg.xml.gz"'

    # Numbered prefixes guarantee top placement in BOTH Playlist Order and A-Z Sort
    top_buckets = {
        "01 ★ All 4K": [],
        "02 ★ All 1080p": [],
        "03 ★ All Sports": [],
        "04 ★ All Movies": [],
        "05 ★ All Kids": [],
        "06 ★ All Entertainment": [],
        "07 ★ All News": [],
        "08 ★ All Music": [],
        "09 ★ All US": [],
        "10 ★ US Local | Washington DC": [],
        "11 ★ All English": [],
        "12 ★ All Urdu": [],
        "13 ★ All Arabic": [],
        "14 ★ All Pakistan/India": [],
    }
    us_city_entries = []
    country_entries = []

    current_extinf = None
    extra_lines = []

    for line in lines:
        if not line.strip():
            continue
        if line.startswith("#EXTM3U"):
            continue
        elif line.startswith("#EXTINF"):
            current_extinf = line
            extra_lines = []
        elif line.startswith("#"):
            if current_extinf is not None:
                extra_lines.append(line)
        elif current_extinf is not None:
            raw_group = GROUP_RE.search(current_extinf)
            raw_group_str = raw_group.group(1).strip() if raw_group else ""

            attr_c = COUNTRY_ATTR_RE.search(current_extinf)
            id_c = ID_COUNTRY_RE.search(current_extinf)
            fallback_c = (
                attr_c.group(1).strip().upper()
                if attr_c and attr_c.group(1).strip()
                else (id_c.group(1).strip().upper() if id_c else "")
            )

            comma_idx = current_extinf.rfind(",")
            name = current_extinf[comma_idx + 1:].strip() if comma_idx != -1 else "Unknown"

            country = infer_country(name, raw_group_str, fallback_c)
            us_city = infer_us_city(name, raw_group_str, country)
            language = infer_language(name, raw_group_str, country)
            category = map_category(raw_group_str)
            res = infer_resolution(name)
            latency_ms = latencies.get(line, 9999)

            # Sort order inside every group: Resolution -> Fastest Response (ms) -> Title (A-Z)
            sort_key = (RES_RANK.get(res, 4), latency_ms, name.lower())

            # 1. Global Resolution Presets
            if res == "4K":
                top_buckets["01 ★ All 4K"].append((sort_key, set_group_title(current_extinf, "01 ★ All 4K"), extra_lines, line))
            elif res == "1080p":
                top_buckets["02 ★ All 1080p"].append((sort_key, set_group_title(current_extinf, "02 ★ All 1080p"), extra_lines, line))

            # 2. Global Category Presets (no country filter)
            category_bucket_map = {
                "Sports": "03 ★ All Sports",
                "Movies": "04 ★ All Movies",
                "Kids": "05 ★ All Kids",
                "Entertainment": "06 ★ All Entertainment",
                "News": "07 ★ All News",
                "Music": "08 ★ All Music",
            }
            cat_bucket = category_bucket_map.get(category)
            if cat_bucket:
                top_buckets[cat_bucket].append((sort_key, set_group_title(current_extinf, cat_bucket), extra_lines, line))

            # 3. Global Region / Local DC / Language Presets
            if country == "US":
                top_buckets["09 ★ All US"].append((sort_key, set_group_title(current_extinf, "09 ★ All US"), extra_lines, line))
            if us_city == "Washington DC":
                top_buckets["10 ★ US Local | Washington DC"].append(
                    (sort_key, set_group_title(current_extinf, "10 ★ US Local | Washington DC"), extra_lines, line)
                )
            if language == "English":
                top_buckets["11 ★ All English"].append((sort_key, set_group_title(current_extinf, "11 ★ All English"), extra_lines, line))
            if language == "Urdu":
                top_buckets["12 ★ All Urdu"].append((sort_key, set_group_title(current_extinf, "12 ★ All Urdu"), extra_lines, line))
            if language == "Arabic":
                top_buckets["13 ★ All Arabic"].append((sort_key, set_group_title(current_extinf, "13 ★ All Arabic"), extra_lines, line))
            if country in ("PK", "IN"):
                top_buckets["14 ★ All Pakistan/India"].append((sort_key, set_group_title(current_extinf, "14 ★ All Pakistan/India"), extra_lines, line))

            # 4. Major US City Local Groups (e.g. US Local | New York, US Local | Chicago)
            if us_city is not None:
                city_group = f"US Local | {us_city}"
                us_city_entries.append(
                    (city_group, sort_key, set_group_title(current_extinf, city_group), extra_lines, line)
                )

            # 5. Consolidated Country | Category group
            country_group = f"{country} | {category}"
            country_entries.append(
                (country_group, sort_key, set_group_title(current_extinf, country_group), extra_lines, line)
            )

            current_extinf = None
            extra_lines = []

    with open(filepath, "w", encoding="utf-8") as f:
        f.write(header + "\n")

        # Write top-level preset groups in exact numbered order
        for _, bucket in top_buckets.items():
            bucket.sort(key=lambda x: x[0])
            for _, extinf, extras, url in bucket:
                f.write(extinf + "\n")
                for ex in extras:
                    f.write(ex + "\n")
                f.write(url + "\n")

        # Write US Local | <City> groups
        us_city_entries.sort(key=lambda x: (x[0], x[1]))
        for _, _, extinf, extras, url in us_city_entries:
            f.write(extinf + "\n")
            for ex in extras:
                f.write(ex + "\n")
            f.write(url + "\n")

        # Write consolidated Country | Category groups
        country_entries.sort(key=lambda x: (x[0], x[1]))
        for _, _, extinf, extras, url in country_entries:
            f.write(extinf + "\n")
            for ex in extras:
                f.write(ex + "\n")
            f.write(url + "\n")


if __name__ == "__main__":
    latencies = load_latencies()
    print(f"Loaded {len(latencies)} stream latency measurements.")
    for m3u_file in glob.glob("playlists/*.m3u") + glob.glob("docs/playlists/*.m3u"):
        if os.path.isfile(m3u_file):
            normalize_m3u(m3u_file, latencies)
            print(f"Normalized: {m3u_file}")
