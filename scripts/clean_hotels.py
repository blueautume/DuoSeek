"""Clean the supplied hotel snapshot without changing the original file.

Run from any directory with: python3 /absolute/path/to/scripts/clean_hotels.py
All decisions are based on the supplied snapshot; no external lookup is used.
"""

from collections import Counter
from hashlib import sha256
from math import asin, cos, isfinite, radians, sin, sqrt
from pathlib import Path
import json
import re


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data/raw/全国亚朵地点_20260805.json"
DESTINATION = ROOT / "data/local"
FIELDS = (
    "id", "name", "province", "city", "district", "address", "phone",
    "longitude", "latitude",
)

# These duplicate decisions were inspected against names, addresses, phone
# numbers, and distance. They apply only to this source snapshot.
SOURCE_SHA256 = "7fc166545c3ecf16997411427f786eb173c0b32daad935fac6e9b360f9c61425"
DUPLICATES = {
    "B0KG9A4D81": "B0IUFDSXKH",
    "B0IR4U17CL": "B0LG4RF8NZ",
    "B0M67AW85U": "B0JKXAP4SP",
    "B0HG251MKP": "B0K2R7BYPI",
    "B0JKTO916F": "B0JRZC3689",
    "B0L03SCHNL": "B0FFIRHYH7",
    "B0K665VQ20": "B0JBHSY1QP",
    "B0L0S5IU98": "B0KRRAPGNT",
    "B0FFIYTFRN": "B0KRRAPGNT",
}
REASONS = {
    "non_hotel_category": "原始分类不含住宿服务，无法从本文件确认是酒店",
    "hotel_facility": "酒店内部设施或配套服务",
    "hotel_building": "酒店附属楼栋，不作为独立门店",
    "other_accommodation": "公寓、民宿、客栈、公馆或非酒店别墅",
    "unconfirmed_hotel": "缺少足以确认酒店的分类和名称信息",
}
AMBIGUOUS_PAIRS = [
    ("B0H21D8SWQ", "B0LUVZD5ID", "品牌及地址不同，一条缺电话"),
    ("B0HUVX4SEJ", "B0HD5KGAZL", "同门牌，但品牌、楼层和电话不同"),
    ("B0IU1S0OQR", "B0I2BBR416", "门牌不同，一条缺电话"),
    ("B0HGTU9PWP", "B0KDAUIHP6", "同门牌，但品牌和电话不同"),
    ("B0L3ZS0R55", "B0LK5PS0EH", "名称近似但电话不同"),
    ("B0GU36HI3G", "B0KRRAPGNT", "门牌不同，一条缺电话"),
    ("B0HAOCIQP5", "B0J297VXA9", "一条缺电话和具体门牌"),
]


def text_or_null(value):
    if value is None:
        return None
    if not isinstance(value, str):
        raise ValueError(f"Expected string, got {type(value).__name__}")
    return value.strip() or None


def phone_tokens(value):
    # A comma may introduce an extension; preserve it instead of guessing.
    return list(dict.fromkeys(
        token.strip() for token in re.split(r"[;；]", value or "")
        if token.strip()
    ))


def distance_metres(left, right):
    lat1, lat2 = radians(left["lat"]), radians(right["lat"])
    delta_lat = lat2 - lat1
    delta_lng = radians(right["lng"] - left["lng"])
    hav = sin(delta_lat / 2) ** 2 + cos(lat1) * cos(lat2) * sin(delta_lng / 2) ** 2
    return 6371000 * 2 * asin(min(1, sqrt(hav)))


def exclusion_reason(row):
    name = row["name"].strip()
    category = row["type"]
    # A location in parentheses can contain 公寓 while the POI is a hotel.
    core_name = re.sub(r"\([^)]*\)|（[^）]*）", "", name)
    if "住宿服务" not in category:
        return "non_hotel_category"
    if re.search(r"大堂|会议厅|宴会厅|多功能厅|演出厅|宴会中心|自助点|竹居|餐饮|早餐|充电|便民服务站|商务中心$", name):
        return "hotel_facility"
    if re.search(r"酒店\s*[0-9A-Z一二三四五六七八九十]+(?:号?楼|栋|座|幢)", name):
        return "hotel_building"
    if re.search(r"公寓|民宿|客栈|公馆", core_name) or (
        "别墅" in core_name and "酒店" not in core_name
    ):
        return "other_accommodation"
    if re.search(r"酒店(?:地铺|站点|[0-9]{3,})", name):
        return "unconfirmed_hotel"
    if "宾馆酒店" not in category and not re.search(r"酒店|宾馆", core_name):
        return "unconfirmed_hotel"
    return None


def hotel_info(row):
    return {
        "id": text_or_null(row["id"]),
        "name": text_or_null(row["name"]),
        "province": text_or_null(row["province"]),
        "city": text_or_null(row["city"]),
        "district": text_or_null(row["district"]),
        "address": text_or_null(row["address"]),
        "phone": ";".join(phone_tokens(row["tel"])) or None,
        "longitude": row["lng"],
        "latitude": row["lat"],
    }


def brief(row):
    return {key: row[key] for key in ("id", "name", "city")}


def validate(hotels):
    if len({row["id"] for row in hotels}) != len(hotels):
        raise ValueError("Duplicate hotel IDs")
    for row in hotels:
        if tuple(row) != FIELDS:
            raise ValueError("Unexpected output fields")
        for key in ("id", "name", "province", "city", "district"):
            if not isinstance(row[key], str) or not row[key].strip():
                raise ValueError(f"Missing required field: {key}")
        for key in ("address", "phone"):
            if row[key] is not None and (not isinstance(row[key], str) or not row[key]):
                raise ValueError(f"Invalid optional field: {key}")
        for key, limit in (("longitude", 180), ("latitude", 90)):
            value = row[key]
            if type(value) not in (int, float) or not isfinite(value) or abs(value) > limit:
                raise ValueError(f"Invalid coordinate: {row['id']} {key}")


def main():
    source_bytes = SOURCE.read_bytes()
    if sha256(source_bytes).hexdigest() != SOURCE_SHA256:
        raise ValueError("Source changed; inspect the snapshot before reusing merge decisions")
    source = json.loads(source_bytes)
    rows = source["hotels"]
    if source["count"] != len(rows):
        raise ValueError("Source count differs from actual rows")
    by_id = {row["id"]: row for row in rows}
    if len(by_id) != len(rows):
        raise ValueError("Source contains duplicate IDs")

    eligible = {}
    excluded = []
    for row in rows:
        reason = exclusion_reason(row)
        if reason:
            excluded.append({**brief(row), "reason": reason})
        else:
            eligible[row["id"]] = hotel_info(row)

    merged = []
    for removed_id, kept_id in DUPLICATES.items():
        removed, kept = by_id[removed_id], by_id[kept_id]
        if removed_id not in eligible or kept_id not in eligible:
            raise ValueError("A reviewed merge includes an ineligible hotel")
        distance = distance_metres(removed, kept)
        shared_phones = sorted(set(phone_tokens(removed["tel"])) & set(phone_tokens(kept["tel"])))
        evidence = "同城、150米内、相同电话，结合名称和地址核对为同店"
        if removed_id == "B0L0S5IU98":
            sibling = by_id["B0FFIYTFRN"]
            if (removed["lng"], removed["lat"]) != (sibling["lng"], sibling["lat"]):
                raise ValueError("Exact-coordinate duplicate evidence changed")
            if sibling["address"] != kept["address"]:
                raise ValueError("Linked duplicate address evidence changed")
            if not set(phone_tokens(sibling["tel"])) & set(phone_tokens(kept["tel"])):
                raise ValueError("Linked duplicate phone evidence changed")
            evidence = "与B0FFIYTFRN坐标完全重合且名称指向同一门店；后者与保留记录地址、电话相同"
        elif not shared_phones:
            raise ValueError("Reviewed duplicate phone evidence changed")
        if removed["city"] != kept["city"] or distance > 150:
            raise ValueError("Reviewed duplicate geographic evidence changed")

        # Use the reviewed primary POI for identity, name and coordinates;
        # fill missing contact fields and preserve distinct phone numbers.
        primary, secondary = eligible[kept_id], eligible[removed_id]
        for key in ("address",):
            if primary[key] is None:
                primary[key] = secondary[key]
        phones = list(dict.fromkeys(phone_tokens(primary["phone"]) + phone_tokens(secondary["phone"])))
        primary["phone"] = ";".join(phones) or None
        merged.append({
            "removed": brief(removed), "kept": brief(kept),
            "distanceMetres": round(distance, 1),
            "sharedPhones": shared_phones, "evidence": evidence,
        })

    hotels = [row for identifier, row in eligible.items() if identifier not in DUPLICATES]
    validate(hotels)
    if len(rows) != len(hotels) + len(excluded) + len(merged):
        raise ValueError("Input/output counts do not reconcile")

    counts = Counter(row["reason"] for row in excluded)
    failed_regions = source.get("scan", {}).get("failedRegions", [])
    report = {
        "sourceFile": str(SOURCE.relative_to(ROOT)),
        "sourceSha256": SOURCE_SHA256,
        "sourceGeneratedAt": source["generatedAt"],
        "outputFile": "data/local/hotels.json",
        "fields": list(FIELDS),
        "summary": {
            "inputCount": len(rows), "hotelCount": len(hotels),
            "excludedNonHotelCount": len(excluded), "mergedDuplicateCount": len(merged),
            "excludedByReason": {key: {"description": REASONS[key], "count": value}
                                 for key, value in sorted(counts.items())},
            "missingAddressCount": sum(row["address"] is None for row in hotels),
            "missingPhoneCount": sum(row["phone"] is None for row in hotels),
        },
        "policy": {
            "scope": "仅根据原始快照筛选酒店；缺少酒店证据的记录不保留",
            "lookupFailures": "查询失败地区按用户要求视为无记录，不补采、不生成占位酒店",
            "missingValues": "缺失地址或电话使用null，不编造补全",
            "phones": "使用字符串，多号码以分号分隔；去除首尾空白和完全重复号码，保留分机写法",
            "coordinates": "保留原始经纬度；原始文件未声明坐标系，不推断、不转换",
            "operatingStatus": "筛选酒店类型；保留原有暂停营业、建设中等名称标记",
            "ambiguousDuplicates": "仅合并有充分同店证据的记录，名称相近或距离近不能单独作为合并依据",
            "verification": "未通过外部来源核实酒店归属、营业状态、电话或坐标；不是实时门店清单",
        },
        "failedSourceRegions": {
            "count": len(failed_regions),
            "byProvince": dict(sorted(Counter(row["provinceName"] for row in failed_regions).items())),
        },
        "excludedRecords": excluded,
        "mergedRecords": merged,
        "retainedSimilarRecords": [
            {"records": [brief(by_id[left]), brief(by_id[right])], "reason": reason}
            for left, right, reason in AMBIGUOUS_PAIRS
        ],
    }
    DESTINATION.mkdir(parents=True, exist_ok=True)
    for name, value in (("hotels.json", hotels), ("cleaning-report.json", report)):
        (DESTINATION / name).write_text(
            json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n",
            encoding="utf-8",
        )
    print(json.dumps(report["summary"], ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
