"""Collect official JI hotel lists using the public city search and pagination.

Only hotel metadata is saved. Rates, room inventories, cookies and credentials
are neither required nor retained. Successful city checkpoints are resumable.
"""

import argparse
import fcntl
from concurrent.futures import ThreadPoolExecutor, as_completed, wait, FIRST_COMPLETED
from datetime import date, datetime, timedelta
from pathlib import Path
import json
import math
import os
import subprocess
import threading
import time
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
BASE = "https://hweb-hotel.huazhu.com/hotels"
LIST_FIELDS = (
    "hotelId", "hotelName", "hotelStyle", "hotelStyleName", "cityId", "cityName",
    "province", "hotelCityArea", "hotelAddress", "hotelAddressShort", "lat", "lon",
    "isDomestic", "hotelNation", "isOpening", "isOpenResv", "isOverBooked", "businessDate",
)
RATE_PATH = ROOT / "data/ji/official/request-rate.json"


def rate_slot():
    """Share a conservative request rate across all collectors and threads."""
    RATE_PATH.parent.mkdir(parents=True, exist_ok=True)
    with RATE_PATH.open("a+") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        handle.seek(0)
        try:
            state = json.load(handle)
        except (ValueError, json.JSONDecodeError):
            state = {}
        delay = max(0, state.get("nextRequestAt", 0) - time.time())
        if delay:
            time.sleep(delay)
        state["nextRequestAt"] = time.time() + max(.8, state.get("intervalSeconds", .8))
        handle.seek(0)
        handle.truncate()
        json.dump(state, handle)
        handle.flush()
        fcntl.flock(handle, fcntl.LOCK_UN)


def access_cooldown():
    with RATE_PATH.open("a+") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        handle.seek(0)
        try:
            state = json.load(handle)
        except (ValueError, json.JSONDecodeError):
            state = {}
        state["nextRequestAt"] = max(state.get("nextRequestAt", 0), time.time() + 60)
        state["intervalSeconds"] = max(1.5, state.get("intervalSeconds", .8))
        state["restrictionResponses"] = state.get("restrictionResponses", 0) + 1
        handle.seek(0)
        handle.truncate()
        json.dump(state, handle)
        handle.flush()
        fcntl.flock(handle, fcntl.LOCK_UN)


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(f".tmp-{os.getpid()}-{threading.get_ident()}")
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    temporary.replace(path)


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def fetch(route, parameters, attempts=3):
    error = None
    for attempt in range(attempts):
        rate_slot()
        response = subprocess.run(
            ["curl", "-sS", "--max-time", "40", "-w", "\n%{http_code}",
             BASE + route + "?" + urlencode(parameters)], capture_output=True, text=True,
        )
        body, _, status = response.stdout.rpartition("\n")
        if status in ("401", "403"):
            raise RuntimeError(f"Access requires authorization or is denied (HTTP {status})")
        if status == "418":
            access_cooldown()
            raise RuntimeError("Official site returned HTTP 418; paused shared requests for cooldown")
        try:
            if response.returncode or status != "200":
                raise ValueError(f"HTTP {status or 'transport failure'}: {response.stderr[:120]}")
            payload = json.loads(body)
            if str(payload.get("code")) != "200" or not isinstance(payload.get("content"), dict):
                raise ValueError(f"API code {payload.get('code')}: {payload.get('message')}")
            return payload["content"]
        except (ValueError, json.JSONDecodeError) as exception:
            error = str(exception)
        if attempt + 1 < attempts:
            time.sleep(5 * (attempt + 1) if status == "429" else 1 + attempt)
    raise RuntimeError(error or "No valid response")


def date_query(snapshot_date):
    day = date.fromisoformat(snapshot_date)
    return {"checkInDate": day.isoformat(), "checkOutDate": (day + timedelta(days=1)).isoformat()}


def collect_city(city, directory, query):
    path = directory / "cities" / f"{city['cityId']}.json"
    if path.exists():
        cached = read_json(path)
        if cached.get("success") and cached.get("queryDates") == query:
            return cached
    started = time.monotonic()
    hotels, pages, uuid, seen = [], [], None, set()
    result = {"city": city, "queryDates": query, "success": False, "hotels": hotels, "pages": pages}
    parameters = {**query, "cityName": city["cityName"], "pageSize": 20,
                  "sortBy": 0, "hotelStyle": "2", "keyword": ""}
    try:
        page, page_count = 1, 1
        while page <= page_count:
            params = {**parameters, "pageIndex": page}
            if uuid:
                params["uuid"] = uuid
            content = fetch("/hotel/list", params)
            raw = content.get("hotelList")
            if not isinstance(raw, list):
                raise ValueError("Missing official hotelList")
            if int(str(content.get("pageIndex") or page).strip()) != page:
                raise ValueError("Server returned a different page index")
            total = int(str(content.get("totalCount") or 0).strip() or "0")
            if page == 1:
                result["reportedTotal"] = total
                page_count = math.ceil(total / 20) if total else 1
                uuid = content.get("uuid")
            new_count, wrong_brand = 0, []
            for hotel in raw:
                if str(hotel.get("hotelStyle")) != "2":
                    wrong_brand.append(str(hotel.get("hotelId")))
                    continue
                identifier = str(hotel.get("hotelId") or "")
                if not identifier:
                    raise ValueError("Official row has no hotel ID")
                if identifier not in seen:
                    seen.add(identifier)
                    hotels.append({key: hotel.get(key) for key in LIST_FIELDS})
                    new_count += 1
            pages.append({"pageIndex": page, "reportedTotal": total, "returnedRows": len(raw),
                          "newUniqueRows": new_count, "wrongBrandIds": wrong_brand,
                          "tryToFind": content.get("tryToFind"), "tryDistance": content.get("tryDistance")})
            if wrong_brand:
                raise ValueError("Brand filter returned another hotel brand")
            if total and not raw:
                raise ValueError("Unexpected empty page before reported total")
            page += 1
            time.sleep(.2)
        totals = sorted({p["reportedTotal"] for p in pages})
        result["reportedTotals"] = totals
        result["uniqueHotelCount"] = len(hotels)
        result["pageCount"] = len(pages)
        result["success"] = len(hotels) in totals
        if not result["success"]:
            result["error"] = f"Pagination count mismatch: {len(hotels)} unique, totals {totals}"
    except Exception as exception:
        result["error"] = str(exception)
        result["uniqueHotelCount"] = len(hotels)
    result["elapsedSeconds"] = round(time.monotonic() - started, 2)
    write_json(path, result)
    return result


def collect_lists(args):
    directory = ROOT / "data/ji/official" / args.date
    cities = read_json(directory / "cities.json")
    selected = [city for index, city in enumerate(cities) if index % args.shard_count == args.shard_index]
    progress_path = directory / f"list-progress-{args.shard_index}.json"
    statuses, identifiers = [], set()
    started = time.monotonic()
    print(f"Shard {args.shard_index}: {len(selected)} official city entries", flush=True)
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        jobs = [pool.submit(collect_city, city, directory, date_query(args.checkin_date or args.date)) for city in selected]
        for index, future in enumerate(as_completed(jobs), 1):
            result = future.result()
            identifiers.update(str(h["hotelId"]) for h in result["hotels"])
            statuses.append({"cityId": result["city"]["cityId"], "cityName": result["city"]["cityName"],
                             "success": result["success"], "hotelCount": len(result["hotels"]),
                             "error": result.get("error")})
            progress = {"completedCities": index, "totalCities": len(selected), "uniqueHotels": len(identifiers),
                        "failedCities": [s for s in statuses if not s["success"]],
                        "elapsedSeconds": round(time.monotonic() - started, 1)}
            write_json(progress_path, progress)
            if index % 30 == 0 or index == len(selected):
                print(f"Shard {args.shard_index}: {index}/{len(selected)} cities, {len(identifiers)} hotels, "
                      f"{len(progress['failedCities'])} incomplete, {progress['elapsedSeconds']}s", flush=True)
    write_json(directory / f"lists-done-{args.shard_index}.json", {**progress, "cities": statuses})


def collect_detail(identifier, directory, query):
    path = directory / "details" / f"{identifier}.json"
    if path.exists():
        cached = read_json(path)
        if cached.get("success") and cached.get("queryDates") == query:
            return cached
    result = {"hotelId": identifier, "queryDates": query, "success": False}
    try:
        content = fetch("/hotel/detail", {**query, "hotelId": identifier})
        if str(content.get("hotelId")) != identifier or str(content.get("hotelStyle")) != "2":
            raise ValueError("Official detail identity or brand does not match")
        fields = ("hotelId", "hotelName", "hotelStyle", "hotelStyleName", "cityId", "cityName",
                  "countryName", "domestic", "hotelAddress", "hotelAddressShort", "lat", "lon",
                  "phones", "isOpening", "isOpenResv", "isOverBooked", "businessDate")
        result["hotel"] = {key: content.get(key) for key in fields}
        result["success"] = True
    except Exception as exception:
        result["error"] = str(exception)
    write_json(path, result)
    time.sleep(.25)
    return result


def collect_details(args):
    """Consume city checkpoints while list collection is still running."""
    directory = ROOT / "data/ji/official" / args.date
    known, scanned, statuses, pending = set(), {}, {}, {}
    query = date_query(args.checkin_date or args.date)
    started, printed = time.monotonic(), 0
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        while True:
            for path in (directory / "cities").glob("*.json"):
                stamp = path.stat().st_mtime_ns
                if scanned.get(path.name) == stamp:
                    continue
                content = read_json(path)
                scanned[path.name] = stamp
                for row in content["hotels"]:
                    identifier = str(row["hotelId"])
                    if identifier not in known:
                        known.add(identifier)
                        pending[pool.submit(collect_detail, identifier, directory, query)] = identifier
            if pending:
                done, _ = wait(pending, timeout=2, return_when=FIRST_COMPLETED)
                for job in done:
                    identifier = pending.pop(job)
                    result = job.result()
                    statuses[identifier] = {"hotelId": identifier, "success": result["success"],
                                            "error": result.get("error")}
            else:
                time.sleep(2)
            failures = [s for s in statuses.values() if not s["success"]]
            progress = {"discoveredHotels": len(known), "completedDetails": len(statuses),
                        "queuedOrRunning": len(pending), "failedDetails": failures,
                        "elapsedSeconds": round(time.monotonic() - started, 1)}
            write_json(directory / "detail-progress.json", progress)
            if len(statuses) - printed >= 100:
                printed = len(statuses)
                print(f"Details: {len(statuses)}/{len(known)}, {len(failures)} incomplete, "
                      f"{progress['elapsedSeconds']}s", flush=True)
            lists_finished = all((directory / f"lists-done-{i}.json").exists() for i in range(args.shard_count))
            if lists_finished and not pending:
                # One extra scan after the last writer's done marker makes the
                # consumer include even the final city checkpoint.
                unseen = any(scanned.get(p.name) != p.stat().st_mtime_ns for p in (directory / "cities").glob("*.json"))
                if not unseen:
                    break
    write_json(directory / "details-done.json", progress)
    print(json.dumps(progress, ensure_ascii=False, indent=2), flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("phase", choices=["lists", "details"])
    parser.add_argument("--date", required=True)
    parser.add_argument("--shard-index", type=int, default=0)
    parser.add_argument("--shard-count", type=int, default=1)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--checkin-date")
    args = parser.parse_args()
    if args.phase == "lists":
        collect_lists(args)
    else:
        collect_details(args)


if __name__ == "__main__":
    main()
