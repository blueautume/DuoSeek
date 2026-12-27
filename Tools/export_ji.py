#!/usr/bin/env python3
"""Export only hotels observed in one Huazhu run. No network access or app changes."""

import argparse
from collections import Counter, defaultdict
import csv
import io
from pathlib import Path
import re

from probe_ji import BASE, normalize
from refresh_hotels import PROVINCES, clean, json_bytes, read

PHONE_LABELS = {
    "huazhu_official_detail": "本轮官网详情",
    "huazhu_same_day_pilot": "同日官网抽样",
    "historical_partial_match": "历史资料，未重验",
}
CSV_FIELDS = {
    "province": "省份", "city": "城市", "district": "区县", "name": "酒店名称", "address": "地址",
    "listingSource": "门店来源",
    "phone": "电话", "phoneSource": "电话来源", "isOpening": "营业标记", "isOpenResv": "开放预订",
    "isOverBooked": "满房标记", "longitude": "经度 WGS-84", "latitude": "纬度 WGS-84",
    "sourceLongitude": "官网经度", "sourceLatitude": "官网纬度", "id": "门店标识", "hotelId": "华住原始ID",
}


def csv_bytes(hotels):
    buf = io.StringIO(newline="")
    writer = csv.writer(buf)
    writer.writerow(CSV_FIELDS.values())
    for h in hotels:
        row = {**h, "phoneSource": PHONE_LABELS.get(h["phoneSource"]),
               "listingSource": "官网预订列表" if h["listingSource"] == "list" else "仅官网详情页可查"}
        values = ["是" if row[k] is True else "否" if row[k] is False else row[k] for k in CSV_FIELDS]
        writer.writerow(["'" + v if isinstance(v, str) and v.startswith(("=", "+", "-", "@")) else v
                         for v in values])
    return buf.getvalue().encode("utf-8-sig")


def add_details(run, hotels, dates, mainland):
    """The date-matched pilot and historical file can fill phones, never create listings."""
    base = run.parent.parent
    pilot = base / "validation" / run.name
    history = base / "processed" / "hotels.partial.json"
    issues, unlisted = [], []

    def match(key, source, name, lat, lon, phones):
        h = hotels.get(key)
        if not h or h["phone"] or not phones:
            return
        if (clean(name), lat, lon) != (h["name"], h["sourceLatitude"], h["sourceLongitude"]):
            issues.append({"hotelId": key, "source": source, "reason": "name or coordinate mismatch"})
            return
        parts = phones if isinstance(phones, list) else [phones]
        phone = ";".join(dict.fromkeys(p.strip() for p in parts if isinstance(p, str) and p.strip()))
        if phone:
            h.update(phone=phone, phoneSource=source)

    for path in sorted((run / "details").glob("*.json")):
        item = read(path)
        h = item.get("hotel") or {}
        if (item.get("success") is not True or str(h.get("hotelId")) != path.stem
                or str(h.get("hotelStyle")) != "2" or item.get("queryDates", dates) != dates):
            issues.append({"hotelId": path.stem, "source": "huazhu_official_detail",
                           "reason": item.get("error") or "invalid detail or different dates"})
            continue
        if path.stem not in hotels:
            check = {k: h.get(k) for k in ("hotelId", "hotelName", "cityName", "isOpening",
                                           "isOpenResv", "isOverBooked")}
            check["included"] = False
            unlisted.append(check)
            # Prior IDs only guide the lookup. All fields have to come from a current detail.
            if (h.get("isOpening") is not True or item.get("queryDates") != dates
                    or not clean(h.get("hotelName")) or not clean(h.get("hotelAddress"))):
                continue
            try:
                row = normalize(path.stem, {**h, "hotelCityArea": None}, mainland, mainland[str(h["cityId"])])
            except (KeyError, ValueError, TypeError) as error:
                check["error"] = str(error)
                continue
            hotels[path.stem] = {**row, "queryCityIds": [], "listingSource": "detail_only"}
            check["included"] = True
        match(path.stem, "huazhu_official_detail", h["hotelName"], h["lat"], h["lon"], h.get("phones"))

    if (pilot / "validation-report.json").exists() and (pilot / "sample-hotels.json").exists():
        queries = read(pilot / "validation-report.json")["queries"]
        if dates and queries and all(all(q.get(k) == v for k, v in dates.items()) for q in queries):
            for h in read(pilot / "sample-hotels.json"):
                if h["brand"] == "ji":
                    match(h["hotelId"], "huazhu_same_day_pilot", h["name"], h["sourceLatitude"],
                          h["sourceLongitude"], h["phone"])
    if history.exists():
        for h in read(history):
            match(h["id"], "historical_partial_match", h["name"], h["latitude"], h["longitude"], h["phone"])
    return issues, unlisted


def outcome(checkpoint):
    if checkpoint is None:
        return "unqueried"
    rows, total, pages = checkpoint["hotels"], checkpoint.get("reportedTotal"), checkpoint["pages"]
    ids = {str(h.get("hotelId") or "") for h in rows}
    if (checkpoint.get("success") is not True or total != len(rows) or len(ids) != total
            or "" in ids or not pages or sum(p.get("returnedRows", 0) for p in pages) != total):
        return "incomplete"
    for index, page in enumerate(pages, 1):
        if page.get("pageIndex") != index or page.get("reportedTotal") != total:
            return "incomplete"
    return "positive" if total else "zero"


def complete_districts(records, mainland):
    """Keep the original area. Only supplement from an explicit local address prefix."""
    children = defaultdict(set)
    for c in mainland.values():
        if c["parentCity"]:
            name = c["cityName"]
            label = name if name.endswith(("县", "区", "旗", "市")) else name + "市"
            children[c["provinceName"], c["parentCity"]].add(label)
    for r in records:
        r["districtSource"] = "official_list" if r["district"] else None
        if r["district"] or not r["address"]:
            continue
        province, city = r["province"], r["city"]
        matches = set()
        for pos, part in enumerate(re.split(r"[(（]", r["address"])):
            prefix = part.strip().removeprefix(province)
            for label in children[province, city]:
                if pos and label[:-1] not in r["name"]:
                    continue
                if prefix.startswith((label, city + label, city + "市" + label)):
                    matches.add(label)
        if len(matches) == 1:
            r.update(district=matches.pop(), districtSource="official_address_and_city_index")


def build(run):
    index = read(run / "cities.json")
    mainland = {str(c["cityId"]): c for c in index if c["provinceName"] in PROVINCES.values()}
    if not mainland or len({str(c["cityId"]) for c in index}) != len(index):
        raise ValueError("Empty or ambiguous city directory")
    checkpoints = {p.stem: read(p) for p in sorted((run / "cities").glob("*.json"))}
    hotels, queries, rejected, conflicts = {}, [], [], []
    counts = {k: Counter(positive=0, zero=0, incomplete=0, unqueried=0) for k in ("primary", "child")}
    dates, row_count, repeats = None, 0, 0
    child_only = set()
    # Process parent searches first so child-only additions are directly measurable.
    for cid, city in sorted(mainland.items(), key=lambda c: (bool(c[1]["parentCity"]), c[0])):
        level = "child" if city["parentCity"] else "primary"
        item = checkpoints.get(cid)
        result = outcome(item)
        counts[level][result] += 1
        if not item and level == "child":
            continue
        query = {"cityId": cid, "city": city["cityName"], "province": city["provinceName"],
                 "parentCity": city["parentCity"], "result": result}
        queries.append(query)
        if not item:
            continue
        if str(item["city"]["cityId"]) != cid or (dates and item["queryDates"] != dates):
            raise ValueError(f"Mixed query dates or mismatched checkpoint for {cid}")
        dates = item["queryDates"]
        rows = item["hotels"]
        query.update(reportedTotal=item.get("reportedTotal"), pages=len(item["pages"]), rows=len(rows))
        if item.get("error"):
            query["error"] = item["error"]
        row_count += len(rows)
        for h in rows:
            key = str(h.get("hotelId") or "").strip()
            try:
                if not key or str(h.get("hotelStyle")) != "2" or not clean(h.get("hotelName")):
                    raise ValueError("missing ID/name or wrong brand")
                row = normalize(key, h, mainland, city)
            except (KeyError, ValueError, TypeError) as error:
                rejected.append({"cityId": cid, "hotelId": key, "name": h.get("hotelName"), "error": str(error)})
                continue
            if key in hotels:
                repeats += 1
                old = hotels[key]
                mismatch = [k for k, v in row.items() if old[k] != v]
                if mismatch:
                    conflicts.append({"hotelId": key, "keptCityId": old["queryCityIds"][0],
                                      "otherCityId": cid, "fields": mismatch})
                if cid not in old["queryCityIds"]:
                    old["queryCityIds"].append(cid)
            else:
                hotels[key] = {**row, "queryCityIds": [cid], "listingSource": "list"}
                if level == "child":
                    child_only.add(key)

    if not hotels:
        raise ValueError("No eligible live listings. Existing outputs left unchanged.")
    list_ids = set(hotels)
    phone_issues, unlisted = add_details(run, hotels, dates, mainland)
    records = sorted(hotels.values(), key=lambda h: (h["province"], h["city"], h["name"], h["hotelId"]))
    complete_districts(records, mainland)
    provinces = Counter(h["province"] for h in records)
    phones = Counter(h["phoneSource"] for h in records if h["phone"])
    history_report = run.parent.parent / "processed" / "partial-report.json"
    history_date = read(history_report).get("snapshotDate") if history_report.exists() else None
    report = {
        "snapshot": run.name, "queryDates": dates, "nationalCoverageVerified": False,
        "scope": "本轮中国大陆全季预订列表的有效门店，另补入本轮官网详情可查且标记营业的门店。零条结果不能证明没有门店。",
        "source": BASE, "hotelStyle": 2, "sourceCoordinateSystem": "GCJ-02 (inferred)",
        "coordinateSystem": "WGS-84", "deduplication": "按华住 hotelId 去重，优先主目的地，冲突字段另列。",
        "sourceFiles": {
            "list": f"official/{run.name}/cities/{{cityId}}.json",
            "huazhu_official_detail": f"official/{run.name}/details/{{hotelId}}.json",
            "huazhu_same_day_pilot": f"validation/{run.name}/sample-hotels.json",
            "historical_partial_match": "processed/hotels.partial.json", "historicalSnapshot": history_date,
        },
        "summary": {
            "primaryPages": sum(q.get("pages", 0) for q in queries if not q["parentCity"]),
            "childPages": sum(q.get("pages", 0) for q in queries if q["parentCity"]),
            "liveRows": row_count, "rejectedRows": len(rejected), "duplicateRows": repeats,
            "uniqueListHotels": len(list_ids), "detailOnlyHotels": len(hotels) - len(list_ids),
            "uniqueHotels": len(records), "childOnlyHotels": len(child_only), "provinces": len(provinces),
            "cities": len({(h["province"], h["city"]) for h in records}),
            "flaggedOpen": sum(h["isOpening"] is True for h in records),
            "withAddress": sum(bool(h["address"]) for h in records),
            "withDistrict": sum(bool(h["district"]) for h in records),
            "districtSources": dict(Counter(h["districtSource"] for h in records if h["district"])),
            "flaggedOverBooked": sum(h["isOverBooked"] is True for h in records),
            "flaggedOpenForReservations": sum(h["isOpenResv"] is True for h in records),
            "withPhone": sum(phones.values()), "phoneSources": dict(phones),
        },
        "phoneSources": PHONE_LABELS, "phoneIssues": phone_issues, "detailsOutsideList": unlisted,
        "provinceCounts": {p: provinces[p] for p in PROVINCES.values()},
        "destinations": {k: {"total": sum(c.values()), **c} for k, c in counts.items()},
        "notFlaggedOpenIds": [h["hotelId"] for h in records if h["isOpening"] is not True],
        "childOnlyIds": sorted(child_only), "rejectedRows": rejected, "conflicts": conflicts,
        "outOfScopeCheckpoints": sorted(set(checkpoints) - set(mainland)), "queries": queries,
    }
    previous = run.parent.parent / "processed" / "hotels.partial.json"
    if previous.exists():
        prior = {h["id"]: h for h in read(previous)}
        report["previousPartialComparison"] = {
            "snapshot": history_date, "previousIds": len(prior), "matchedIds": len(prior.keys() & hotels.keys()),
            "previousIdsNotObserved": sorted(prior.keys() - hotels.keys()),
            "previousIdsNotListed": sorted(prior.keys() - list_ids),
            "note": "matchedIds 包含当日详情补录。旧样本只用于核对，不凭历史记录新增门店。",
        }
    return records, report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", required=True, type=Path, help="data/ji/official/YYYY-MM-DD")
    run = parser.parse_args().run.resolve()
    hotels, report = build(run)
    folder = run.parent.parent / "processed" / run.name
    folder.mkdir(parents=True, exist_ok=True)
    for filename, data in (("hotels.json", json_bytes(hotels)), ("hotels.csv", csv_bytes(hotels)),
                           ("report.json", json_bytes(report))):
        tmp = folder / (filename + ".tmp")
        tmp.write_bytes(data)
        tmp.replace(folder / filename)
    print(folder, report["summary"], report["destinations"])


if __name__ == "__main__":
    main()
