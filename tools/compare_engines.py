#!/usr/bin/env python3
"""Матрица совместимости: какой движок понимает какие .bat-стратегии.

Пример (из корня репозитория):

    python3 tools/compare_engines.py \
        --old-dir /tmp/old-strategies --old-engine /tmp/nfqws \
        --new-dir strategies        --new-engine ./nfqws2

Скрипт ничего не запускает в сеть и не трогает файрвол: только `--dry-run`,
то есть полный разбор аргументов стратегии движком.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import subprocess
import sys

WS_OPTIONS = (
    '--ipcache-hostname=1 --lua-init=@"%LUA%wssize-compensate.lua" '
    '--lua-init=@"%LUA%wssize-retry.lua"'
)
WS_PROFILES = {
    "disabled": "",
    "ws-disorder": (
        "--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com "
        "--payload=all --in-range=-s1 --lua-desync=wssize_first_retry "
        "--lua-desync=wssize_compensate --in-range=x --lua-desync=wssize:wsize=1:scale=1 "
        "--payload=tls_client_hello --lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero --new"
    ),
    "ws-disorder2": (
        "--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com "
        "--payload=all --in-range=-s1 --lua-desync=wssize_first_retry "
        "--lua-desync=wssize_compensate --in-range=x --lua-desync=wssize:wsize=1:scale=1 "
        "--payload=tls_client_hello "
        "--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero --new"
    ),
    "ws-fake": (
        "--blob=gz:0x00000000 "
        "--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com "
        "--payload=all --in-range=-s1 --lua-desync=wssize_first_retry "
        "--lua-desync=wssize_compensate --in-range=x --lua-desync=wssize:wsize=1:scale=1 "
        "--payload=tls_client_hello "
        "--lua-desync=fake:blob=gz:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 "
        "--lua-desync=multidisorder:pos=1,midsld:ip_id=zero --new"
    ),
}


def bat_to_argv(path: str, ws_mode: str) -> list[str] | None:
    """Превращает winws/winws2-команду из .bat в список аргументов."""
    raw = open(path, encoding="utf-8", errors="replace").read().replace("\r", "")
    joined = ""
    for line in raw.split("\n"):
        s = line.rstrip()
        if s.endswith("^"):
            joined += s[:-1] + " "
        else:
            joined += s + "\n"

    m = re.search(r"winws2?\.exe", joined)
    if not m:
        return None
    end = m.end()
    if end < len(joined) and joined[end] == '"':
        end += 1

    rest = joined[end:].split("\n", 1)[0]
    rest = (
        rest.replace("%YoutubeWSOptions%", WS_OPTIONS if ws_mode != "disabled" else "")
        .replace("%YoutubeWSProfile%", WS_PROFILES.get(ws_mode, ""))
        .replace("%BIN%", "bin/")
        .replace("%LISTS%", "lists/")
        .replace("%LUA%", "lua/")
        .replace("=^!", "=!")
    )

    try:
        tokens = shlex.split(rest)
    except ValueError as exc:
        print(f"  ! {path}: {exc}", file=sys.stderr)
        return None

    out: list[str] = []
    skip_section = False
    for tok in tokens:
        if tok.startswith("--wf-"):
            continue
        if skip_section:
            if tok == "--new":
                skip_section = False
            continue
        # GameFilter выключен -> выбрасываем всю секцию
        if (tok.startswith("--filter-tcp=") or tok.startswith("--filter-udp=")) and "%GameFilter" in tok:
            skip_section = True
            continue
        out.append(tok)
    return out


def dry_run(engine: str, argv: list[str], cwd: str, timeout: int = 40) -> tuple[int, str]:
    try:
        p = subprocess.run(
            [engine, "--dry-run", "--qnum=220", *argv],
            cwd=cwd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return 124, "timeout"
    err = p.stderr.decode("utf-8", "replace").strip()
    lines = [ln.strip() for ln in err.split("\n") if ln.strip()]
    return p.returncode, (lines[-1] if lines else "")[:160]


def collect(directory: str) -> list[str]:
    return sorted(
        f for f in os.listdir(directory)
        if f.endswith(".bat") and f.startswith("general")
    )


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--old-dir", required=True, help="каталог старых стратегий")
    ap.add_argument("--old-engine", required=True, help="путь к старому nfqws")
    ap.add_argument("--new-dir", required=True, help="каталог стратегий 2.0.0")
    ap.add_argument("--new-engine", required=True, help="путь к nfqws2")
    ap.add_argument("--youtubews", default="ws-disorder", choices=sorted(WS_PROFILES))
    ap.add_argument("--json", help="сохранить сырые результаты в JSON")
    args = ap.parse_args()

    old_engine = os.path.abspath(args.old_engine)
    new_engine = os.path.abspath(args.new_engine)
    sets = [
        ("old", os.path.abspath(args.old_dir), collect(args.old_dir)),
        ("new", os.path.abspath(args.new_dir), collect(args.new_dir)),
    ]

    results = []
    for set_name, directory, files in sets:
        print(f"\n[{set_name}] {len(files)} стратегий из {directory}")
        for name in files:
            argv = bat_to_argv(os.path.join(directory, name), args.youtubews)
            if argv is None:
                row = {"set": set_name, "file": name, "old": [2, "parse-error"], "new": [2, "parse-error"]}
            else:
                row = {
                    "set": set_name,
                    "file": name,
                    "old": list(dry_run(old_engine, argv, directory)),
                    "new": list(dry_run(new_engine, argv, directory)),
                }
            results.append(row)
            mark = lambda r: "OK" if r[0] == 0 else ("PARSE-ERR" if r[0] == 2 else "FAIL")
            print(f"  {name:40} old={mark(row['old']):10} new={mark(row['new'])}")
            if row["old"][0] not in (0, 2):
                print(f"      old: {row['old'][1]}")
            if row["new"][0] not in (0, 2):
                print(f"      new: {row['new'][1]}")

    print("\n## Итог\n")
    print("| набор | стратегий | nfqws (old) | nfqws2 (new) |")
    print("|---|---|---|---|")
    for set_name in ("old", "new"):
        rows = [r for r in results if r["set"] == set_name]
        ok_old = sum(1 for r in rows if r["old"][0] == 0)
        ok_new = sum(1 for r in rows if r["new"][0] == 0)
        print(f"| {set_name} | {len(rows)} | {ok_old}/{len(rows)} | {ok_new}/{len(rows)} |")

    if args.json:
        with open(args.json, "w", encoding="utf-8") as fh:
            json.dump(results, fh, ensure_ascii=False, indent=1)
        print(f"\nJSON: {args.json}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
