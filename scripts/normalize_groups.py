import glob
import os
import re

GROUP_RE = re.compile(r'group-title="([^"]*)"')
COUNTRY_ATTR_RE = re.compile(r'tvg-country="([^"]*)"')
ID_COUNTRY_RE = re.compile(r'tvg-id="[^"]*\.([a-zA-Z]{2})(?:@|")')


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


def normalize_m3u(filepath: str) -> None:
    with open(filepath, "r", encoding="utf-8", errors="ignore") as f:
        lines = [line.rstrip("\r\n") for line in f]

    header = "#EXTM3U"
    top_4k = []
    top_1080p = []
    top_sports = []
    country_entries = []

    current_extinf = None
    extra_lines = []

    for line in lines:
        if not line.strip():
            continue
        if line.startswith("#EXTM3U"):
            header = line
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
            category = map_category(raw_group_str)
            res = infer_resolution(name)

            # 1. Generic top-level groups (no country filter)
            if res == "4K":
                top_4k.append((name.lower(), set_group_title(current_extinf, "★ All 4K"), extra_lines, line))
            elif res == "1080p":
                top_1080p.append((name.lower(), set_group_title(current_extinf, "★ All 1080p"), extra_lines, line))

            if category == "Sports":
                top_sports.append((name.lower(), set_group_title(current_extinf, "★ All Sports"), extra_lines, line))

            # 2. Country-specific group
            country_group = f"{country} | {category} | {res}"
            country_entries.append(
                (country_group, name.lower(), set_group_title(current_extinf, country_group), extra_lines, line)
            )

            current_extinf = None
            extra_lines = []

    # Sort each bucket alphabetically by channel name (and country bucket by group then name)
    top_4k.sort(key=lambda x: x[0])
    top_1080p.sort(key=lambda x: x[0])
    top_sports.sort(key=lambda x: x[0])
    country_entries.sort(key=lambda x: (x[0], x[1]))

    with open(filepath, "w", encoding="utf-8") as f:
        f.write(header + "\n")

        # Write generic top-level groups first
        for bucket in (top_4k, top_1080p, top_sports):
            for _, extinf, extras, url in bucket:
                f.write(extinf + "\n")
                for ex in extras:
                    f.write(ex + "\n")
                f.write(url + "\n")

        # Write country-specific groups after
        for _, _, extinf, extras, url in country_entries:
            f.write(extinf + "\n")
            for ex in extras:
                f.write(ex + "\n")
            f.write(url + "\n")


if __name__ == "__main__":
    for m3u_file in glob.glob("playlists/*.m3u") + glob.glob("docs/playlists/*.m3u"):
        if os.path.isfile(m3u_file):
            normalize_m3u(m3u_file)
            print(f"Normalized: {m3u_file}")
