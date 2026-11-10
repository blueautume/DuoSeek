"""Compare the local hotel snapshot with a separately collected official list.

This performs conservative record linkage, not proof of absence: unmatched
official entries remain missing candidates until ambiguous aliases are checked.
"""

from collections import Counter
from difflib import SequenceMatcher
from functools import cache
from hashlib import sha256
from math import asin, cos, radians, sin, sqrt
from pathlib import Path
import json
import re
import sys
import unicodedata

ROOT = Path(__file__).resolve().parents[1]


@cache
def normalize(text):
    text = unicodedata.normalize("NFKC", text or "").lower()
    text = re.sub(r"v?\d+\.\d+|暂停营业|建设中|亚朵集团旗下品牌|亚朵集团", "", text)
    return "".join(c for c in text if c.isalnum())


@cache
def variants(name):
    name = unicodedata.normalize("NFKC", name)
    values = {normalize(name)}
    base = normalize(re.sub(r"\([^)]*\)", "", name))
    if len(base) >= 10:
        values.add(base)
    return values


def distance(a, b):
    lat1, lat2 = radians(float(a["latitude"])), radians(float(b["latitude"]))
    delta_lat = lat2 - lat1
    delta_lng = radians(float(b["longitude"]) - float(a["longitude"]))
    hav = sin(delta_lat / 2) ** 2 + cos(lat1) * cos(lat2) * sin(delta_lng / 2) ** 2
    return 12742000 * asin(min(1, sqrt(hav)))


def similarity(left, right):
    return SequenceMatcher(None, left, right, autojunk=False).ratio()


def addresses(local, official):
    values = []
    for text in (local["address"], official["address"]):
        text = normalize(text)
        for prefix in (local["province"], local["city"], local["district"], official["cityName"]):
            prefix = normalize(prefix)
            if prefix:
                text = text.replace(prefix, "")
        values.append(text)
    return values


def candidate(local, official):
    metres = distance(local, official)
    left, right = variants(local["name"]), variants(official["name"])
    exact = bool(left & right)
    if metres > 3000 and not exact:
        return None
    ratio = max(similarity(a, b) for a in left for b in right)
    addr1, addr2 = addresses(local, official)
    # Require a useful street/door-number fragment rather than a bare district.
    same_address = (min(len(addr1), len(addr2)) >= 6 and any(c.isdigit() for c in addr1)
                    and (addr1 in addr2 or addr2 in addr1))
    phones = set(re.split(r"[;,；]", local["phone"] or "")) - {""}
    official_phones = set(re.split(r"[;,；]", official.get("telephone") or "")) - {""}
    reason = None
    rank = 0
    if exact and metres <= 3000:
        reason, rank = "normalized_name", 5
    elif phones & official_phones and metres <= 300:
        reason, rank = "phone_and_location", 4
    elif same_address and metres <= 150:
        reason, rank = "address_and_location", 4
    elif ratio >= .90 and metres <= 500:
        reason, rank = "similar_name_and_location", 3
    elif ratio >= .76 and metres <= 150:
        reason, rank = "similar_name_and_location", 2
    return {
        "localId": local["id"], "officialId": official["chainId"],
        "localName": local["name"], "officialName": official["name"],
        "distanceMetres": round(metres, 1), "nameSimilarity": round(ratio, 4),
        "sameAddress": same_address, "localAddress": local["address"],
        "officialAddress": official["address"], "method": reason, "rank": rank,
    }


def compare(local, official, decisions=None):
    decisions = decisions or {}
    reviewed_matches = {int(k): v for k, v in decisions.get("confirmedMatches", {}).items()}
    reviewed_missing = set(decisions.get("missingOfficialIds", []))
    reviewed_unresolved = {int(k): v for k, v in decisions.get("unresolvedOfficialIds", {}).items()}
    pairs = []
    by_official = {}
    for hotel in official:
        options = [value for row in local if (value := candidate(row, hotel)) is not None]
        options.sort(key=lambda p: (-p["rank"], -p["nameSimilarity"], p["distanceMetres"]))
        by_official[hotel["chainId"]] = options
        if hotel["chainId"] in reviewed_matches:
            selected = next(p for p in options if p["localId"] == reviewed_matches[hotel["chainId"]])
            selected["method"], selected["rank"] = "reviewed_alias", 6
            pairs.append(selected)
        elif hotel["chainId"] not in reviewed_missing and hotel["chainId"] not in reviewed_unresolved:
            pairs.extend(p for p in options if p["method"])
    pairs.sort(key=lambda p: (-p["rank"], -p["nameSimilarity"], p["distanceMetres"]))
    used_local, used_official, matches = set(), set(), []
    for pair in pairs:
        if pair["localId"] in used_local or pair["officialId"] in used_official:
            continue
        matches.append(pair)
        used_local.add(pair["localId"])
        used_official.add(pair["officialId"])
    unresolved = []
    missing = []
    for hotel in official:
        if hotel["chainId"] in used_official:
            continue
        options = by_official[hotel["chainId"]]
        possible = [p for p in options if (
            p["localId"] not in used_local and (p["distanceMetres"] <= 150 or
                (p["distanceMetres"] <= 1000 and p["nameSimilarity"] >= .80) or
                p["nameSimilarity"] == 1)
        ) or (p["localId"] in used_local and p["sameAddress"] and p["distanceMetres"] <= 75)]
        if hotel["chainId"] in reviewed_missing:
            missing.append(hotel)
        elif hotel["chainId"] in reviewed_unresolved or possible:
            unresolved.append({"hotel": hotel,
                               "reason": reviewed_unresolved.get(hotel["chainId"], "名称或同址候选证据不足"),
                               "candidates": (possible or options)[:3]})
        else:
            missing.append(hotel)
    return {
        "summary": {
            "localCount": len(local), "officialDirectoryCount": len(official),
            "matchedCount": len(matches), "missingCandidateCount": len(missing),
            "unresolvedOfficialCount": len(unresolved),
            "unmatchedLocalCount": len(local) - len(used_local),
            "methodCounts": dict(Counter(p["method"] for p in matches)),
        },
        "matches": matches, "missingCandidates": missing,
        "unresolvedOfficial": unresolved,
        "unmatchedLocal": [row for row in local if row["id"] not in used_local],
    }


def main():
    official_path = Path(sys.argv[1])
    output_path = Path(sys.argv[2])
    local_path = ROOT / "data/archive/hotels-local-20260805.json"
    if not local_path.exists():
        local_path = ROOT / "data/processed/hotels.json"
    local = json.loads(local_path.read_text())
    official = json.loads(official_path.read_text())
    if isinstance(official, dict):
        official = official["result"]
    if len({row["chainId"] for row in official}) != len(official):
        raise ValueError("Official directory is not deduplicated")
    decisions_path = ROOT / "data/comparison/official-match-decisions-2026-11-09.json"
    decisions = json.loads(decisions_path.read_text()) if decisions_path.exists() else {}
    result = compare(local, official, decisions)
    result["provenance"] = {
        "localFile": str(local_path.relative_to(ROOT)), "officialFile": str(official_path),
        "decisionsFile": str(decisions_path),
        "localSha256": sha256(local_path.read_bytes()).hexdigest(),
        "officialSha256": sha256(official_path.read_bytes()).hexdigest(),
        "officialDirectoryUrl": "https://mobile.yaduo.com/",
        "officialEndpoint": "https://api2.yaduo.com/atourlife/chain/cityChainList",
        "collectionReport": str(official_path.parent / "collection-report.json"),
        "policy": "一对一匹配；先人工核对别名、规范名称，再结合地址、电话与坐标；未匹配只表示本次目录对比未找到对应记录",
        "limitations": "官网当前预订目录不等同于财报在营口径；同址多品牌编号、名称变更和坐标差异可能影响匹配，因此缺失清单为候选清单",
    }
    result["summary"]["missingByCity"] = dict(Counter(
        row["cityName"] for row in result["missingCandidates"]
    ).most_common())
    result["summary"]["missingLightNameCount"] = sum(
        "轻居" in row["name"] for row in result["missingCandidates"]
    )
    result["summary"]["officialNamesWithoutYaduoCount"] = sum(
        "亚朵" not in row["name"] for row in official
    )
    result["unresolvedOfficial"].sort(key=lambda row: row["hotel"]["chainId"])
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    for prefix, rows in (("missing-hotels", result["missingCandidates"]),
                         ("unresolved-hotels", result["unresolvedOfficial"])):
        path = output_path.with_name(output_path.name.replace("official-comparison", prefix))
        if path != output_path:
            path.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(result["summary"], ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
