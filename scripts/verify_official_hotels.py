"""Re-read the public official directory and verify the current hotel dataset."""

from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timedelta
from hashlib import sha256
from pathlib import Path
from zoneinfo import ZoneInfo
import json
import re
import subprocess
import time
from urllib.parse import urlencode

ROOT = Path(__file__).resolve().parents[1]
BASE = "https://api2.yaduo.com/atourlife/"
COMMON = {"channelId": 3000001, "appVer": "3.31.0", "platType": 3}
KEEP = ("chainId", "name", "cityName", "chainArea", "address", "telephone", "longitude", "latitude")
OUTPUT_FIELDS = {"id", "name", "province", "city", "district", "address", "phone", "longitude", "latitude"}


def post(route, fields):
    body = urlencode({**COMMON, **fields})
    process = subprocess.run(
        ["curl", "-fsS", "--max-time", "25", "-X", "POST", BASE + route, "--data", body],
        capture_output=True, text=True,
    )
    if process.returncode:
        raise ValueError(f"HTTP request failed: {process.stderr.strip()[:150]}")
    result = json.loads(process.stdout)
    if result.get("retcode") != 0:
        raise ValueError(f"Official response code: {result.get('retcode')}")
    return result["result"]


def normalized(value):
    return re.sub(r"\s+", " ", value or "").strip() or None


def merge_official_row(current, incoming):
    """Prefer a supplied official value over an empty duplicate response."""
    merged = dict(current)
    supplements, conflicts = {}, {}
    for key, value in incoming.items():
        if value in (None, ""):
            continue
        if merged.get(key) in (None, ""):
            merged[key] = value
            supplements[key] = value
        elif merged[key] != value:
            conflicts[key] = {"first": merged[key], "other": value}
    return merged, supplements, conflicts


def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf-8")


def main():
    started = datetime.now(ZoneInfo("Asia/Shanghai"))
    date = started.date()
    query = {"beginDate": date.isoformat(), "endDate": (date + timedelta(days=1)).isoformat()}
    destination = ROOT / "data/verification" / started.strftime("%Y-%m-%d_%H%M%S")
    destination.mkdir(parents=True, exist_ok=True)
    cities = post("city/listOfChain", {"activeId": "", "activitySource": "", "token": ""})["cityList"]
    write(destination / "cities.json", cities)
    print(f"Refreshing {len(cities)} official cities", flush=True)

    def read_city(city):
        error = None
        for attempt in range(2):
            try:
                result = post("chain/cityChainList", {
                    **query, "cityName": city["cityName"], "longitude": "", "latitude": "",
                })
                if not isinstance(result, list):
                    raise ValueError("Expected a hotel list")
                clean = [{key: hotel.get(key) for key in KEEP} for hotel in result]
                time.sleep(.25)
                return {"cityId": city["cityId"], "cityName": city["cityName"],
                        "success": True, "hotelCount": len(clean), "attempts": attempt + 1}, clean
            except Exception as exception:
                error = str(exception)
                time.sleep(.5)
        return {"cityId": city["cityId"], "cityName": city["cityName"],
                "success": False, "error": error, "attempts": 2}, []

    unique, statuses, conflicts, supplements, raw_count = {}, [], [], [], 0
    with ThreadPoolExecutor(max_workers=6) as pool:
        futures = [pool.submit(read_city, city) for city in cities]
        for i, future in enumerate(as_completed(futures), 1):
            status, hotels = future.result()
            statuses.append(status)
            raw_count += len(hotels)
            for hotel in hotels:
                identifier = str(hotel["chainId"])
                if identifier in unique:
                    unique[identifier], added, differences = merge_official_row(unique[identifier], hotel)
                    if added:
                        supplements.append({"id": identifier, "fields": added})
                    if differences:
                        conflicts.append({"id": identifier, "differences": differences})
                else:
                    unique[identifier] = hotel
            progress = {"completedCities": i, "totalCities": len(cities), "uniqueHotels": len(unique),
                        "failedCities": [s for s in statuses if not s["success"]]}
            write(destination / "progress.json", progress)
            if i % 30 == 0 or i == len(cities):
                print(f"{i}/{len(cities)} cities, {len(unique)} official hotels, {len(progress['failedCities'])} failures", flush=True)

    official = sorted(unique.values(), key=lambda row: int(row["chainId"]))
    write(destination / "official-hotels.json", official)
    path = ROOT / "data/processed/hotels.json"
    local = json.loads(path.read_text())
    local_by_id = {row["id"]: row for row in local}
    missing = [row for identifier, row in unique.items() if identifier not in local_by_id]
    extra = [row for row in local if row["id"] not in unique]
    differences = []
    for identifier in set(unique) & set(local_by_id):
        remote, current = unique[identifier], local_by_id[identifier]
        expected = {"name": normalized(remote["name"]), "address": normalized(remote["address"]),
                    "longitude": remote["longitude"], "latitude": remote["latitude"]}
        if normalized(remote["telephone"]):
            expected["phone"] = normalized(remote["telephone"])
        if remote["cityName"]:
            expected["city"] = normalized(remote["cityName"])
        area = (remote["chainArea"] or "").split("/", 1)
        expected["district"] = normalized(area[1]) if len(area) == 2 else None
        changes = {key: {"local": current[key], "official": value}
                   for key, value in expected.items() if current[key] != value}
        if changes:
            differences.append({"id": identifier, "name": remote["name"], "changes": changes})
    failures = [s for s in statuses if not s["success"]]
    summary = {
        "officialCount": len(unique), "localCount": len(local),
        "missingCount": len(missing), "extraCount": len(extra),
        "duplicateLocalIdCount": len(local) - len(local_by_id),
        "changedHotelCount": len(differences),
        "invalidSchemaCount": sum(set(row) != OUTPUT_FIELDS for row in local),
        "queriedCities": len(cities), "successfulCities": len(cities) - len(failures),
        "failedCityCount": len(failures), "officialConflictingIdCount": len({c['id'] for c in conflicts}),
        "officialSupplementedHotelCount": len({s['id'] for s in supplements}),
        "missingPhoneCount": sum(row["phone"] is None for row in local),
        "missingDistrictCount": sum(row["district"] is None for row in local),
    }
    report = {
        "startedAt": started.isoformat(), "completedAt": datetime.now(ZoneInfo("Asia/Shanghai")).isoformat(),
        "endpoint": BASE + "chain/cityChainList", "queryDates": query,
        "localFile": "data/processed/hotels.json", "localSha256": sha256(path.read_bytes()).hexdigest(),
        "summary": summary, "complete": not failures and not conflicts,
        "scope": "本次官方预订接口返回的门店；未上架或未展示门店无法纳入核对，官网空电话不作为字段差异",
        "rawHotelRows": raw_count, "crossCityDuplicateRows": raw_count - len(unique),
        "missingHotels": missing, "extraHotels": extra, "fieldDifferences": differences,
        "officialConflicts": conflicts, "officialSupplementedFields": supplements, "failedCities": failures,
        "cities": sorted(statuses, key=lambda s: s["cityId"]),
    }
    write(destination / "verification-report.json", report)
    print(json.dumps(summary, ensure_ascii=False, indent=2), flush=True)
    print(f"Report: {destination / 'verification-report.json'}", flush=True)


if __name__ == "__main__":
    main()
