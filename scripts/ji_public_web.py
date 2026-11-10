"""Ordinary anonymous requests to the public Huazhu mobile website."""
import fcntl
import json
import os
import re
from pathlib import Path
import subprocess
import threading
import time
from urllib.parse import urlencode

ROOT = Path(__file__).resolve().parents[1]
RATE = ROOT / "data/ji/official/legacy-request-rate.json"
BLOCK = ROOT / "data/ji/official/legacy-access-blocked.json"


class SiteBlocked(RuntimeError):
    pass


class HotelRequiresLogin(RuntimeError):
    """A particular hotel is not available to anonymous guests."""
    pass


def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(f".tmp-{os.getpid()}-{threading.get_ident()}")
    temp.write_text(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    temp.replace(path)


def request(url, cookie=None, form=None, ajax=False):
    for attempt in range(2):
        if BLOCK.exists():
            raise SiteBlocked("Public website restricted access; collection stopped")
        RATE.parent.mkdir(parents=True, exist_ok=True)
        with RATE.open("a+") as handle:
            fcntl.flock(handle, fcntl.LOCK_EX)
            handle.seek(0)
            try:
                state = json.load(handle)
            except ValueError:
                state = {}
            delay = max(0, state.get("nextRequestAt", 0) - time.time())
            if delay:
                time.sleep(delay)
            handle.seek(0)
            handle.truncate()
            json.dump({"nextRequestAt": time.time() + .8}, handle)
            handle.flush()
            fcntl.flock(handle, fcntl.LOCK_UN)
        command = ["curl", "-sS", "-L", "--max-time", "35", "-w", "\n%{http_code}\n%{url_effective}"]
        if cookie:
            command += ["-b", str(cookie), "-c", str(cookie)]
        if ajax:
            command += ["-H", "X-Requested-With: XMLHttpRequest", "-H", "Referer: https://m.huazhu.com/Hotel/List?v=1"]
        if form is not None:
            command += ["--data", urlencode(form)]
        result = subprocess.run(command + [url], capture_output=True, text=True)
        parts = result.stdout.rsplit("\n", 2)
        body, status, final_url = parts if len(parts) == 3 else (result.stdout, "", "")
        if "mpassport.huazhu.com" in final_url and "/Hotel/Detail/" in url:
            raise HotelRequiresLogin("This hotel's detail page requires login; no login or bypass attempted")
        security_body = "检测到当前网络不安全" in body or re.search(r"<title[^>]*>[^<]*(?:安全验证|访问受限|验证码)", body)
        if status in ("401", "403", "418", "429") or "mpassport.huazhu.com" in final_url or security_body:
            save(BLOCK, {"url": url, "httpStatus": status, "finalUrl": final_url,
                         "reason": "Authorization, security restriction, or rate limit; no bypass attempted"})
            raise SiteBlocked(f"Public site restricted access (HTTP {status})")
        if not result.returncode and status == "200":
            return body
        if attempt == 0:
            time.sleep(2)
    raise RuntimeError(f"HTTP {status or 'transport error'}: {result.stderr[:150]}")
