"""Paced, resumable JI city search. Run from the repository with python3 -m Tools.collect_ji."""
import argparse
from collections import Counter
from datetime import date, datetime, timedelta
import fcntl
import json
import math
import subprocess
import time
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

from scripts.collect_ji_hotels import BASE, LIST_FIELDS, date_query, read_json, write_json
from Tools.refresh_hotels import PROVINCES, ROOT

TZ = ZoneInfo("Asia/Shanghai")
PAGE_SIZE = 20
# Start with large markets, then cover the rest of the parent destinations.
MAJOR = "上海 北京 成都 杭州 广州 深圳 苏州 南京 重庆 西安 武汉 天津 青岛 长沙 郑州 宁波 昆明 合肥 厦门 济南 沈阳 无锡 大连 福州 哈尔滨 南昌 石家庄 长春 南宁 温州 贵阳 太原 乌鲁木齐 兰州 呼和浩特 海口 银川 西宁 拉萨".split()


def stamp():
    return datetime.now(TZ).isoformat(timespec="seconds")


class AccessStopped(Exception):
    pass


class Client:
    def __init__(self, folder, deadline, interval):
        self.folder, self.deadline, self.interval = folder, deadline, interval
        self.state = folder / "requests.json"
        self.stats = read_json(self.state) if self.state.exists() else {"count": 0, "startedAt": stamp()}
        self.next = self.stats.get("lastStart", 0) + interval

    def get(self, route, params):
        wait = max(0, self.next - time.time())
        if time.time() + wait + 26 >= self.deadline:
            raise TimeoutError("time budget reached")
        time.sleep(wait)
        if (self.folder / "STOP").exists():
            raise AccessStopped("paused")
        now = time.time()
        self.next = now + self.interval
        self.stats.update(count=self.stats["count"] + 1, lastStart=now, lastRequestAt=stamp(),
                          lastQuery=params.get("cityName") or params.get("hotelId"), intervalSeconds=self.interval)
        write_json(self.state, self.stats)
        url = BASE + route + ("?" + urlencode(params) if params else "")
        reply = subprocess.run(["curl", "-sS", "--compressed", "--max-time", "25",
                                "-w", "\n%{http_code}", url], text=True, capture_output=True)
        body, _, status = reply.stdout.rpartition("\n")
        if reply.returncode or status in ("500", "502", "503", "504"):
            raise ValueError(f"Transport error {reply.returncode}, HTTP {status}")
        if status != "200":
            raise AccessStopped(f"HTTP {status}")
        try:
            data = json.loads(body)
        except ValueError:
            raise AccessStopped("Non-JSON response") from None
        if str(data.get("code")) != "200" or not isinstance(data.get("content"), dict):
            raise AccessStopped(f"Unexpected API response, code {data.get('code')}")
        return data["content"]


def collect(client, city, query):
    target = client.folder / "cities" / (str(city["cityId"]) + ".json")
    previous = read_json(target) if target.exists() else None
    # Leave an existing checkpoint intact until the repeat search is complete.
    path = (client.folder / "rechecks" / f"{target.stem}-{time.time_ns()}.json") if previous else target
    result = dict(city=city, queryDates=query, hotels=[], pages=[], success=False, reportedTotal=None,
                  startedAt=stamp(), hotelStyle=2)
    params = dict(**query, cityName=city["cityName"], pageSize=PAGE_SIZE, sortBy=0, hotelStyle="2", keyword="")
    seen, last, page = set(), 1, 1
    try:
        while page <= last:
            content = client.get("/hotel/list", {**params, "pageIndex": page})
            rows = content["hotelList"]
            value = content["totalCount"]
            if not str(value).strip().isdigit():
                raise ValueError("No numeric result count")
            total = int(value)
            if page == 1:
                result["reportedTotal"] = total
                last = max(1, math.ceil(total / PAGE_SIZE))
                if last > 1:
                    if not content.get("uuid"):
                        raise ValueError("Missing page cursor")
                    params["uuid"] = content["uuid"]
            if (not isinstance(rows, list) or total != result["reportedTotal"] or not 0 <= total <= 2000
                    or (total and int(content["pageIndex"]) != page)
                    or len(rows) != min(PAGE_SIZE, total - (page - 1) * PAGE_SIZE)):
                raise ValueError(f"Inconsistent pagination on page {page}")
            if content.get("tryToFind") or content.get("tryDistance"):
                raise ValueError("Expanded search scope")
            for h in rows:
                key = str(h.get("hotelId") or "").strip()
                if not key or str(h["hotelStyle"]) != "2" or key in seen:
                    raise ValueError(f"Invalid or repeated hotel on page {page}")
                result["hotels"].append({k: h.get(k) for k in LIST_FIELDS})
                seen.add(key)
            result["pages"].append(dict(pageIndex=page, reportedTotal=total, returnedRows=len(rows)))
            result["success"] = len(seen) == total
            result["updatedAt"] = stamp()
            write_json(path, result)
            page += 1
    except (ValueError, KeyError, TypeError, AccessStopped, TimeoutError) as exc:
        result.update(error=str(exc), success=False, updatedAt=stamp())
        write_json(path, result)
        if isinstance(exc, (AccessStopped, TimeoutError)):
            raise
    if previous and result["success"] and (result["hotels"] or not previous["hotels"]):
        write_json(path, previous)
        write_json(target, result)
    elif previous:
        return previous
    return result


def details(client, keys, query):
    for key in dict.fromkeys(keys):
        path = client.folder / "details" / (key + ".json")
        if path.exists() and read_json(path).get("success"):
            continue
        entry = dict(hotelId=key, queryDates=query, success=False)
        try:
            row = client.get("/hotel/detail", {**query, "hotelId": key})
            if str(row.get("hotelId")) != key or str(row.get("hotelStyle")) != "2":
                raise ValueError("Unexpected hotel or brand")
            fields = ("hotelId", "hotelStyle", "hotelName", "cityId", "cityName", "hotelAddress",
                      "hotelNation", "lat", "lon", "phones", "isOpening", "isOpenResv", "isOverBooked")
            entry.update(hotel={k: row.get(k) for k in fields}, success=True)
        except ValueError as exc:
            entry["error"] = str(exc)
        entry["updatedAt"] = stamp()
        write_json(path, entry)
        print(stamp(), "detail", key, entry["success"], flush=True)


def run(folder, args, deadline):
    client = Client(folder, deadline, args.interval)
    index = folder / "cities.json"
    if not index.exists():
        cities = client.get("/city/getCityList", {})["cityList"]
        fields = ("cityId", "cityName", "parentCity", "provinceName", "nationName", "domestic", "overseas", "disPlayName")
        write_json(index, [{k: c[k] for k in fields} for c in cities])
    cities = read_json(index)
    names = Counter(c["cityName"] for c in cities)
    parents = [c for c in cities if c["provinceName"] in PROVINCES.values() and not c["parentCity"]]
    if not parents or len({str(c["cityId"]) for c in cities}) != len(cities):
        raise ValueError("Unexpected city index")
    parents.sort(key=lambda c: MAJOR.index(c["cityName"]) if c["cityName"] in MAJOR else len(MAJOR))
    query = date_query((args.date + timedelta(days=1)).isoformat())
    if args.review or args.details:
        by_name = {c["cityName"]: c for c in cities if names[c["cityName"]] == 1
                   and c["provinceName"] in PROVINCES.values()}
        if set(args.review) - set(by_name) or not all(k.isalnum() for k in args.details):
            raise ValueError("Ambiguous or unknown destination, or invalid hotel ID")
        review = {"startedAt": stamp(), "queryDates": query, "cities": []}
        path = folder / f"review-{time.time_ns()}.json"
        try:
            for name in dict.fromkeys(args.review):
                result = collect(client, by_name[name], query)
                review["cities"].append({"name": name, "success": result["success"], "rows": len(result["hotels"])})
                write_json(path, review)
                print(stamp(), name, result["success"], len(result["hotels"]), flush=True)
            details(client, args.details, query)
        except (AccessStopped, TimeoutError) as exc:
            review["stopped"] = str(exc)
            print("Stopped:", exc, flush=True)
        finally:
            review["finishedAt"] = stamp()
            write_json(path, review)
        return
    progress = dict(queryDates=query, destinations=len(parents), phase="parents", stopped=None)
    ids, errors, zeros = set(), [], []
    try:
        for city in parents:
            name = city["cityName"]
            if names[name] != 1:
                errors.append([name, "Ambiguous city name"])
                continue
            path = folder / "cities" / (str(city["cityId"]) + ".json")
            result = read_json(path) if path.exists() else {}
            cached = result.get("success") and result.get("queryDates") == query
            if not cached:
                result = collect(client, city, query)
            ids.update(str(h["hotelId"]) for h in result["hotels"])
            if not result["success"]:
                errors.append([name, result.get("error")])
            elif not result["hotels"]:
                zeros.append(name)
            progress.update(completed=progress.get("completed", 0) + 1, updatedAt=stamp(), uniqueIds=len(ids),
                            errors=errors, zeroQueries=zeros, lastCity=name)
            write_json(folder / "progress.json", progress)
            if not cached:
                print(stamp(), progress["completed"], name, len(result["hotels"]), len(ids), result.get("error",""), flush=True)
        progress["phase"] = "parents_queried"
    except (AccessStopped, TimeoutError) as exc:
        progress.update(stopped=str(exc), stoppedAt=stamp())
        print("Stopped:", exc, flush=True)
    finally:
        write_json(folder / "progress.json", progress)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--date", type=date.fromisoformat, required=True)
    parser.add_argument("--until", type=datetime.fromisoformat, required=True)
    parser.add_argument("--interval", type=float, default=6.2)
    parser.add_argument("--review", nargs="+", default=[], help="Only recheck these city or county names")
    parser.add_argument("--details", nargs="+", default=[], help="Only fetch these detail IDs after any rechecks")
    args = parser.parse_args()
    if not 5 <= args.interval <= 3600 or not args.until.tzinfo:
        parser.error("Set interval >= 5 seconds and --until with timezone")
    folder = ROOT / "data/ji/official" / args.date.isoformat()
    folder.mkdir(exist_ok=True, parents=True)
    with (folder / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        run(folder, args, args.until.timestamp())
