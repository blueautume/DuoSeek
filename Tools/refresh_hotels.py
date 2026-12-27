#!/usr/bin/env python3
"""Package Atour and JI snapshots. --fetch refreshes only the Atour input.

No account, token, map API key, or third-party Python packages are required.
The existing source data is never overwritten. The app bundle is replaced only
after all cities and coordinates validate; the prior bundle is archived first.
"""

from __future__ import annotations

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timedelta
from hashlib import sha256
import json
import math
from pathlib import Path
import re
import subprocess
import time
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "DuoSeek/Resources/hotels.json"
BASE = "https://api2.yaduo.com/atourlife/"
SOURCE_URL = "https://mobile.yaduo.com/atour/hotel"
JI_SOURCE_URL = "https://hrewards.huazhu.com/hotel"
JI_SNAPSHOT = "2026-12-27"
JI_SHA256 = "2b3421afc9e1cf39e36942730ab7e2fbf08e830efa59123d607d21be5749a3f4"
COMMON = {"channelId": 3000001, "appVer": "3.31.0", "platType": 3}
COORDINATE_EVIDENCE_URL = (
    "https://oss-front-code-prod-c.yaduo.com/fe-wechat/prod/20261015164103/"
    "static/js/28.9bebbba5e7629d5dd16e.js"
)
PROVINCES = {
    11: "北京市", 12: "天津市", 13: "河北省", 14: "山西省", 15: "内蒙古自治区",
    21: "辽宁省", 22: "吉林省", 23: "黑龙江省", 31: "上海市", 32: "江苏省",
    33: "浙江省", 34: "安徽省", 35: "福建省", 36: "江西省", 37: "山东省",
    41: "河南省", 42: "湖北省", 43: "湖南省", 44: "广东省", 45: "广西壮族自治区",
    46: "海南省", 50: "重庆市", 51: "四川省", 52: "贵州省", 53: "云南省",
    54: "西藏自治区", 61: "陕西省", 62: "甘肃省", 63: "青海省", 64: "宁夏回族自治区",
    65: "新疆维吾尔自治区",
}
KEEP = ("chainId", "name", "cityName", "chainArea", "address", "telephone", "longitude", "latitude")


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def json_bytes(value) -> bytes:
    return (json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode("utf-8")


def clean(value) -> str | None:
    return re.sub(r"\s+", " ", value or "").strip() or None


def brand_for(name: str) -> str:
    # Legacy catalogue key for A.T.HOUSE. Do not assign unrelated new brands to it.
    if "嘉邸" in name or re.search(r"A\.?T\.?HOUSE", name, re.IGNORECASE):
        return "other"
    if "见野" in name:
        return "nature"
    if "萨和" in name:
        return "savhe"
    if "轻居" in name:
        return "light"
    if re.search(r"亚朵\s*[sＳ]", name, flags=re.IGNORECASE):
        return "atourS"
    if re.search(r"亚朵\s*[xＸ]", name, flags=re.IGNORECASE):
        return "atourX"
    if "亚朵" in name:
        return "atour"
    raise ValueError(f"Unrecognized Atour brand: {name}")


def _latitude_delta(x: float, y: float) -> float:
    value = -100 + 2 * x + 3 * y + .2 * y * y + .1 * x * y + .2 * math.sqrt(abs(x))
    value += (20 * math.sin(6 * x * math.pi) + 20 * math.sin(2 * x * math.pi)) * 2 / 3
    value += (20 * math.sin(y * math.pi) + 40 * math.sin(y / 3 * math.pi)) * 2 / 3
    return value + (160 * math.sin(y / 12 * math.pi) + 320 * math.sin(y * math.pi / 30)) * 2 / 3


def _longitude_delta(x: float, y: float) -> float:
    value = 300 + x + 2 * y + .1 * x * x + .1 * x * y + .1 * math.sqrt(abs(x))
    value += (20 * math.sin(6 * x * math.pi) + 20 * math.sin(2 * x * math.pi)) * 2 / 3
    value += (20 * math.sin(x * math.pi) + 40 * math.sin(x / 3 * math.pi)) * 2 / 3
    return value + (150 * math.sin(x / 12 * math.pi) + 300 * math.sin(x / 30 * math.pi)) * 2 / 3


def wgs84_to_gcj02(latitude: float, longitude: float) -> tuple[float, float]:
    """Common mainland GCJ approximation; unchanged outside mainland bounds."""
    if not (72.004 <= longitude <= 137.8347 and .8293 <= latitude <= 55.8271):
        return latitude, longitude
    a, eccentricity = 6378245.0, .00669342162296594323
    radians = latitude / 180 * math.pi
    magic = 1 - eccentricity * math.sin(radians) ** 2
    root = math.sqrt(magic)
    d_latitude = _latitude_delta(longitude - 105, latitude - 35)
    d_longitude = _longitude_delta(longitude - 105, latitude - 35)
    d_latitude = d_latitude * 180 / ((a * (1 - eccentricity) / (magic * root)) * math.pi)
    d_longitude = d_longitude * 180 / (a / root * math.cos(radians) * math.pi)
    return latitude + d_latitude, longitude + d_longitude


def gcj02_to_wgs84(latitude: float, longitude: float) -> tuple[float, float]:
    """Iteratively invert the approximation, rather than subtracting once."""
    guess_latitude, guess_longitude = latitude, longitude
    for _ in range(12):
        projected_latitude, projected_longitude = wgs84_to_gcj02(guess_latitude, guess_longitude)
        d_latitude = projected_latitude - latitude
        d_longitude = projected_longitude - longitude
        guess_latitude -= d_latitude
        guess_longitude -= d_longitude
        if max(abs(d_latitude), abs(d_longitude)) < 1e-10:
            break
    return round(guess_latitude, 8), round(guess_longitude, 8)


def post(route: str, fields: dict):
    body = urlencode({**COMMON, **fields})
    process = subprocess.run(
        ["curl", "-fsS", "--max-time", "25", "-X", "POST", BASE + route, "--data", body],
        capture_output=True, text=True, check=True,
    )
    value = json.loads(process.stdout)
    if value.get("retcode") != 0:
        raise ValueError(f"Official API returned {value.get('retcode')}")
    return value["result"]


def fetch_official():
    now = datetime.now(ZoneInfo("Asia/Shanghai"))
    query = {"beginDate": now.date().isoformat(), "endDate": (now.date() + timedelta(days=1)).isoformat()}
    cities = post("city/listOfChain", {"activeId": "", "activitySource": "", "token": ""})["cityList"]
    if not cities or len({str(c["cityId"]) for c in cities}) != len(cities):
        raise ValueError("Official city directory is empty or contains duplicate city IDs")
    unique, statuses, conflicts = {}, [], []

    def read_city(city):
        error = ""
        for attempt in range(3):
            try:
                rows = post("chain/cityChainList", {**query, "cityName": city["cityName"], "longitude": "", "latitude": ""})
                if not isinstance(rows, list):
                    raise ValueError("Expected an unpaginated hotel list; API schema may have changed")
                time.sleep(.25)
                return {"cityId": city["cityId"], "cityName": city["cityName"], "success": True,
                        "hotelCount": len(rows)}, [{key: row.get(key) for key in KEEP} for row in rows]
            except Exception as exception:
                error = str(exception)
                time.sleep(1 + attempt)
        return {"cityId": city["cityId"], "cityName": city["cityName"], "success": False, "error": error}, []

    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = [pool.submit(read_city, city) for city in cities]
        for future in as_completed(futures):
            status, hotels = future.result()
            statuses.append(status)
            for hotel in hotels:
                identifier = str(hotel["chainId"])
                if identifier not in unique:
                    unique[identifier] = hotel
                    continue
                first = unique[identifier]
                for key, value in hotel.items():
                    if value in (None, ""):
                        continue
                    if first.get(key) in (None, ""):
                        first[key] = value
                    elif first[key] != value:
                        conflicts.append({"id": identifier, "field": key})
            if len(statuses) % 25 == 0 or len(statuses) == len(cities):
                print(f"{len(statuses)}/{len(cities)} cities, {len(unique)} unique hotels", flush=True)
    report = {"fetchedAt": datetime.now(ZoneInfo("Asia/Shanghai")).isoformat(), "cities": statuses,
              "queriedCityCount": len(cities), "queryDates": query, "conflicts": conflicts,
              "pagination": "The current public frontend requests one list per city with no page/pageSize, and the API returns a list without paging metadata."}
    destination = ROOT / "data/app-refresh" / now.strftime("%Y-%m-%d_%H%M%S")
    destination.mkdir(parents=True, exist_ok=True)
    (destination / "collection-report.json").write_bytes(json_bytes(report))
    (destination / "cities.json").write_bytes(json_bytes(cities))
    (destination / "official-hotels.json").write_bytes(json_bytes(list(unique.values())))
    if any(not status["success"] for status in statuses) or conflicts:
        raise ValueError(f"Incomplete/conflicting official refresh; old app bundle kept. See {destination}")
    return list(unique.values()), cities, report


def reviewed_snapshot():
    folder = ROOT / "data/verification/2026-11-09_162455"
    official, cities, report = (read(folder / name) for name in ("official-hotels.json", "cities.json", "verification-report.json"))
    if not report["complete"] or report["failedCities"] or report["officialConflicts"]:
        raise ValueError("Reviewed source verification is incomplete")
    if len(official) != report["summary"]["officialCount"]:
        raise ValueError("Reviewed official count does not match its report")
    processed = ROOT / "data/processed/hotels.json"
    if sha256(processed.read_bytes()).hexdigest() != report["localSha256"]:
        raise ValueError("Processed source changed since its reviewed verification")
    return official, cities, {"fetchedAt": report["completedAt"], "queriedCityCount": len(cities), "queryDates": report["queryDates"]}


def reviewed_ji(atour_hotels):
    folder = ROOT / "data/ji/processed" / JI_SNAPSHOT
    source = folder / "hotels.json"
    if sha256(source.read_bytes()).hexdigest() != JI_SHA256:
        raise ValueError("JI input changed since review; verify the new snapshot before packaging")
    rows, report = read(source), read(folder / "report.json")
    primary = report["destinations"]["primary"]
    if (report["snapshot"] != JI_SNAPSHOT or report["hotelStyle"] != 2
            or report["coordinateSystem"] != "WGS-84" or report["rejectedRows"] or report["conflicts"]
            or primary["incomplete"] or primary["unqueried"] or not rows
            or len(rows) != report["summary"]["uniqueHotels"]):
        raise ValueError("Incomplete or inconsistent JI snapshot")
    # Reuse the Atour city spelling only when province and name agree. County
    # and prefecture-level destinations are intentionally left distinct.
    cities = {(h["province"], h["city"]) for h in atour_hotels}
    hotels = []
    for row in rows:
        if row["brand"] != "ji" or row["id"] != "ji:" + row["hotelId"] or row["isOpening"] is not True:
            raise ValueError(f"Invalid JI listing {row['id']}")
        # The JI export already has WGS-84 coordinates. Never transform twice.
        hotel = {key: row[key] for key in (
            "id", "name", "brand", "province", "city", "district", "address", "latitude", "longitude",
            "sourceLatitude", "sourceLongitude", "phone", "phoneSource", "listingSource",
        )}
        province, city = hotel["province"], hotel["city"]
        if (province, city) not in cities and (province, city + "市") in cities:
            hotel["city"] += "市"
        hotels.append(hotel)
    stats = read(ROOT / "data/ji/official" / JI_SNAPSHOT / "requests.json")
    return hotels, {
        "id": "ji", "sourceName": "华住会全季酒店目录", "sourceURL": JI_SOURCE_URL,
        "fetchedAt": stats["lastRequestAt"], "hotelCount": len(hotels), "queryDates": report["queryDates"],
        "queriedCityCount": len(report["queries"]),
    }


def package(official, cities, report):
    previous = {row["id"]: row for row in read(ROOT / "data/processed/hotels.json")}
    provenance = read(ROOT / "data/processed/cleaning-report.json")
    phone_sources = {row["id"]: row["source"] for row in provenance["phoneSources"]}
    city_province = {row["cityName"]: PROVINCES[int(row["provinceId"])] for row in cities}
    city_province["晋中市"] = city_province.get("晋中平遥", "山西省")
    hotels = []
    for row in official:
        identifier, name = str(row["chainId"]), clean(row["name"])
        old = previous.get(identifier, {})
        city = clean(row["cityName"]) or old.get("city")
        province = city_province.get(city) or old.get("province")
        if not all((identifier, name, city, province, clean(row["address"]))):
            raise ValueError(f"Missing required official location field for {identifier}")
        source_latitude, source_longitude = row["latitude"], row["longitude"]
        if not all(type(v) in (int, float) and math.isfinite(v) for v in (source_latitude, source_longitude)):
            raise ValueError(f"Non-finite official coordinate for {identifier}")
        if not (18 <= source_latitude <= 54 and 73 <= source_longitude <= 135):
            raise ValueError(f"Unexpected mainland coordinate for {identifier}")
        latitude, longitude = gcj02_to_wgs84(source_latitude, source_longitude)
        roundtrip = wgs84_to_gcj02(latitude, longitude)
        if max(abs(roundtrip[0] - source_latitude), abs(roundtrip[1] - source_longitude)) > 1e-7:
            raise ValueError(f"Coordinate round trip failed for {identifier}")
        phone = clean(row["telephone"])
        phone_source = "official_directory" if phone else None
        # Historical phones are copied only for an unchanged official identity
        # and name. They remain explicitly identified as unverified local data.
        if not phone and old.get("name") == name and phone_sources.get(identifier) == "confirmed_local_match":
            phone, phone_source = old.get("phone"), "confirmed_local_match"
        area = (row.get("chainArea") or "").split("/", 1)
        hotels.append({
            "id": identifier, "name": name, "brand": brand_for(name), "province": province,
            "city": city, "district": clean(area[1]) if len(area) == 2 else None,
            "address": clean(row["address"]), "latitude": latitude, "longitude": longitude,
            "sourceLatitude": source_latitude, "sourceLongitude": source_longitude,
            "phone": phone, "phoneSource": phone_source,
        })
    hotels.sort(key=lambda hotel: int(hotel["id"]))
    if not hotels or len(hotels) != len({hotel["id"] for hotel in hotels}):
        raise ValueError("Empty bundle or duplicate official chain IDs")
    atour_source = {
        "id": "atour", "sourceName": "亚朵官方移动预订目录", "sourceURL": SOURCE_URL,
        "fetchedAt": report["fetchedAt"], "hotelCount": len(hotels), "queryDates": report["queryDates"],
        "queriedCityCount": report["queriedCityCount"], "coordinateEvidenceURL": COORDINATE_EVIDENCE_URL,
    }
    ji_hotels, ji_source = reviewed_ji(hotels)
    sources = [atour_source, ji_source]
    if OUTPUT.exists():
        prior = Counter("ji" if h["brand"] == "ji" else "atour" for h in read(OUTPUT)["hotels"])
        for source in sources:
            if source["hotelCount"] < prior[source["id"]] * .9:
                raise ValueError(f"{source['id']} directory shrank by >10%; inspect before replacing the bundle")
    hotels.extend(ji_hotels)
    return {
        "schemaVersion": 2, "sourceName": "亚朵与华住会官方酒店目录", "sourceURL": SOURCE_URL,
        "fetchedAt": max(s["fetchedAt"] for s in sources), "sources": sources,
        "coverage": "收录中国大陆亚朵旗下品牌及全季酒店，包含部分满房门店。未上架或暂停展示的门店可能未收录。",
        "coordinateSystem": "WGS-84", "sourceCoordinateSystem": "GCJ-02",
        "queriedCityCount": sum(s["queriedCityCount"] for s in sources),
        "hotelCount": len(hotels), "expectedHotelCount": len(hotels),
        "cityCount": len({hotel["city"] for hotel in hotels}),
        "brandCounts": dict(Counter(hotel["brand"] for hotel in hotels)),
        "notes": [
            "亚朵保留原 chainId，全季采用 ji: 加华住原始 hotelId。两份目录的日期与来源分别见 sources。",
            "亚朵旗下品牌按名称识别，全季按华住品牌代码 2 识别。",
            "官网未显式声明坐标系；官方前端直接用返回坐标绘制高德 AMap Marker，故推断为 GCJ-02。应用坐标通过近似算法迭代转换为 WGS-84，同时保留原始坐标，精度以实际地址为准。",
            "confirmed_local_match 和 historical_partial_match 均为历史电话，本次未重新验证。",
        ],
        "hotels": hotels,
    }


def validate_bundle(bundle):
    hotels = bundle["hotels"]
    if bundle["coordinateSystem"] != "WGS-84" or bundle["sourceCoordinateSystem"] != "GCJ-02":
        raise ValueError("Unexpected bundled coordinate systems")
    if not hotels or len(hotels) != bundle["hotelCount"] or len(hotels) != bundle["expectedHotelCount"]:
        raise ValueError("Bundled count does not match its completeness metadata")
    if len({row["id"] for row in hotels}) != len(hotels):
        raise ValueError("Duplicate bundled official hotel IDs")
    if dict(Counter(row["brand"] for row in hotels)) != bundle["brandCounts"]:
        raise ValueError("Bundled brand counts do not match metadata")
    if len({row["city"] for row in hotels}) != bundle["cityCount"]:
        raise ValueError("Bundled city count does not match metadata")
    counts = Counter("ji" if h["brand"] == "ji" else "atour" for h in hotels)
    sources = bundle["sources"]
    if (len(sources) != 2 or set(counts) != {"atour", "ji"}
            or {s["id"]: s["hotelCount"] for s in sources} != counts
            or {s["id"]: s["sourceURL"] for s in sources} != {"atour": SOURCE_URL, "ji": JI_SOURCE_URL}
            or any(not clean(s["sourceName"]) or not datetime.fromisoformat(s["fetchedAt"]).tzinfo for s in sources)
            or sum(s["queriedCityCount"] for s in sources) != bundle["queriedCityCount"]
            or max(s["fetchedAt"] for s in sources) != bundle["fetchedAt"]):
        raise ValueError("Incomplete or inconsistent catalog sources")
    brands = {"atour", "atourS", "atourX", "light", "nature", "savhe", "other", "ji"}
    for row in hotels:
        if row["brand"] not in brands:
            raise ValueError(f"Unknown brand for {row['id']}")
        for key in ("id", "name", "city", "province", "address"):
            if not isinstance(row[key], str) or not row[key].strip():
                raise ValueError(f"Missing bundled {key}")
        ji = row["brand"] == "ji"
        if row["id"].startswith("ji:") != ji or (ji and len(row["id"]) <= 3):
            raise ValueError(f"Invalid hotel ID namespace for {row['id']}")
        if ji and row.get("listingSource") not in ("list", "detail_only"):
            raise ValueError(f"Missing JI listing provenance for {row['id']}")
        phone_sources = ({"historical_partial_match", "huazhu_official_detail", "huazhu_same_day_pilot"}
                         if ji else {"confirmed_local_match", "official_directory"})
        if (row["phone"] is None and row["phoneSource"] is not None) or (
                row["phone"] is not None and (not clean(row["phone"]) or row["phoneSource"] not in phone_sources)):
            raise ValueError(f"Invalid phone provenance for {row['id']}")
        coords = [row[key] for key in ("latitude", "longitude", "sourceLatitude", "sourceLongitude")]
        if not all(type(value) in (int, float) and math.isfinite(value) for value in coords):
            raise ValueError(f"Invalid bundled coordinate for {row['id']}")
        if not (18 <= row["latitude"] <= 54 and 73 <= row["longitude"] <= 136):
            raise ValueError(f"Unexpected mainland coordinate for {row['id']}")
        roundtrip = wgs84_to_gcj02(row["latitude"], row["longitude"])
        if max(abs(roundtrip[0] - row["sourceLatitude"]), abs(roundtrip[1] - row["sourceLongitude"])) > 1e-7:
            raise ValueError(f"Bundled coordinate round trip failed for {row['id']}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fetch", action="store_true", help="Refresh all Atour cities and keep the reviewed JI snapshot")
    parser.add_argument("--check", action="store_true", help="Validate the existing bundle without writing or network requests")
    arguments = parser.parse_args()
    if arguments.check:
        if arguments.fetch:
            parser.error("--check and --fetch cannot be combined")
        bundle = read(OUTPUT)
        validate_bundle(bundle)
    else:
        bundle = package(*(fetch_official() if arguments.fetch else reviewed_snapshot()))
        validate_bundle(bundle)
        encoded = json_bytes(bundle)
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        if OUTPUT.exists() and OUTPUT.read_bytes() != encoded:
            archive = ROOT / "data/app-refresh/archive"
            archive.mkdir(parents=True, exist_ok=True)
            digest = sha256(OUTPUT.read_bytes()).hexdigest()[:12]
            (archive / f"hotels-{digest}.json").write_bytes(OUTPUT.read_bytes())
        pending = OUTPUT.with_suffix(".json.tmp")
        pending.write_bytes(encoded)
        pending.replace(OUTPUT)
    print(f"Validated {bundle['hotelCount']} hotels in {bundle['cityCount']} cities; {bundle['queriedCityCount']} official city queries.")
    print(f"Brands: {bundle['brandCounts']}")
    print(f"Bundle: {OUTPUT}")


if __name__ == "__main__":
    main()
