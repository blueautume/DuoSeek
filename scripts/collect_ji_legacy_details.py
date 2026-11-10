"""Stream minimal hotel details from ordinary public Huazhu guest pages.

The list collectors can keep running while this process discovers new IDs.
Only public hotel metadata is saved; room rates, cookies and page HTML are not.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor, wait, FIRST_COMPLETED
from datetime import date, timedelta
import json
import math
from pathlib import Path
import re
import threading
import time

from ji_public_web import ROOT, HotelRequiresLogin, SiteBlocked, request, save


DETAIL_MODEL = re.compile(r'ndoo\.vars\.detailModel\s*=\s*("(?:\\.|[^"\\])*")\s*;')
ID_PATTERN = re.compile(r"^[0-9]+$")


def clean(value):
    if value is None:
        return None
    text = re.sub(r"\s+", " ", str(value)).strip()
    return text or None


def coordinate(value, limit):
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) and abs(number) <= limit and number != 0 else None


def parse_detail(html, identifier):
    match = DETAIL_MODEL.search(html)
    if not match:
        if "检测到当前网络不安全" in html:
            raise SiteBlocked("Public guest page reported an unsafe-network access restriction")
        raise ValueError("Public page did not contain a hotel detail model")
    model = json.loads(json.loads(match.group(1)))
    info = model.get("Info") or {}
    if str(info.get("BrandCode")) != "2":
        raise ValueError(f"Unexpected official brand code: {info.get('BrandCode')}")
    if str(info.get("HotelCode")) != identifier:
        raise ValueError(f"Official hotel ID mismatch: {info.get('HotelCode')}")
    city_info = (model.get("ExpandEntity") or {}).get("HuaZhuHotelEntity") or {}
    hotel_info = info.get("HotelInfo") or {}
    position = hotel_info.get("Position") or {}
    phones = []
    addresses = []
    for contact in info.get("ContactInfos") or []:
        for address in contact.get("Addresses") or []:
            lines = [clean(v) for v in address.get("AddressLine") or []]
            text = "；".join(v for v in lines if v)
            if text and text not in addresses:
                addresses.append(text)
        for phone in contact.get("Phones") or []:
            # PhoneTechType 3 is a fax number and must not enter the phone field.
            if str(phone.get("PhoneTechType")) != "1":
                continue
            number = clean(phone.get("PhoneNumber"))
            if number and number not in phones:
                phones.append(number)
    name = info.get("HotelName")
    if not isinstance(name, str):
        hotel_name = hotel_info.get("HotelName") or {}
        name = hotel_name.get("HotelShortName") if isinstance(hotel_name, dict) else hotel_name
    if not clean(name):
        raise ValueError("Official hotel detail has no name")
    return {
        "hotelId": identifier,
        "hotelName": clean(name),
        "hotelStyle": 2,
        "cityId": clean(city_info.get("CityId")),
        "cityName": clean(city_info.get("CityName")),
        "hotelAddress": addresses[0] if addresses else None,
        "lat": coordinate(position.get("Latitude"), 90),
        "lon": coordinate(position.get("Longitude"), 180),
        "phones": phones,
        "hotelStatus": clean(hotel_info.get("HotelStatus")),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--date", required=True)
    parser.add_argument("--workers", type=int, default=4)
    args = parser.parse_args()
    day = date.fromisoformat(args.date)
    query_dates = {"checkInDate": day.isoformat(), "checkOutDate": (day + timedelta(days=1)).isoformat()}
    base = ROOT / "data/ji/official" / args.date
    destination = base / "legacy-details"
    destination.mkdir(parents=True, exist_ok=True)
    done_marker = base / "legacy-lists-done.json"
    modern_done_markers = [base / f"lists-done-{index}.json" for index in (0, 1)]
    blocked_marker = ROOT / "data/ji/official/legacy-access-blocked.json"
    progress_path = base / "legacy-details-progress.json"
    known, attempted, statuses, cached_files = {}, set(), {}, {}
    stopped = threading.Event()
    started = time.time()
    last_scan, last_log, last_progress = 0, -1, 0
    completion_seen_idle = False

    def read_cached(path):
        try:
            stat = path.stat()
            signature = (stat.st_mtime_ns, stat.st_size)
            cached = cached_files.get(path)
            if cached and cached[0] == signature:
                return cached[1]
            value = json.loads(path.read_text(encoding="utf-8"))
            cached_files[path] = (signature, value)
            return value
        except (OSError, ValueError):
            return None

    def add(row):
        identifier = clean(row.get("hotelId", row.get("id")))
        style = row.get("hotelStyle")
        if not identifier or not ID_PATTERN.fullmatch(identifier) or style not in (None, 2, "2"):
            return
        known.setdefault(identifier, row)

    def lists_finished():
        def access_blocked(payload):
            if payload.get("blocked") or payload.get("stoppedByAccessRestriction"):
                return True
            return any(re.search(r"HTTP\s*(?:401|403|418|429)|authorization|access.*denied|安全验证|网络不安全",
                                 str(item.get("error") or ""), re.I)
                       for item in payload.get("failedCities") or [])

        legacy = read_cached(done_marker)
        if isinstance(legacy, dict) and not access_blocked(legacy):
            return True
        modern = [read_cached(path) for path in modern_done_markers]
        return all(isinstance(value, dict) and value.get("completedCities") == value.get("totalCities")
                   and bool(value.get("totalCities")) and not access_blocked(value)
                   for value in modern)

    def discover():
        for folder in (base / "cities", base / "legacy-cities"):
            for path in folder.glob("*.json"):
                payload = read_cached(path)
                if isinstance(payload, dict):
                    for hotel in payload.get("hotels") or []:
                        if isinstance(hotel, dict):
                            add(hotel)
        validation = ROOT / "data/ji/validation" / args.date
        payload = read_cached(validation / "new-api-validation.json")
        if isinstance(payload, dict):
            for row in payload.get("listSamples") or []:
                add(row)
        payload = read_cached(validation / "legacy-validation.json")
        if isinstance(payload, dict):
            for city in payload.get("cities") or []:
                for row in city.get("hotels") or []:
                    add(row)
        for identifier in known:
            if identifier in statuses or identifier in attempted:
                continue
            existing = read_cached(destination / f"{identifier}.json")
            if isinstance(existing, dict) and (existing.get("success") or existing.get("requiresLogin")):
                if str((existing.get("hotel") or {}).get("hotelId")) == identifier:
                    statuses[identifier] = existing
                    attempted.add(identifier)

    def collect(identifier):
        if stopped.is_set():
            raise SiteBlocked("Stopped before issuing another public request")
        url = f"https://m.huazhu.com/Hotel/Detail/{identifier}"
        result = {"hotelId": identifier, "success": False, "hotel": None,
                  "queryDates": query_dates, "queryDatesAreSourceContextOnly": True,
                  "requiresLogin": False, "error": None}
        try:
            html = request(url)
            result["hotel"] = parse_detail(html, identifier)
            result["success"] = True
        except HotelRequiresLogin as exception:
            # A single detail needing login does not invalidate the public list
            # entry. Preserve only already-public fields, without inferring
            # missing phone numbers or attempting a different restricted route.
            listed = known[identifier]
            result["requiresLogin"] = True
            result["error"] = str(exception)
            result["hotel"] = {
                "hotelId": identifier,
                "hotelName": clean(listed.get("hotelName", listed.get("name"))),
                "hotelStyle": 2,
                "cityId": clean(listed.get("cityId")),
                "cityName": clean(listed.get("cityName", listed.get("city"))),
                "hotelAddress": clean(listed.get("hotelAddress", listed.get("address"))),
                "lat": coordinate(listed.get("lat", listed.get("latitude")), 90),
                "lon": coordinate(listed.get("lon", listed.get("longitude")), 180),
                "phones": None, "hotelStatus": None,
            }
        except SiteBlocked as exception:
            stopped.set()
            if not blocked_marker.exists():
                save(blocked_marker, {"url": url, "reason": str(exception),
                                      "action": "Stopped public collection; no bypass attempted"})
            result["error"] = str(exception)
            save(destination / f"{identifier}.json", result)
            raise
        except Exception as exception:
            result["error"] = str(exception)
        save(destination / f"{identifier}.json", result)
        return result

    def progress(futures):
        failures = [{"hotelId": key, "error": value.get("error")}
                    for key, value in statuses.items() if not value.get("success")]
        value = {"discoveredHotels": len(known), "completedDetails": len(statuses),
                 "successfulDetails": sum(v.get("success", False) for v in statuses.values()),
                 "failedDetailCount": len(failures), "failedDetails": failures,
                 "requiresLoginCount": sum(v.get("requiresLogin", False) for v in statuses.values()),
                 "inFlight": len(futures), "listsDone": lists_finished(),
                 "stoppedByAccessRestriction": stopped.is_set() or blocked_marker.exists(),
                 "metadataScope": "仅公开元数据；queryDates是来源上下文，不是本次详情的入住日期筛选，不据此判定在营",
                 "elapsedSeconds": round(time.time() - started, 1)}
        save(progress_path, value)
        return value

    workers = max(1, min(args.workers, 4))
    print(f"Public guest detail pipeline started with {workers} workers", flush=True)
    with ThreadPoolExecutor(max_workers=workers) as pool:
        futures = {}
        try:
            while True:
                if blocked_marker.exists():
                    stopped.set()
                if stopped.is_set():
                    for future in futures:
                        future.cancel()
                    break
                now = time.time()
                if now - last_scan >= 3 or not futures:
                    discover()
                    last_scan = now
                for identifier in known:
                    if len(futures) >= workers:
                        break
                    if identifier in attempted:
                        continue
                    attempted.add(identifier)
                    futures[pool.submit(collect, identifier)] = identifier
                if not futures:
                    if lists_finished():
                        # Re-scan after a quiet interval so a completion marker
                        # cannot race the final newly written city checkpoint.
                        if completion_seen_idle:
                            break
                        completion_seen_idle = True
                        time.sleep(3)
                    else:
                        completion_seen_idle = False
                        time.sleep(2)
                else:
                    completion_seen_idle = False
                    completed, _ = wait(futures, timeout=2, return_when=FIRST_COMPLETED)
                    for future in completed:
                        identifier = futures.pop(future)
                        try:
                            statuses[identifier] = future.result()
                        except SiteBlocked:
                            stopped.set()
                            value = read_cached(destination / f"{identifier}.json")
                            if isinstance(value, dict):
                                statuses[identifier] = value
                if time.time() - last_progress >= 3:
                    value = progress(futures)
                    last_progress = time.time()
                    bucket = len(statuses) // 50
                    if bucket != last_log:
                        last_log = bucket
                        print(f"Details: {value['successfulDetails']}/{value['discoveredHotels']} successful, "
                              f"{value['failedDetailCount']} failed, {value['inFlight']} in flight, "
                              f"lists done={value['listsDone']}", flush=True)
        finally:
            progress(futures)
    # In-flight requests may finish while the executor shuts down. Count their
    # saved results before reporting a final state, including on a safe stop.
    for identifier in known:
        value = read_cached(destination / f"{identifier}.json")
        if isinstance(value, dict):
            statuses[identifier] = value
    value = progress({})
    print(json.dumps(value, ensure_ascii=False, indent=2), flush=True)
    if stopped.is_set():
        raise SystemExit("Stopped because the public website restricted access")


if __name__ == "__main__":
    main()
