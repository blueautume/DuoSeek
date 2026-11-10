"""Build a traceable nine-field JI dataset from collected official metadata.

Without --finalize the filename explicitly marks the data as partial. Hotel
membership comes from observed official brand-2 list rows, never guessed POIs.
"""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
import json
import math
import re

from ji_public_web import ROOT, save

FIELDS = ("id", "name", "province", "city", "district", "address", "phone", "longitude", "latitude")


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def clean(value):
    if value is None:
        return None
    return re.sub(r"\s+", " ", str(value)).strip() or None


def valid_coordinate(value, limit):
    try:
        value = float(value)
    except (TypeError, ValueError):
        return None
    return value if math.isfinite(value) and value != 0 and abs(value) <= limit else None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--date", required=True)
    parser.add_argument("--finalize", action="store_true")
    args = parser.parse_args()
    official = ROOT / "data/ji/official" / args.date
    destination = ROOT / "data/ji/processed"
    cities = read(official / "cities.json")
    city_by_id = {str(row["cityId"]): row for row in cities}
    city_by_name = defaultdict(list)
    for row in cities:
        city_by_name[row["cityName"]].append(row)
    legacy_city_by_id = {str(row["CityID"]): row for row in read(official / "legacy-city-index.json")["CityList"]}
    metadata, source_paths, query_cities = {}, defaultdict(set), defaultdict(set)

    def record(row, source, priority, query_city=None):
        identifier = clean(row.get("hotelId", row.get("id")))
        if not identifier or str(row.get("hotelStyle", 2)) != "2":
            return
        entry = metadata.setdefault(identifier, {"values": {}, "priority": {}, "status": set()})
        values = {
            "name": row.get("hotelName", row.get("name")), "province": row.get("province"),
            "city": row.get("cityName", row.get("city")), "cityId": row.get("cityId"),
            "district": row.get("hotelCityArea", row.get("district")),
            "address": row.get("hotelAddress", row.get("address")),
            "longitude": row.get("lon", row.get("longitude")),
            "latitude": row.get("lat", row.get("latitude")),
        }
        # A validated official query echo plus the same city at the start of
        # the official display name provides a useful fallback for guest-only
        # records whose details are not publicly available.
        name = clean(values["name"]) or ""
        if query_city and name.startswith("全季" + query_city["cityName"]):
            if not clean(values["city"]):
                values["city"] = query_city["cityName"]
                values["cityId"] = query_city["cityId"]
            if not clean(values["province"]):
                values["province"] = query_city["provinceName"]
        for key, value in values.items():
            if value in (None, ""):
                continue
            if priority >= entry["priority"].get(key, -1):
                entry["values"][key] = value
                entry["priority"][key] = priority
        if row.get("sourceStatusText"):
            entry["status"].add(row["sourceStatusText"])
        source_paths[identifier].add(str(source.relative_to(ROOT)))
        if query_city:
            query_cities[identifier].add(query_city["cityId"])

    validation = ROOT / "data/ji/validation" / args.date
    new_seed = read(validation / "new-api-validation.json")
    for row in new_seed["listSamples"]:
        record(row, validation / "new-api-validation.json", 2)
    old_seed = read(validation / "legacy-validation.json")
    for city in old_seed["cities"]:
        for row in city["hotels"]:
            seed = dict(row)
            # The validated sample includes the official query-city echo and
            # a matching city prefix in these displayed hotel names.
            if clean(seed.get("name", seed.get("hotelName", ""))).startswith("全季" + city["city"]):
                seed["cityName"] = city["city"]
            record(seed, validation / "legacy-validation.json", 1)
    checkpoints = []
    for folder, priority in (("cities", 3), ("legacy-cities", 4)):
        for path in sorted((official / folder).glob("*.json")):
            payload = read(path)
            checkpoints.append({"source": folder, "cityId": payload["city"]["cityId"],
                                "success": bool(payload.get("success")),
                                "coverageVerified": payload.get("coverageVerified"),
                                "error": payload.get("error")})
            for row in payload.get("hotels", []):
                record(row, path, priority, payload["city"])

    reference_districts = defaultdict(set)
    raw_atour = ROOT / "data/raw/全国亚朵地点_20260805.json"
    if raw_atour.exists():
        for row in read(raw_atour)["hotels"]:
            if row.get("district") and row.get("province"):
                reference_districts[row["province"]].add(row["district"])

    hotels, details_missing, login_ids, rejected_brands, geography_issues = [], [], [], [], []
    provenance = []
    for identifier, entry in sorted(metadata.items(), key=lambda pair: int(pair[0])):
        value = entry["values"]
        detail, detail_path = None, None
        for folder in ("legacy-details", "details"):
            path = official / folder / f"{identifier}.json"
            if path.exists():
                payload = read(path)
                brand_error = re.search(r"Unexpected official brand code:\s*(\S+)", payload.get("error") or "")
                if brand_error and brand_error.group(1) != "2":
                    rejected_brands.append(identifier)
                    detail = {"hotelStyle": brand_error.group(1)}
                    break
                if payload.get("requiresLogin") or "requires login" in (payload.get("error") or ""):
                    login_ids.append(identifier)
                if payload.get("success"):
                    detail, detail_path = payload.get("hotel"), path
                    break
        if detail is None:
            seed_detail = next((row for row in new_seed["detailSamples"] if row["id"] == identifier), None)
            if seed_detail:
                detail = {"hotelId": identifier, "hotelStyle": 2, "hotelName": seed_detail["name"],
                          "cityName": seed_detail["city"], "hotelAddress": seed_detail["address"],
                          "phones": [seed_detail["phone"]], "lon": seed_detail["longitude"], "lat": seed_detail["latitude"]}
                detail_path = validation / "new-api-validation.json"
        if detail is not None and str(detail.get("hotelStyle")) != "2":
            rejected_brands.append(identifier)
            continue
        if detail is None:
            details_missing.append(identifier)
        else:
            source_paths[identifier].add(str(detail_path.relative_to(ROOT)))

        detail = detail or {}
        actual_city = clean(detail.get("cityName")) or clean(value.get("city"))
        actual_city_id = clean(detail.get("cityId")) or clean(value.get("cityId"))
        city_entry = city_by_id.get(actual_city_id)
        if city_entry and actual_city and not (city_entry["cityName"] == actual_city or
                city_entry["cityName"].startswith(actual_city) or actual_city.startswith(city_entry["cityName"])):
            city_entry = None
        if city_entry is None and actual_city_id in legacy_city_by_id:
            old_city = legacy_city_by_id[actual_city_id]
            if not actual_city or old_city["CityName"] == actual_city or old_city["CityName"].startswith(actual_city):
                actual_city = old_city["CityName"]
        choices = city_by_name.get(actual_city, [])
        province = clean(value.get("province"))
        if province is None and city_entry:
            province = city_entry["provinceName"]
        if province is None and clean(value.get("cityId")) in city_by_id:
            province = city_by_id[clean(value["cityId"])]["provinceName"]
        if province is None and len({row["provinceName"] for row in choices}) == 1:
            province = choices[0]["provinceName"]
        address = clean(value.get("address")) or clean(detail.get("hotelAddress"))
        if province is None and address:
            province = next((p for p in sorted({row["provinceName"] for row in cities}, key=len, reverse=True)
                             if address.startswith(p)), None)
        district = clean(value.get("district"))
        district_source = "official_list" if district else None
        if district is None and province and address:
            prefix = address
            for label in (province, actual_city, (actual_city + "市") if actual_city else None):
                if label and prefix.startswith(label):
                    prefix = prefix[len(label):]
            district = next((d for d in sorted(reference_districts[province], key=len, reverse=True)
                             if prefix.startswith(d)), None)
            if district:
                district_source = "explicit_official_address_text"
        if not province or not actual_city:
            geography_issues.append(identifier)

        phones = detail.get("phones") or []
        if isinstance(phones, str):
            phones = [phones]
        phone = ";".join(dict.fromkeys(clean(p) for p in phones if clean(p))) or None
        longitude = valid_coordinate(value.get("longitude"), 180) or valid_coordinate(detail.get("lon"), 180)
        latitude = valid_coordinate(value.get("latitude"), 90) or valid_coordinate(detail.get("lat"), 90)
        hotel = {"id": identifier, "name": clean(value.get("name")) or clean(detail.get("hotelName")),
                 "province": province, "city": actual_city, "district": district, "address": address,
                 "phone": phone, "longitude": longitude, "latitude": latitude}
        if tuple(hotel) != FIELDS or not hotel["name"]:
            raise ValueError("Invalid hotel output")
        hotels.append(hotel)
        provenance.append({"id": identifier, "sources": sorted(source_paths[identifier]),
                           "queryCityIds": sorted(query_cities[identifier]), "districtSource": district_source,
                           "sourceStatusText": sorted(entry["status"]), "detailHotelStatus": detail.get("hotelStatus")})

    if len({row["id"] for row in hotels}) != len(hotels):
        raise ValueError("Duplicate output ID")
    done_path = official / "legacy-lists-done.json"
    lists_done = read(done_path) if done_path.exists() else None
    summary = {"hotelCount": len(hotels), "officialCityEntries": len(cities),
               "legacyCitiesChecked": sum(c["source"] == "legacy-cities" for c in checkpoints),
               "legacyCitiesSuccessful": sum(c["source"] == "legacy-cities" and c["success"] for c in checkpoints),
               "successfulDetails": len(hotels) - len(details_missing),
               "detailRequiresLoginCount": len(set(login_ids)),
               "missingCoordinatesCount": sum(r["longitude"] is None or r["latitude"] is None for r in hotels),
               "missingByField": {key: sum(row[key] is None for row in hotels) for key in FIELDS},
               "provinceByHotelCount": dict(Counter(row["province"] or "unknown" for row in hotels))}
    complete = bool(lists_done) and not lists_done.get("blocked") and summary["legacyCitiesSuccessful"] == len(cities)
    if args.finalize and not complete:
        raise ValueError("Full city traversal is not complete; keep the explicitly partial output")
    filename = "hotels.json" if args.finalize else "hotels.partial.json"
    save(destination / filename, hotels)
    save(destination / ("collection-report.json" if args.finalize else "partial-report.json"), {
        "snapshotDate": args.date, "completeCityTraversal": complete, "finalized": args.finalize,
        "summary": summary, "fields": list(FIELDS), "outputFile": str((destination / filename).relative_to(ROOT)),
        "policy": "仅保留官方全季品牌记录；同一官方ID去重；无法公开取得的字段使用null，不绕过单酒店登录或网站安全限制",
        "missingDetails": details_missing, "geographyUnresolved": geography_issues,
        "rejectedBrandIds": rejected_brands, "cityCheckpoints": checkpoints, "hotelProvenance": provenance,
    })
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
