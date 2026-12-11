#!/usr/bin/env python3
"""Скачивание детальных карточек заклинаний и подклассов с 5e14.ttg.club.

Сайт отдаёт детальную запись POST-запросом /api/v1/<url> с телом
{"page":0,"size":1}. Списки уже лежат в tools/site_spells.json и
tools/api_classes_reference.json.

Запуск: python -I tools/ttg_fetch_spells.py
Скрипт идемпотентен: существующие файлы не перекачиваются.
Пауза между запросами — не меньше 0,5 с; при 429/5xx — повтор.
Результаты:
  tools/ttg/spells/<slug>.json
  tools/ttg/classes/<class>.json
  tools/ttg/classes/<class>__<subclass>.json
"""

import io
import json
import os
import re
import time
import urllib.error
import urllib.request

BASE = "https://5e14.ttg.club"
SPELLS_PATH = os.path.join("tools", "site_spells.json")
CLASSES_PATH = os.path.join("tools", "api_classes_reference.json")
OUT_DIR = os.path.join("tools", "ttg")
DELAY = 0.6
BODY = json.dumps({"page": 0, "size": 1}).encode("ascii")


def safe_name(slug):
    return re.sub(r'[\\/:*?"<>|]', "_", slug).strip()


def collect_targets():
    """(kind, slug, url) для каждого заклинания, класса и подкласса."""
    targets = []
    with io.open(SPELLS_PATH, encoding="utf-8") as handle:
        spells = json.load(handle)
    for entry in spells:
        url = str(entry.get("url") or "")
        if not url:
            continue
        targets.append(("spells", safe_name(url.rsplit("/", 1)[-1]), url))

    with io.open(CLASSES_PATH, encoding="utf-8") as handle:
        classes = json.load(handle)
    for class_id, info in classes.items():
        url = str(info.get("url") or "")
        if url:
            targets.append(("classes", class_id, url))
        for archetype in info.get("archetypes") or []:
            sub_url = str(archetype.get("url") or "")
            if not sub_url:
                continue
            sub = safe_name(sub_url.rsplit("/", 1)[-1])
            targets.append(("classes", "%s__%s" % (class_id, sub), sub_url))
    return targets


def out_path_for(kind, slug):
    directory = os.path.join(OUT_DIR, kind)
    os.makedirs(directory, exist_ok=True)
    return os.path.join(directory, safe_name(slug) + ".json")


def fetch_one(kind, slug, url):
    path = out_path_for(kind, slug)
    if os.path.exists(path) and os.path.getsize(path) > 10:
        try:
            with io.open(path, encoding="utf-8") as handle:
                cached = json.load(handle)
            if isinstance(cached, dict) and cached.get("_data"):
                return (url, "skip")
        except (OSError, ValueError):
            pass  # битый файл перекачиваем
    endpoint = "/api/v1" + url
    last_error = ""
    for attempt in range(6):
        try:
            request = urllib.request.Request(
                BASE + urllib.request.quote(endpoint, safe="/,+()'"),
                data=BODY,
                headers={"Content-Type": "application/json"},
                method="POST")
            with urllib.request.urlopen(request, timeout=45) as response:
                raw = response.read().decode("utf-8")
            parsed = json.loads(raw)
            if isinstance(parsed, list):
                return (url, "LIST_NOT_ENTRY: %d" % len(parsed))
            with io.open(path, "w", encoding="utf-8", newline="\n") as handle:
                json.dump({"_url": url, "_data": parsed}, handle,
                          ensure_ascii=False, indent=1)
                handle.write("\n")
            return (url, "ok")
        except urllib.error.HTTPError as exc:  # noqa: BLE001
            last_error = "HTTP %s" % exc.code
            if exc.code == 429:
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
    for index, (kind, slug, url) in enumerate(targets):
        url, status = fetch_one(kind, slug, url)
        key = status.split(":")[0].split(" ")[0]
        stats[key] = stats.get(key, 0) + 1
        if not status.startswith(("ok", "skip")):
            failures.append((url, status))
        if (index + 1) % 100 == 0:
            print("progress", index + 1, stats, flush=True)
        if status == "ok":
            time.sleep(DELAY)
    print("итого:", stats, flush=True)
    failures_path = os.path.join(OUT_DIR, "spells_failures.txt")
    if failures:
        with io.open(failures_path, "w", encoding="utf-8") as handle:
            for url, status in failures:
                handle.write("%s\t%s\n" % (url, status))
        print("ошибок:", len(failures), flush=True)
        print("список ошибок:", failures_path, flush=True)
    elif os.path.exists(failures_path):
        os.remove(failures_path)


if __name__ == "__main__":
    main()
