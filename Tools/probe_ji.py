#!/usr/bin/env python3
"""Run a bounded, anonymous JI Hotel pilot without touching either app or previous runs."""

import argparse
from datetime import date, datetime, timedelta
import json
import math
import subprocess
import time
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

from refresh_hotels import PROVINCES, ROOT, clean, gcj02_to_wgs84, json_bytes, wgs84_to_gcj02

BASE = "https://hweb-hotel.huazhu.com/hotels"
SIZE = 20
CITIES = ("湖州", "安吉县", "德清县", "长兴县", "喀什地区", "上海")
DETAILS = (("湖州", 0), ("安吉县", 0), ("喀什地区", 0), ("上海", 0), ("上海", -1))


def fetch(route, **params):
    # One attempt only. Never retry a refusal, redirect, challenge or rate limit.
    if route != "/city/getCityList":
        time.sleep(6)
    url = BASE + route + ("?" + urlencode(params) if params else "")
    result = subprocess.run(
        ["curl", "-sS", "--compressed", "--max-time", "35", "-w", "\n%{http_code}", url],
        capture_output=True, text=True, check=True,
    )
    body, _, status = result.stdout.rpartition("\n")
    if status != "200":
        raise RuntimeError(f"{route} returned HTTP {status}, stopping pilot")
    data = json.loads(body)
    if str(data.get("code")) != "200" or not isinstance(data.get("content"), dict):
        raise ValueError(f"Unexpected response for {route}, stopping pilot")
    return data["content"]


def dates(day):
    return {"checkInDate": day.isoformat(), "checkOutDate": (day + timedelta(days=1)).isoformat()}


def sample_city(get, day, name):
    """Check the first two and last pages at most. Empty responses prove no coverage."""
    params = dict(**dates(day), cityName=name, pageSize=SIZE, sortBy=0, hotelStyle="2", keyword="")
    first = get("/hotel/list", **params, pageIndex=1)
    total = int(first["totalCount"])
    if total < 0:
        raise ValueError("Negative hotel count")
    last = math.ceil(total / SIZE)
    pages, rows = [], {}
    indices = [1] if name == "全国" or last <= 1 else sorted({1, 2, last})
    for page in indices:
        data = first
        if page > 1:
            if not first.get("uuid"):
                raise ValueError(f"{name}: missing pagination cursor")
            data = get("/hotel/list", **params, pageIndex=page, uuid=first["uuid"])
        items = data["hotelList"]
        if (not isinstance(items, list) or int(data["totalCount"]) != total
                or (total and int(data["pageIndex"]) != page)
                or len(items) != min(SIZE, total - (page - 1) * SIZE)
                or data.get("tryToFind") or data.get("tryDistance")):
            raise ValueError(f"{name} page {page}: inconsistent or expanded search")
        ids = []
        for row in items:
            key = str(row.get("hotelId") or "").strip()
            if not key or key in rows or str(row["hotelStyle"]) != "2":
                raise ValueError(f"{name} page {page}: missing ID, duplicate or wrong brand")
            rows[key] = row
            ids.append(key)
        pages.append({"page": page, "hotelIds": ids})
    summary = {"city": name, **dates(day), "reportedTotal": total, "rows": len(rows),
               "allPagesVerified": total > 0 and len(rows) == total, "pages": pages}
    return summary, rows


def normalize(key, row, mainland, destination):
    city = mainland[str(row["cityId"])]
    if (row["hotelNation"] != "CN" or city["cityName"] != row["cityName"]
            or city["provinceName"] != destination["provinceName"]
            or (city["parentCity"] or city["cityName"]) != (destination["parentCity"] or destination["cityName"])):
        raise ValueError(f"Unexpected destination for {key}")
    lat, lon = row["lat"], row["lon"]
    if not (18 <= lat <= 54 and 73 <= lon <= 135):
        raise ValueError(f"Unexpected mainland coordinates for {key}")
    wgs = gcj02_to_wgs84(lat, lon)
    back = wgs84_to_gcj02(*wgs)
    if max(abs(back[0] - lat), abs(back[1] - lon)) > 1e-7:
        raise ValueError(f"Coordinate round trip failed for {key}")
    area = clean(row["hotelCityArea"])
    return {
        "id": "ji:" + key, "hotelId": key, "name": clean(row["hotelName"]), "brand": "ji",
        "province": city["provinceName"], "city": city["cityName"],
        "district": area if area != city["cityName"] else None, "sourceArea": area,
        "address": clean(row["hotelAddress"]), "phone": None, "phoneSource": None,
        "latitude": wgs[0], "longitude": wgs[1], "sourceLatitude": lat, "sourceLongitude": lon,
        "isOpening": row["isOpening"], "isOpenResv": row["isOpenResv"], "isOverBooked": row["isOverBooked"],
    }


def probe(day, get=fetch):
    directory = get("/city/getCityList")
    cities = directory["cityList"]
    mainland = {str(c["cityId"]): c for c in cities if c["provinceName"] in PROVINCES.values()}
    if len({str(c["cityId"]) for c in cities}) != len(cities) or not mainland:
        raise ValueError("Empty or ambiguous city index")
    parents = sum(not c["parentCity"] for c in mainland.values())
    destinations = {}
    for name in CITIES:
        matches = [c for c in cities if c["cityName"] == name]
        if len(matches) != 1 or str(matches[0]["cityId"]) not in mainland:
            raise ValueError(f"Missing or ambiguous destination: {name}")
        destinations[name] = matches[0]
    national, _ = sample_city(get, day, "全国")
    queries, hotels, by_city = [], {}, {}
    for name in CITIES:
        query, rows = sample_city(get, day, name)
        queries.append(query)
        by_city[name] = list(rows)
        for key, row in rows.items():
            item = normalize(key, row, mainland, destinations[name])
            if hotels.setdefault(key, item) != item:
                raise ValueError(f"Conflicting data for {key}")
    if not hotels:
        raise ValueError("No hotels in pilot")
    checked = []
    for name, index in DETAILS:
        if not by_city[name]:
            continue
        key = by_city[name][index]
        if key in checked:
            continue
        detail = get("/hotel/detail", **dates(day), hotelId=key)
        item = hotels[key]
        if (str(detail["hotelId"]) != key or str(detail["hotelStyle"]) != "2"
                or clean(detail["hotelName"]) != item["name"]
                or (detail["lat"], detail["lon"]) != (item["sourceLatitude"], item["sourceLongitude"])):
            raise ValueError(f"Detail identity or coordinate mismatch for {key}")
        phones = detail.get("phones") or []
        if isinstance(phones, str):
            phones = [phones]
        item["phone"] = ";".join(dict.fromkeys(p.strip() for p in phones if p and p.strip())) or None
        if item["phone"]:
            item["phoneSource"] = "huazhu_official_detail"
        checked.append(key)

    repeat, later = sample_city(get, day + timedelta(days=7), "湖州")
    parent_ids = set(by_city["湖州"])
    county_ids = set().union(*(by_city[c] for c in ("安吉县", "德清县", "长兴县")))
    sample = list(hotels.values())
    report = {
        "source": BASE, "hotelStyle": 2, "pageSize": SIZE, "nationalCoverageVerified": False,
        "sourceCoordinateSystem": "GCJ-02 (inferred)", "coordinateSystem": "WGS-84",
        "index": {"entries": len(cities), "mainland": len(mainland), "parentEntries": parents,
                  "childEntries": len(mainland) - parents},
        "summary": {
            "rows": sum(q["rows"] for q in queries), "uniqueHotels": len(sample),
            "withNameAddressCoordinates": sum(bool(h["name"] and h["address"]) for h in sample),
            "flaggedOpen": sum(h["isOpening"] is True for h in sample),
            "missingSourceArea": sum(not h["sourceArea"] for h in sample),
            "areaRepeatsCity": sum(h["sourceArea"] == h["city"] for h in sample),
            "detailsChecked": len(checked), "withPhone": sum(bool(h["phone"]) for h in sample),
        },
        "nationalControl": national, "queries": queries, "detailIds": checked,
        "huzhou": {"countyIds": sorted(county_ids), "countyIdsOutsideParent": sorted(county_ids - parent_ids),
                   "oneWeekLater": repeat, "observedIdDifference": sorted(parent_ids ^ set(later))},
    }
    return report, sample


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-in", type=date.fromisoformat, help="YYYY-MM-DD, defaults to tomorrow")
    args = parser.parse_args()
    now = datetime.now(ZoneInfo("Asia/Shanghai"))
    report, hotels = probe(args.check_in or now.date() + timedelta(days=1))
    report["startedAt"] = now.isoformat(timespec="seconds")
    folder = ROOT / "data/ji/validation" / now.strftime("%Y-%m-%d_%H%M%S")
    folder.mkdir(parents=True, exist_ok=False)
    (folder / "sample-hotels.json").write_bytes(json_bytes(hotels))
    (folder / "validation-report.json").write_bytes(json_bytes(report))
    print(report["summary"], folder)


if __name__ == "__main__":
    main()
