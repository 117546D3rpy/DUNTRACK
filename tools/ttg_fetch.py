#!/usr/bin/env python3
"""Скачивание детальных карточек предметов с 5e14.ttg.club в tools/ttg/.

Сайт отдаёт детальную запись POST-запросом /api/v1/<url предмета> с телом
{"page":0,"size":1}. Списки уже скачаны в tools/site_*.json.

Запуск: python -I tools/ttg_fetch.py
Скрипт идемпотентен: существующие файлы не перекачиваются.
Результаты: tools/ttg/<секция>/<slug>.json (внутри поле "_url").
"""

import io
import json
import os
import re
import time
import urllib.error
import urllib.request

BASE = "https://5e14.ttg.club"
LISTS = {
    "magic": "tools/site_magic.json",
    "items": "tools/site_items.json",
    "weapons": "tools/site_weapons.json",
    "armors": "tools/site_armors.json",
}
OUT_DIR = os.path.join("tools", "ttg")
BODY = json.dumps({"page": 0, "size": 1}).encode("ascii")

# Раздел /items частично дублирует /weapons и /armors, но не полностью:
# некоторые карточки есть только там. Поэтому качаем все URL из всех списков,
# а повторы отсеивает build_site_items.py.


def safe_name(slug):
    return re.sub(r'[\\/:*?"<>|]', "_", slug).strip()


def collect_targets():
    targets = []
    for section, path in LISTS.items():
        data = json.load(io.open(path, encoding="utf-8"))
        for entry in data:
            url = entry.get("url")
            if not url:
                continue
            targets.append((section, url))
    return targets


def fetch_one(job):
    section, url = job
    slug = url.rsplit("/", 1)[-1]
    out_dir = os.path.join(OUT_DIR, section)
    os.makedirs(out_dir, exist_ok=True)
    out_path = os.path.join(out_dir, safe_name(slug) + ".json")
    if os.path.exists(out_path) and os.path.getsize(out_path) > 10:
        return (url, "skip")
    endpoint = "/api/v1" + url
    last_error = ""
    for attempt in range(6):
        try:
            req = urllib.request.Request(
                BASE + urllib.request.quote(endpoint, safe="/,+()'"),
                data=BODY,
                headers={"Content-Type": "application/json"},
                method="POST")
            with urllib.request.urlopen(req, timeout=45) as resp:
                raw = resp.read().decode("utf-8")
            parsed = json.loads(raw)
            if isinstance(parsed, list):
                return (url, "LIST_NOT_ENTRY: %d" % len(parsed))
            with io.open(out_path, "w", encoding="utf-8", newline="\n") as handle:
                json.dump({"_url": url, "_data": parsed}, handle,
                          ensure_ascii=False, indent=1)
                handle.write("\n")
            return (url, "ok")
        except urllib.error.HTTPError as exc:  # noqa: BLE001
            last_error = "HTTP %s" % exc.code
            if exc.code == 429:
                # Лимит запросов: пауза и повтор той же карточки.
                time.sleep(45)
                continue
            if exc.code >= 500:
                time.sleep(5)
                continue
            return (url, "ERROR " + last_error)
        except Exception as exc:  # noqa: BLE001 — сетевые сбои повторяем
            last_error = "%s: %s" % (type(exc).__name__, exc)
            time.sleep(3)
    return (url, "ERROR " + last_error)


def main():
    targets = collect_targets()
    print("запросов:", len(targets), flush=True)
    stats = {}
    failures = []
    for job in targets:
        url, status = fetch_one(job)
        kind = status.split(":")[0].split(" ")[0]
        stats[kind] = stats.get(kind, 0) + 1
        if not status.startswith(("ok", "skip")):
            failures.append((url, status))
        done = sum(stats.values())
        if done % 100 == 0:
            print("progress", done, stats, flush=True)
        if status == "ok":
            time.sleep(0.5)
    print("итого:", stats, flush=True)
    failures_path = os.path.join(OUT_DIR, "_failures.txt")
    if failures:
        with io.open(failures_path, "w", encoding="utf-8") as handle:
            for url, status in failures:
                handle.write("%s\t%s\n" % (url, status))
        print("ошибок:", len(failures), flush=True)
    elif os.path.exists(failures_path):
        os.remove(failures_path)


if __name__ == "__main__":
    main()
