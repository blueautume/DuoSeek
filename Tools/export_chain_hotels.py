#!/usr/bin/env python3
"""Build chain-hotels.json offline from a matched directory and map snapshot.

Run python3 Tools/export_chain_hotels.py /path/to/九集团门店与微信入口 [--check].
The existing hotels.json owns the ji: IDs, including any locally enriched data.
"""

import argparse
from collections import Counter
import json
from pathlib import Path
import re
from urllib.parse import urlsplit


RESOURCES = Path(__file__).resolve().parents[1] / "DuoSeek" / "Resources"
OUTPUT = RESOURCES / "chain-hotels.json"
GROUPS = {
    "hworld": "华住", "jinjiang": "锦江", "bth": "首旅如家", "dossen": "东呈",
    "hilton": "希尔顿", "ihg": "洲际", "marriott": "万豪", "accor": "雅高",
    "wyndham": "温德姆",
}
BRAND_NAMES = {
    "jinjiang": {"凯里亚德（中国）": "凯里亚德", "欧暇•地中海": "欧暇·地中海", "麗枫": "丽枫"},
    "bth": {"如家商旅(金标)": "如家商旅（金标）", "驿居(金牌)": "驿居（金牌）",
            "万信酒店": "万信", "驿禾酒店": "驿禾", "华驿": "华驿酒店"},
    "ihg": {"Atwell Suites": "筑格", "Garner": "佳阁", "洲际集团合作酒店": "其他品牌"},
    "accor": {"雅高合作酒店": "其他品牌"},
    "marriott": {"DesignHotels": "Design Hotels"},
    "wyndham": {"TRYP": "爵怡温德姆"},
}
# Strip common brand words only for testing whether the title distinguishes a branch.
WYNDHAM_GENERIC = re.compile(
    r"Ramada|Plaza|Wyndham|Super 8|Hotel|Garden|Howard Johnson|Days|Grand|Inn|Suites?|"
    r"Encore|La Quinta|Microtel|Wingate|Baymont|Hawthorn|by|酒店|饭店|餐厅|由|号|[\s,.·]",
    re.I,
)


def clean(value):
    return " ".join((value or "").split())


def brand_key(source):
    group = source["id"].split(":")[0]
    if GROUPS[group] != source["group"]:
        raise ValueError(f"Group mismatch: {source['id']}")
    name = clean(source["brand"]) or "其他品牌"
    if group == "wyndham" and re.match(r"[\u4e00-\u9fff]", name):
        # Bilingual labels such as "速8 Super 8".
        name = name.split()[0]
    return group + ":" + BRAND_NAMES.get(group, {}).get(name, name)


def display_name(source, repeated_names):
    name = clean(source["name"])
    if source["group"] == "首旅如家":
        name = name.replace("(", "（").replace(")", "）").replace("YUNlK", "YUNIK")
        name = re.sub(r"^如家旗下[\s一–—－-]*", "", name)
        name = re.sub(r"^如家\.?NEO", "如家·neo", name, flags=re.I)
        # Only a branded prefix is a separator. Keep hyphens inside branch names.
        prefix = clean(source["brand"]).replace("(", "（").replace(")", "）")
        if prefix:
            prefix = re.sub("酒店$", "", prefix)
            name = re.sub(r"^((?:UP)?" + re.escape(prefix) + r"(?:酒店)?)\s*[-–—－]\s*", r"\1 ", name)
    elif source["group"] == "洲际":
        name = re.sub(r"^Independent \(SPHC\)\s*", "", name)
    elif source["group"] == "温德姆":
        # Some translated titles consist of the brand alone, or a mistranslation
        # like '餐厅'. Use the supplied property-specific English alternative.
        english = clean(source.get("nameEn"))
        branch = WYNDHAM_GENERIC.sub("", name)
        generic = len(branch) < 2 or branch == source["prefecture"].rstrip("市")
        if english and (generic or name in repeated_names or re.search(r"(餐厅|导演| 著)$", name)):
            name = english
    return name


def channel(source):
    result = {"brand": brand_key(source)}
    if source.get("hotelId"):
        result["hotelId"] = source["hotelId"]
    page = source.get("url") or source.get("alternateUrl")
    if page:
        url = urlsplit(page)
        if url.scheme != "https" or not url.hostname:
            raise ValueError(f"Invalid hotel URL: {source['id']}")
        result["url"] = page
    wechat = source.get("wechat") or {}
    if source["group"] == "希尔顿" and wechat.get("type") == "link":
        if not wechat["url"].startswith("https://digital.hilton.com.cn/mp/t#"):
            raise ValueError(f"Unexpected WeChat link: {source['id']}")
        result["wechatURL"] = wechat["url"]
    return result


def phone_numbers(value):
    """Separate dial targets without inventing missing area codes."""
    value = re.sub(r"[－—–\\-]+", "-", value)
    value = re.sub(r"(\d{7,8})\s+(?=\d{10,}|0\d{2,3}-)", r"\1,", value)
    numbers = []
    for number in re.split(r"[,，;；、/]|外线", value):
        number = number.replace(" ", "")
        if number in ("", "0"):
            continue
        # Some directory entries include both the country and local dial prefixes.
        number = re.sub(r"^\+86(?:\+86|86(?=\d{10}))", "+86", number)
        number = re.sub(r"^\+0?86(-?)0(?=\d{2,3}-?\d{7,8}$)", r"+86\1", number)
        number = re.sub(r"^0\d{2,3}-(1[3-9]\d{9})$", r"\1", number)
        number = re.sub(r"^(0\d{2,3}-\d{7,8})-(\d{1,4})$", r"\1转\2", number)
        number = re.sub(r"^(0\d{2}-\d{8})(1[3-9]\d{9})$", r"\1,\2", number)
        numbers.append(number)
    return ",".join(dict.fromkeys(numbers))


def hotel(place, sources, repeated_names):
    city = clean(place["prefecture"])
    province = clean(place["province"])
    district = clean(place["district"])
    if district in (province, city, city.rstrip("市")):
        district = ""
    address = clean(place["address"])
    if not address or address in (province, city, district):
        address = "".join(dict.fromkeys((province, city, district)))

    if place["crs"] == "WGS-84":
        lat, lon = place["latitude"], place["longitude"]
    elif not place["crs"] and place["latitude"] is None and place["longitude"] is None:
        lat, lon = place["rawLatitude"], place["rawLongitude"]
    else:
        raise ValueError(f"Unexpected coordinates: {place['id']}")
    if not (0 < lat < 90 and 0 < lon < 180):
        raise ValueError(f"Invalid coordinates: {place['id']}")

    channels = [channel(s) for s in sources]
    result = {
        "id": place["id"], "name": display_name(sources[0], repeated_names),
        "brand": brand_key(place), "city": city, "address": address,
        "latitude": lat, "longitude": lon,
    }
    if not all(result.values()) or channels[0]["brand"] != result["brand"]:
        raise ValueError(f"Missing fields or primary channel mismatch: {place['id']}")
    if province:
        result["province"] = province
    if district:
        result["district"] = district
    phone = phone_numbers(clean(place.get("phone")) or next(
        (clean(s["phone"]) for s in sources if s.get("phone")), ""))
    if phone:
        result["phone"] = phone
    if not place["crs"]:
        result["approximate"] = True
    result["channels"] = channels
    return result


def build(directory, candidates, original):
    if directory["asOf"] != candidates["asOf"]:
        raise ValueError("The hotel and map snapshots have different dates")
    sources = {s["id"]: s for s in directory["hotels"]}
    places = candidates["places"]
    original_ids = {s["id"] for s in original["hotels"]}
    if len(sources) != len(directory["hotels"]) or len(original_ids) != len(original["hotels"]):
        raise ValueError("Duplicate source hotel IDs")
    if len(places) != candidates["count"] or len(sources) != directory["hotelCount"]:
        raise ValueError("Incomplete input snapshot")
    names = Counter(clean(p["name"]) for p in places if p["group"] == "温德姆")
    repeated_names = {name for name, count in names.items() if count > 1}
    ji_ids = {key for key in original_ids if key.startswith("ji:")}
    seen = set()
    hotels = []
    for place in places:
        key = place["id"]
        ids = place["channelIds"]
        if key in original_ids or key not in ids or seen.intersection(ids) or len(ids) != len(set(ids)):
            raise ValueError(f"Duplicate or missing channel: {key}")
        seen.update(ids)
        ordered = [sources[key]] + [sources[k] for k in ids if k != key]
        if any(s["placeId"] != key for s in ordered):
            raise ValueError(f"Invalid channel mapping: {key}")
        if any(s["group"] == "华住" and s["brand"] == "全季" for s in ordered):
            original_id = "ji:" + ordered[0]["hotelId"]
            if len(ids) != 1 or original_id not in ji_ids:
                raise ValueError(f"Unmatched or multi-channel JI hotel: {key}")
            ji_ids.remove(original_id)
            continue
        hotels.append(hotel(place, ordered, repeated_names))
    if ji_ids:
        raise ValueError(f"Unmatched original JI hotels: {sorted(ji_ids)[:10]}")
    if seen != {key for key, source in sources.items() if source.get("placeId")}:
        raise ValueError("Map snapshot does not cover all mapped hotel channels")
    return hotels


def compact(value):
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path)
    parser.add_argument("--check", action="store_true", help="Verify the resource without writing")
    args = parser.parse_args()
    directory = json.loads((args.snapshot / "01_酒店目录.json").read_bytes())
    candidates = json.loads((args.snapshot / "02_地图候选.json").read_bytes())
    original = json.loads((RESOURCES / "hotels.json").read_bytes())
    hotels = build(directory, candidates, original)
    header = '{"fetchedAt":' + compact(candidates["asOf"]) + ',"hotels":[\n'
    data = (header + ",\n".join(map(compact, hotels)) + "\n]}\n").encode("utf-8")
    if args.check:
        if OUTPUT.read_bytes() != data:
            raise SystemExit(f"Stale resource: {OUTPUT}")
    else:
        OUTPUT.write_bytes(data)
    channels = [ch for h in hotels for ch in h["channels"]]
    print(f"{len(hotels)} new hotels, {len(original['hotels']) + len(hotels)} total, "
          f"{len(channels)} channels, {sum('approximate' in h for h in hotels)} approximate, "
          f"{sum('wechatURL' in ch for ch in channels)} Hilton WeChat links")
    print(dict(Counter(h["id"].split(":")[0] for h in hotels)))


if __name__ == "__main__":
    main()
