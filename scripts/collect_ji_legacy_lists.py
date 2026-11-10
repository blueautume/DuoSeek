"""Collect JI metadata through ordinary public mobile-website search pages.

The public site helper provides a shared request limit and stops all requests
when the website asks for authentication or imposes a security restriction.
Only hotel IDs, displayed names and non-price status text are retained.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import date, timedelta
from html import unescape
from pathlib import Path
import json
import math
import os
import random
import re
import threading
import time

from ji_public_web import ROOT, SiteBlocked, request, save


BASE = "https://m.huazhu.com"
THREAD = threading.local()
STOP = threading.Event()
INITIALIZATION_VERSION = "documented-list-async-and-bounded-refresh-v2"
KNOWN_POSITIVE_CITIES = {"上海", "北京", "成都"}


def text(value):
    return re.sub(r"\s+", " ", unescape(re.sub(r"<[^>]*>", " ", value))).strip()


def script_value(body, name):
    pattern = r"ndoo\.vars\." + re.escape(name) + r"\s*=\s*(\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'|\d+)\s*;"
    match = re.search(pattern, body)
    if not match:
        return None
    literal = match.group(1)
    if literal.startswith("'"):
        value = literal[1:-1]
    else:
        value = json.loads(literal)
    # searchCityId is emitted as a quoted JSON string inside a JS string.
    while isinstance(value, str) and len(value) >= 2 and value[0] == '"' and value[-1] == '"':
        try:
            value = json.loads(value)
        except ValueError:
            break
    return str(value) if value is not None else None


def city_scope(body, mapping):
    observed = {"searchCityId": script_value(body, "searchCityId"),
                "searchCityName": script_value(body, "searchCityName")}
    expected = {"searchCityId": mapping["cityId"], "searchCityName": mapping["cityName"]}
    mismatches = {key: {"expected": expected[key], "actual": actual}
                  for key, actual in observed.items() if actual is not None and actual != expected[key]}
    if mismatches:
        raise ValueError("Official search city differs from requested city: " + json.dumps(mismatches, ensure_ascii=False))
    observed["selectionEchoVerified"] = all(observed[key] == expected[key] for key in expected)
    return observed


def page_metadata(body):
    def number(pattern, label):
        match = re.search(pattern, body)
        if not match:
            raise ValueError(f"Missing numeric {label} in public More response")
        return int(match.group(1))
    total = number(r"ndoo\.vars\.wa\.result_count\s*=\s*['\"](\d+)['\"]", "result_count")
    page_total = number(r"ndoo\.vars\.pagetotal\s*=\s*['\"](\d+)['\"]", "pagetotal")
    brand = re.search(r'ndoo\.vars\.brandName\s*=\s*("(?:\\.|[^"\\])*")', body)
    if brand and json.loads(brand.group(1)) not in ("", "全季", "全季酒店"):
        raise ValueError("Public More response has a different brand filter")
    if page_total != math.ceil(total / 10):
        raise ValueError(f"Official page total {page_total} differs from total {total}")
    return total, page_total


def parse_hotels(body):
    starts = list(re.finditer(r'<div\b[^>]*\bdata-hotelid=["\']([^"\']+)["\'][^>]*>', body))
    hotels = []
    for index, match in enumerate(starts):
        end = starts[index + 1].start() if index + 1 < len(starts) else len(body)
        fragment = body[match.end():end]
        name_match = re.search(r'<h3\b[^>]*class=["\'][^"\']*\bhotelname\b[^"\']*["\'][^>]*>(.*?)</h3>', fragment, re.S)
        if not name_match:
            raise ValueError(f"Missing displayed hotel name for {match.group(1)}")
        name = text(name_match.group(1))
        status = None
        price_span = re.search(r'<span\b[^>]*class=["\'][^"\']*\bprice\b[^"\']*["\'][^>]*>(.*?)</span>', fragment, re.S)
        if price_span:
            visible = text(price_span.group(1))
            if any(marker in visible for marker in ("即将", "满房", "售罄", "暂停", "待开业", "开放预订", "无房", "不可预订", "停业")):
                status = visible
        hotels.append({"hotelId": match.group(1), "hotelName": name,
                       "hotelStyle": 2, "sourceStatusText": status})
    return hotels


def session_cookie(snapshot_date):
    if not hasattr(THREAD, "cookie"):
        directory = Path("/tmp") / f"ji-legacy-lists-{snapshot_date}-{os.getpid()}"
        directory.mkdir(parents=True, exist_ok=True)
        THREAD.cookie = directory / f"worker-{threading.get_ident()}.txt"
        request(BASE + "/Hotel/List?free=quanji", cookie=THREAD.cookie)
    return THREAD.cookie


def legacy_mapping(city, by_id, by_name, ambiguous_names=None):
    identifier = str(city["cityId"])
    ambiguous_names = ambiguous_names or set()
    name_matches = by_name.get(city["cityName"], [])
    if len(name_matches) == 1 and city["cityName"] not in ambiguous_names:
        return {"cityId": str(name_matches[0]["CityID"]),
                "cityName": name_matches[0]["CityName"], "method": "unique_official_legacy_name"}

    def normalized_city(value):
        return value.removesuffix("市").removesuffix("县")

    normalized_matches = [candidate for candidate in by_id.values()
                          if normalized_city(candidate["CityName"]) == normalized_city(city["cityName"])]
    if len(normalized_matches) == 1 and city["cityName"] not in ambiguous_names:
        return {"cityId": str(normalized_matches[0]["CityID"]),
                "cityName": normalized_matches[0]["CityName"], "method": "normalized_official_legacy_name"}
    candidates = [identifier]
    if identifier.isdigit() and len(identifier) == 6 and identifier.endswith("00"):
        candidates.append(identifier[:4])
    for candidate in candidates:
        if candidate in by_id:
            legacy_name = by_id[candidate]["CityName"]
            # Legacy four-digit city IDs are not uniformly GB administrative
            # prefixes: 5306, for example, means 保山 rather than 昭通.
            # A name-compatible old entry is required before using its ID.
            same_name = normalized_city(legacy_name) == normalized_city(city["cityName"])
            administrative_alias = (legacy_name[:2] == city["cityName"][:2] and
                                    ("自治州" in legacy_name or "自治州" in city["cityName"]))
            if same_name or administrative_alias:
                return {"cityId": str(by_id[candidate]["CityID"]),
                        "cityName": legacy_name, "method": "name_checked_official_legacy_id"}
    return {"cityId": identifier, "cityName": city["cityName"],
            "method": "modern_official_city_id", "nameAmbiguous": len(name_matches) > 1 or city["cityName"] in ambiguous_names}


def initialize_search(cookie):
    # Match the public frontend's LoadHotelList request, including its normal
    # cache-busting _v value. This is a same-session refresh, not a new identity.
    url = (BASE + "/Hotel/ListAsync?page=1&_v=" + str(random.random())
           + "&note=true&isExchangeCertificate=false&isRent=false&isHhotel=false")
    request(url, cookie=cookie, ajax=True)


def get_more(cookie, page, mapping, expected_positive=False):
    url = BASE + f"/Hotel/More?v=2&isExchangeCertificate=false&isRent=false&page={page}"
    error = None
    for attempt in range(2):
        body = request(url, cookie=cookie, ajax=True)
        try:
            scope = city_scope(body, mapping)
            total, page_total = page_metadata(body)
            hotels = parse_hotels(body)
            expected = min(10, max(0, total - (page - 1) * 10))
            if len(hotels) != expected:
                raise ValueError(f"Page {page} has {len(hotels)} rows, expected {expected} for total {total}")
            # Even an explicit numeric zero is read a second time before it is
            # retained; earlier public endpoints occasionally returned empty pages.
            if total == 0 and attempt == 0:
                if expected_positive:
                    initialize_search(cookie)
                time.sleep(1)
                continue
            return total, page_total, hotels, scope
        except ValueError as exception:
            error = exception
            if attempt == 0:
                time.sleep(1)
    raise error


def collect_city(city, directory, query, by_id, by_name, ambiguous_names):
    if STOP.is_set():
        raise SiteBlocked("Public collection stopped")
    path = directory / "legacy-cities" / f"{city['cityId']}.json"
    if path.exists():
        cached = json.loads(path.read_text())
        if (cached.get("success") and cached.get("queryDates") == query
                and cached.get("initializationVersion") == INITIALIZATION_VERSION):
            return cached
    mapping = legacy_mapping(city, by_id, by_name, ambiguous_names)
    result = {"city": city, "legacyQuery": mapping, "queryDates": query,
              "success": False, "coverageVerified": False, "hotels": [], "pages": [], "reportedTotal": None,
              "initializationVersion": INITIALIZATION_VERSION,
              "brandEvidence": "Requested HotelStyleList=2; final brand identity requires detail BrandCode verification"}
    try:
        cookie = session_cookie(query["checkInDate"])
        if STOP.is_set():
            raise SiteBlocked("Public collection stopped")
        setup = request(BASE + "/Hotel/NewSetParameter", cookie=cookie, ajax=True, form={
            "cityid": mapping["cityId"], "cityname": mapping["cityName"],
            "HotelStyleList": 2, "brandname": "全季", **query,
        })
        acknowledgement = json.loads(setup)
        if str(acknowledgement.get("isSuccess")) != "1":
            raise ValueError("Public city/brand search setup was not acknowledged")
        request(BASE + "/Hotel/List?v=1", cookie=cookie)
        # This is the ordinary frontend's initial query. Its body can be a
        # silent zero, but omitting the request leaves More's search uninitialized.
        # More remains the only source used to determine counts and records.
        initialize_search(cookie)
        page, page_total, seen = 1, 1, set()
        while page <= max(1, page_total):
            if STOP.is_set():
                raise SiteBlocked("Public collection stopped")
            expected_positive = city["cityName"] in KNOWN_POSITIVE_CITIES or bool(result["reportedTotal"])
            total, current_pages, hotels, scope = get_more(cookie, page, mapping, expected_positive)
            if total == 0 and expected_positive:
                result["knownPositiveZero"] = True
                raise ValueError("Known-positive city returned zero after initialization; not counted as no hotels")
            if total > 10000 or current_pages > 1000:
                raise ValueError("Unexpectedly large city result; refusing unverified search scope")
            if page == 1:
                result["reportedTotal"] = total
            page_total = max(page_total, current_pages)
            overlap = sorted({hotel["hotelId"] for hotel in hotels} & seen)
            if overlap:
                raise ValueError(f"Repeated hotels between official pages: {','.join(overlap)}")
            for hotel in hotels:
                seen.add(hotel["hotelId"])
                result["hotels"].append(hotel)
            result["pages"].append({"requestedPage": page, "reportedTotal": total,
                                    "reportedPageTotal": current_pages, "returnedRows": len(hotels),
                                    "searchCityId": scope["searchCityId"], "searchCityName": scope["searchCityName"],
                                    "selectionEchoVerified": scope["selectionEchoVerified"]})
            page += 1
        totals = sorted({p["reportedTotal"] for p in result["pages"]})
        result["reportedTotals"] = totals
        result["uniqueHotelCount"] = len(seen)
        result["success"] = len(seen) in totals
        result["coverageVerified"] = result["success"] and all(p["selectionEchoVerified"] for p in result["pages"])
        if mapping["method"] == "modern_official_city_id" and not seen:
            result["coverageVerified"] = False
            result["coverageNote"] = "Explicit zero was re-read, but this modern city ID is absent from the legacy city selector; zero alone does not prove no hotels"
        elif not result["coverageVerified"]:
            result["coverageNote"] = "Official search scope was not fully echoed or page counts were incomplete"
        if not result["success"]:
            raise ValueError(f"City pagination incomplete: {len(seen)} unique hotels, totals {totals}")
    except SiteBlocked as exception:
        STOP.set()
        result["error"] = str(exception)
        result["blocked"] = True
    except Exception as exception:
        result["error"] = str(exception)
    save(path, result)
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--date", default="2026-11-09")
    parser.add_argument("--checkin-date", help="Actual check-in query date; snapshot folder still uses --date")
    parser.add_argument("--city", help="Validate one named official city; does not write the national done marker")
    parser.add_argument("--workers", type=int, default=3)
    args = parser.parse_args()
    day = date.fromisoformat(args.checkin_date or args.date)
    query = {"checkInDate": day.isoformat(), "checkOutDate": (day + timedelta(days=1)).isoformat()}
    directory = ROOT / "data/ji/official" / args.date
    done_marker = directory / "legacy-lists-done.json"
    if done_marker.exists():
        save(directory / "legacy-run-audit" / f"done-before-restart-{time.time_ns()}.json", json.loads(done_marker.read_text()))
        done_marker.unlink()
    invalidated = []
    for checkpoint in (directory / "legacy-cities").glob("*.json"):
        old = json.loads(checkpoint.read_text())
        if old.get("initializationVersion") == INITIALIZATION_VERSION or old.get("invalidated"):
            continue
        audit_path = directory / "legacy-run-audit" / "pre-initialization-checkpoints" / checkpoint.name
        if not audit_path.exists():
            save(audit_path, old)
        old.update({"success": False, "coverageVerified": False, "invalidated": True,
                    "invalidationReason": "Previous query initialization/pagination version was not verified end-to-end; zero or incomplete counts are not trusted",
                    "invalidationAuditFile": str(audit_path.relative_to(ROOT))})
        save(checkpoint, old)
        invalidated.append(old["city"]["cityId"])
    if invalidated:
        save(directory / "legacy-run-audit" / f"initialization-invalidation-{time.time_ns()}.json", {"cityIds": invalidated, "count": len(invalidated)})
    all_cities = json.loads((directory / "cities.json").read_text())
    ambiguous_names = {city["cityName"] for city in all_cities
                       if len({c["provinceName"] for c in all_cities if c["cityName"] == city["cityName"]}) > 1}
    for checkpoint in (directory / "cities").glob("*.json"):
        prior = json.loads(checkpoint.read_text())
        if prior.get("hotels"):
            KNOWN_POSITIVE_CITIES.add(prior["city"]["cityName"])
    cities = [city for city in all_cities if not args.city or city["cityName"] == args.city]
    if not cities:
        raise ValueError("Requested city is not in the official city index")
    # Parent-city searches expose most IDs sooner for the parallel detail worker;
    # all subordinate official city entries are still queried afterwards.
    cities.sort(key=lambda c: (bool(c.get("parentCity")), c["provinceName"], c["cityName"], str(c["cityId"])))
    legacy = json.loads((directory / "legacy-city-index.json").read_text())["CityList"]
    by_id = {str(city["CityID"]): city for city in legacy}
    by_name = {}
    for city in legacy:
        by_name.setdefault(city["CityName"], []).append(city)
    statuses, identifiers = [], set()
    started = time.monotonic()
    pool = ThreadPoolExecutor(max_workers=args.workers)
    futures = [pool.submit(collect_city, city, directory, query, by_id, by_name, ambiguous_names) for city in cities]
    print(f"Public legacy search: {len(cities)} cities, workers={args.workers}", flush=True)
    try:
        for index, future in enumerate(as_completed(futures), 1):
            try:
                result = future.result()
            except SiteBlocked:
                STOP.set()
                break
            identifiers.update(hotel["hotelId"] for hotel in result["hotels"])
            statuses.append({"cityId": result["city"]["cityId"], "cityName": result["city"]["cityName"],
                             "success": result["success"], "hotelCount": len(result["hotels"]),
                             "coverageVerified": result.get("coverageVerified", False),
                             "reportedTotal": result.get("reportedTotal"), "error": result.get("error")})
            progress = {"completedCities": len(statuses), "totalCities": len(cities),
                        "successfulCities": sum(s["success"] for s in statuses), "uniqueHotels": len(identifiers),
                        "coverageVerifiedCities": sum(s["coverageVerified"] for s in statuses), "queryDates": query,
                        "failedCities": [s for s in statuses if not s["success"]],
                        "blocked": STOP.is_set(), "elapsedSeconds": round(time.monotonic() - started, 1)}
            save(directory / ("legacy-list-test-progress.json" if args.city else "legacy-list-progress.json"), progress)
            if index % 20 == 0 or result.get("blocked") or index == len(cities):
                print(f"Legacy: {len(statuses)}/{len(cities)} cities, {len(identifiers)} unique hotels, "
                      f"{len(progress['failedCities'])} incomplete, {progress['elapsedSeconds']}s", flush=True)
            if result.get("blocked"):
                break
    finally:
        if STOP.is_set():
            for future in futures:
                future.cancel()
        pool.shutdown(wait=True, cancel_futures=STOP.is_set())
    final = {"snapshotDate": args.date, "queryDates": query, "completedCities": len(statuses), "totalCities": len(cities),
             "testOnly": bool(args.city), "totalOfficialCityCount": len(all_cities),
             "uniqueHotels": len(identifiers), "blocked": STOP.is_set(), "cities": statuses,
             "allCityQueriesFinished": len(statuses) == len(cities),
             "failedCities": [s for s in statuses if not s["success"]],
             "coverageUnverifiedCities": [s for s in statuses if not s["coverageVerified"]],
             "elapsedSeconds": round(time.monotonic() - started, 1)}
    if args.city:
        save(directory / f"legacy-list-test-{args.city}.json", final)
    else:
        save(directory / "legacy-lists-run-report.json", final)
        save(directory / "legacy-lists-done.json", final)
    print(json.dumps({k: v for k, v in final.items() if k != "cities"}, ensure_ascii=False), flush=True)
    if STOP.is_set():
        raise SystemExit(2)


if __name__ == "__main__":
    main()
