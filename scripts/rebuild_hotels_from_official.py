"""Build the current 9-field dataset using the official directory as authority.

The official chain ID controls membership and identity. A confirmed old match
can supply a phone number when the official directory does not supply one.
Historical local data and comparison evidence are retained separately.
"""

from hashlib import sha256
from math import isfinite
from pathlib import Path
import json
import re


ROOT = Path(__file__).resolve().parents[1]
OFFICIAL = ROOT / "data/official/2026-11-09"
PROCESSED = ROOT / "data/processed"
ARCHIVE = ROOT / "data/archive"
LOCAL_ARCHIVE = ARCHIVE / "hotels-local-20260805.json"
COMPARISON = ROOT / "data/comparison/official-comparison-2026-11-09.json"
FIELDS = ("id", "name", "province", "city", "district", "address", "phone", "longitude", "latitude")
PROVINCES = {
    11: "北京市", 12: "天津市", 13: "河北省", 14: "山西省", 15: "内蒙古自治区",
    21: "辽宁省", 22: "吉林省", 23: "黑龙江省", 31: "上海市", 32: "江苏省",
    33: "浙江省", 34: "安徽省", 35: "福建省", 36: "江西省", 37: "山东省",
    41: "河南省", 42: "湖北省", 43: "湖南省", 44: "广东省", 45: "广西壮族自治区",
    46: "海南省", 50: "重庆市", 51: "四川省", 52: "贵州省", 53: "云南省",
    54: "西藏自治区", 61: "陕西省", 62: "甘肃省", 63: "青海省", 64: "宁夏回族自治区",
    65: "新疆维吾尔自治区",
}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf-8")


def text_or_null(value):
    if value is None:
        return None
    if not isinstance(value, str):
        raise ValueError("Unexpected text value")
    return re.sub(r"\s+", " ", value).strip() or None


def normalize_phone(value):
    tokens = [text_or_null(t) for t in re.split(r"[;；]", value or "")]
    return ";".join(dict.fromkeys(t for t in tokens if t)) or None


def preserve_local_snapshot(comparison):
    expected_hash = comparison["provenance"]["localSha256"]
    if LOCAL_ARCHIVE.exists():
        if sha256(LOCAL_ARCHIVE.read_bytes()).hexdigest() != expected_hash:
            raise ValueError("Local archive does not match the reviewed comparison")
    else:
        current = PROCESSED / "hotels.json"
        if sha256(current.read_bytes()).hexdigest() != expected_hash:
            raise ValueError("Current data changed; cannot preserve the reviewed local snapshot")
        ARCHIVE.mkdir(parents=True, exist_ok=True)
        LOCAL_ARCHIVE.write_bytes(current.read_bytes())
    old_report = PROCESSED / "cleaning-report.json"
    archived_report = ARCHIVE / "local-cleaning-report-20260805.json"
    if not archived_report.exists() and old_report.exists():
        archived_report.write_bytes(old_report.read_bytes())
    return read(LOCAL_ARCHIVE)


def validate(hotels):
    if len({r["id"] for r in hotels}) != len(hotels):
        raise ValueError("Duplicate official hotel IDs")
    for row in hotels:
        if tuple(row) != FIELDS:
            raise ValueError("Unexpected output schema")
        for key in ("id", "name", "province", "city", "address"):
            if not isinstance(row[key], str) or not row[key]:
                raise ValueError(f"Missing required field: {key}")
        for key in ("district", "phone"):
            if row[key] is not None and (not isinstance(row[key], str) or not row[key]):
                raise ValueError(f"Invalid optional field: {key}")
        for key, limit in (("longitude", 180), ("latitude", 90)):
            value = row[key]
            if type(value) not in (int, float) or not isfinite(value) or abs(value) > limit:
                raise ValueError(f"Invalid coordinate: {row['id']} {key}")


def main():
    directory_path = OFFICIAL / "official-hotels.json"
    official = read(directory_path)
    cities = read(OFFICIAL / "cities.json")
    collection = read(OFFICIAL / "collection-report.json")
    comparison = read(COMPARISON)
    if sha256(directory_path.read_bytes()).hexdigest() != comparison["provenance"]["officialSha256"]:
        raise ValueError("Official snapshot changed since the reviewed comparison")
    local = preserve_local_snapshot(comparison)
    local_by_id = {row["id"]: row for row in local}
    match_by_official = {str(row["officialId"]): row for row in comparison["matches"]}
    if len({row["localId"] for row in comparison["matches"]}) != len(match_by_official):
        raise ValueError("Comparison is not one-to-one")

    city_province = {row["cityName"]: PROVINCES[int(row["provinceId"])] for row in cities}
    # The official city selector labels the 晋中 entry 晋中平遥, while hotel
    # entries use 晋中市; both share the official 140700 city metadata.
    city_province["晋中市"] = city_province["晋中平遥"]
    unique_official = {}
    for row in official:
        identifier = str(row["chainId"])
        if identifier in unique_official and unique_official[identifier] != row:
            raise ValueError("Conflicting records for the same official ID")
        unique_official[identifier] = row

    hotels, phone_sources, city_repairs = [], [], []
    for identifier, row in sorted(unique_official.items(), key=lambda pair: int(pair[0])):
        city = text_or_null(row["cityName"])
        if city is None:
            if identifier != "3205047" or not row["address"].startswith("常熟市"):
                raise ValueError("Unreviewed missing official city")
            city = "常熟市"
            city_repairs.append({"id": identifier, "city": city, "source": "官网地址明确以常熟市开头"})
        if city not in city_province:
            raise ValueError(f"No official province metadata for {city}")
        area = (row["chainArea"] or "").split("/", 1)
        district = text_or_null(area[1]) if len(area) == 2 else None

        phone = normalize_phone(row["telephone"])
        if phone:
            phone_sources.append({"id": identifier, "source": "official_directory"})
        elif identifier in match_by_official:
            local_id = match_by_official[identifier]["localId"]
            phone = normalize_phone(local_by_id[local_id]["phone"])
            if phone:
                phone_sources.append({"id": identifier, "source": "confirmed_local_match", "localId": local_id})
        hotels.append({
            "id": identifier, "name": text_or_null(row["name"]),
            "province": city_province[city], "city": city, "district": district,
            "address": text_or_null(row["address"]), "phone": phone,
            "longitude": row["longitude"], "latitude": row["latitude"],
        })

    validate(hotels)
    official_ids = {row["id"] for row in hotels}
    matched_local_ids = {row["localId"] for row in comparison["matches"]}
    removed = [row for row in local if row["id"] not in matched_local_ids]
    added = [row for row in hotels if row["id"] not in match_by_official]
    if len(local) - len(removed) + len(added) != len(hotels):
        raise ValueError("Membership counts do not reconcile")
    if official_ids != set(unique_official):
        raise ValueError("Final membership differs from the official directory")

    report = {
        "dataset": "official_hotels", "snapshotDate": "2026-11-09",
        "outputFile": "data/processed/hotels.json", "fields": list(FIELDS),
        "summary": {
            "previousLocalCount": len(local), "officialDirectoryCount": len(official),
            "finalHotelCount": len(hotels), "matchedLocalCount": len(match_by_official),
            "addedFromOfficialCount": len(added), "removedLocalCount": len(removed),
            "duplicateOfficialIdsRemoved": len(official) - len(unique_official),
            "crossCityDuplicatesAlreadyRemoved": collection["crossCityDuplicateRows"],
            "phoneFromOfficialCount": sum(p["source"] == "official_directory" for p in phone_sources),
            "phoneFromConfirmedLocalCount": sum(p["source"] == "confirmed_local_match" for p in phone_sources),
            "missingPhoneCount": sum(row["phone"] is None for row in hotels),
            "missingDistrictCount": sum(row["district"] is None for row in hotels),
            "cityRepairedFromOfficialAddressCount": len(city_repairs),
        },
        "sources": {
            "officialDirectory": "data/official/2026-11-09/official-hotels.json",
            "officialCities": "data/official/2026-11-09/cities.json",
            "officialCollectionReport": "data/official/2026-11-09/collection-report.json",
            "previousLocalData": str(LOCAL_ARCHIVE.relative_to(ROOT)),
            "comparison": str(COMPARISON.relative_to(ROOT)),
            "officialSha256": comparison["provenance"]["officialSha256"],
            "previousLocalSha256": comparison["provenance"]["localSha256"],
        },
        "policy": {
            "membership": "以2026-11-09官网预订目录收录为准；本地记录未确认匹配官网的移出新版",
            "identity": "id统一为官方chainId的字符串；按官方ID去重，不凭同址或距离近合并不同官方ID",
            "mainFields": "名称、城市、区县、地址、经纬度取官网，省份根据官网城市元数据provinceId映射",
            "cityHierarchy": "city及district沿用官网城市/区县口径，部分县级市在官网单独列为城市",
            "phone": "官网电话优先；官网未提供时，仅回填已确认一对一匹配的原有电话，这些号码未获官网重新验证",
            "missingValues": "缺少电话或区县时使用null；东莞、中山等官网未给区县，不虚构行政区",
            "coordinates": "保留官网经纬度，不转换坐标系；官网未声明坐标系",
            "coverage": collection["dataScope"],
        },
        "addedHotels": [{"id": row["id"], "name": row["name"]} for row in added],
        "removedLocalHotels": [{"id": row["id"], "name": row["name"]} for row in removed],
        "idMappings": [{"localId": row["localId"], "officialId": str(row["officialId"])}
                       for row in comparison["matches"]],
        "phoneSources": phone_sources,
        "cityRepairs": city_repairs,
        "includedPreviouslyUnresolved": [
            {"id": str(item["hotel"]["chainId"]), "name": item["hotel"]["name"],
             "reason": "官网明确收录，按独立官方ID保留"}
            for item in comparison["unresolvedOfficial"]
        ],
    }
    write(PROCESSED / "hotels.json", hotels)
    report["outputSha256"] = sha256((PROCESSED / "hotels.json").read_bytes()).hexdigest()
    write(PROCESSED / "cleaning-report.json", report)

    # Keep the historical comparison linked to the exact old local snapshot.
    comparison["provenance"]["localFile"] = str(LOCAL_ARCHIVE.relative_to(ROOT))
    write(COMPARISON, comparison)
    print(json.dumps(report["summary"], ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
