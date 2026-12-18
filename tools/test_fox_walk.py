"""苍龙逐日逐格剧情回归。--list 列出路线，默认跑全套，位置参数允许多选。"""

import argparse
import heapq
import json
import os
import shutil
import struct
import subprocess
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from functools import lru_cache
from pathlib import Path
from threading import Lock

import test_game as game
from story_routes import ROUTES, START

# 无外景入口的子地图要从父地图的跳转口进入。
PARENT = {13: 11, 14: 15, 88: 86, 89: 87, 28: 93, 42: 99, 81: 57, 82: 55, 83: 95}


class World:
    def __init__(self):
        data = game.build_clzr.MOD / "data"
        saves = data / "save"
        records = (saves / "ranger.grp").read_bytes()
        scenes, stop = struct.unpack_from("<II", (saves / "ranger.idx").read_bytes(), 8)
        self.doors = {}
        for sid in range((stop - scenes) // 52):
            for off in (20, 24):
                x, y = struct.unpack_from("<hh", records, scenes + sid * 52 + off)
                if x > 0:
                    self.doors[y * 480 + x] = sid
        layers = [
            memoryview((data / f"build{a}.002").read_bytes()).cast("h") for a in "xy"
        ]
        self.blocked = {i for i, (x, y) in enumerate(zip(*layers)) if x or y}
        x, y = struct.unpack_from("<hh", records, 4)
        self.start = y * 480 + x

    @lru_cache(None)
    def path(self, start, scene):
        # 四向 A*，曼哈顿距离只估算剩余步数。途中绕开其他入口，避免意外切图。
        goals = [n for n, s in self.doors.items() if s == scene]
        if not goals:
            raise ValueError(f"场景 {scene} 没有大地图入口")
        gx, gy = goals[0] % 480, goals[0] // 480
        queue = [(0, 0, start)]
        cost, prev = {start: 0}, {}
        while queue:
            _, neg, pos = heapq.heappop(queue)
            if -neg != cost[pos]:
                continue
            if pos in goals:
                break
            for k, delta in enumerate((-480, 1, -1, 480), 1):
                n = pos + delta
                if cost.get(n, 10**6) <= 1 - neg or not (
                    10 <= n % 480 <= 470 and 10 <= n // 480 <= 470
                ):
                    continue
                if n not in goals and (n in self.blocked or n in self.doors):
                    continue
                prev[n] = pos, str(k)
                cost[n] = 1 - neg
                h = (
                    abs(n % 480 - gx) + abs(n // 480 - gy)
                    if len(goals) == 1
                    else min(
                        abs(n % 480 - g % 480) + abs(n // 480 - g // 480) for g in goals
                    )
                )
                heapq.heappush(queue, (cost[n] + h, -cost[n], n))
        else:
            raise ValueError(f"从 {start} 无法到达场景 {scene}")
        # 建筑入口可触发切图，但游戏保留门外最后一个可站立坐标。
        end = pos if pos not in self.blocked else prev[pos][0]
        steps = []
        while pos != start:
            pos, k = prev[pos]
            steps.append(k)
        return end, "".join(reversed(steps))

    def probe(self, name, host, fast):
        _, book, steps = ROUTES[name]
        steps = steps if name.startswith("school-") else START.split() + steps
        pos, current = self.start, 70
        roads = {}
        for step in steps:
            if not step[0].isdigit():
                continue
            scene = int(step.split(":")[0])
            # 这两个事件会让主角离场，下一步即便场景号相同也需要重新进门。
            if scene == current and step not in ("93:784", "55:801"):
                continue
            if (
                scene != current
                and PARENT.get(scene) != current
                and (PARENT.get(current) != scene or current == 13)
            ):
                dest = PARENT.get(scene, scene)
                key = pos * 128 + dest
                pos, roads[key] = self.path(pos, dest)
            current = -1 if step in ("93:784", "55:801") else scene
        header = (
            f"local fast={str(fast).lower()}\n"
            + "local roads={\n"
            + "".join(f'[{k}]="{v}",\n' for k, v in roads.items())
            + "}\n"
        )
        header += (
            "local parents={"
            + ",".join(f"[{s}]={p}" for s, p in PARENT.items())
            + "}\n"
        )
        header += f'local routeName,book,host="{name}",{book},{str(host).lower()}\n'
        header += f'local itinerary="{" ".join(steps)}"\n'
        return header + (game.ROOT / "tests/fox_walk.lua").read_text(encoding="utf8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "-j",
        "--jobs",
        type=int,
        help="并发路线数，默认主机按逻辑核心数，模拟器按一半核心数。1 表示串行",
    )
    parser.add_argument(
        "--source-scripts",
        action="store_true",
        help="在临时 ROM 中使用当前脚本和配置，允许本地 CIA 尚未重新打包",
    )
    parser.add_argument("routes", nargs="*")
    parser.add_argument(
        "--fast",
        action="store_true",
        help="模拟器仅省去画面显示和延时，保留按键和战斗结算",
    )
    parser.add_argument("--list", action="store_true")
    parser.add_argument(
        "--host", action="store_true", help="Lua 5.4 无画面运行，默认使用 Azahar"
    )
    parser.add_argument("--timeout", type=int, default=3600, help="单线超时秒数")
    args = parser.parse_args()
    if args.list:
        for name, (title, book, _) in ROUTES.items():
            print(f"{name:18} {book} {title}")
        return
    names = list(dict.fromkeys(args.routes or ROUTES))
    for name in names:
        if name not in ROUTES:
            parser.error(f"未知线路 {name}，用 --list 查看")
    cores = os.cpu_count() or 1
    if args.timeout <= 0:
        parser.error("--timeout 必须为正整数")
    if args.host and args.source_scripts:
        parser.error("--host 已直接使用源码，无需 --source-scripts")
    if args.jobs is not None and args.jobs < 1:
        parser.error("--jobs 必须为正整数")
    jobs = min(len(names), args.jobs or (cores if args.host else max(1, cores // 2)))
    started = time.monotonic()
    base = game.ROOT / "build/clzr"
    base.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(dir=base, prefix="story-"))
    print(run, flush=True)
    print(f"{len(names)} 条路线，并发 {jobs}", flush=True)
    world = World()
    # 同一段 A* 只计算一次。锁仅覆盖生成路线，Lua 进程和模拟器仍并行运行。
    planning = Lock()
    if not args.host:
        exe, core = game.emulator_paths()
        game.build_clzr.scripts(run / "expected")

    # 每个线程只负责启动和等待独立的 Lua / Azahar 进程，游戏状态不共享。
    def run_one(name):
        start = time.monotonic()
        work = run / name
        try:
            work.mkdir()
            with planning:
                probe = world.probe(name, args.host, args.fast)
            if args.host:
                (work / "probe.lua").write_text(probe, encoding="utf8")
                with (work / "game.log").open("wb") as log:
                    subprocess.run(
                        [
                            shutil.which("lua5.4") or "lua",
                            "tests/walk_host.lua",
                            str(work / "probe.lua"),
                            str(work),
                        ],
                        cwd=game.ROOT,
                        stdout=log,
                        stderr=subprocess.STDOUT,
                        timeout=args.timeout,
                        check=True,
                    )
            else:
                # 每条线独立虚拟 SD。临时 ROM 在该线结束后释放，避免全套占用数 GB。
                with tempfile.TemporaryDirectory(dir=work) as tmp:
                    tmp = Path(tmp)
                    game.prepare_probe(
                        tmp, run / "expected", probe, source_scripts=args.source_scripts
                    )
                    try:
                        slot = game.boot(
                            tmp, exe, core, "result.txt", timeout=args.timeout
                        )
                        shutil.copy(slot / "result.txt", work)
                    finally:
                        for log in tmp.rglob("*.log"):
                            shutil.copy(log, work)
            trace = (work / "result.txt").read_text(
                encoding="utf8" if args.host else "gbk", errors="replace"
            )
            lines = trace.splitlines()
            # 开场事件 691 在进入测试循环前触发，随后应记录当前路线名。
            if name not in lines[:2]:
                raise ValueError(f"测试结果与路线 {name} 不匹配，请检查 {work}")
            result = dict(
                passed=lines[-1] == "PASS",
                events=[int(s.split()[1]) for s in lines if s.startswith("event ")],
                result=lines[-1],
            )
        except (
            OSError,
            ValueError,
            RuntimeError,
            TimeoutError,
            subprocess.SubprocessError,
        ) as e:
            result = dict(passed=False, result=str(e))
        result["seconds"] = round(time.monotonic() - start, 2)
        return result

    # 优先启动长线。只在主线程汇总，避免多个进程同时写报告，保留用户指定的顺序。
    results = {}
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        pending = {
            pool.submit(run_one, n): n
            for n in sorted(names, key=lambda n: len(ROUTES[n][2]), reverse=True)
        }
        for future in as_completed(pending):
            name = pending[future]
            result = results[name] = future.result()
            print(
                f"[{len(results)}/{len(names)}] {name} {result['result']} ({result['seconds']}s)",
                flush=True,
            )
            report = {n: results[n] for n in names if n in results}
            tmp = run / "report.tmp"
            tmp.write_text(
                json.dumps(report, ensure_ascii=False, indent=2), encoding="utf8"
            )
            tmp.replace(run / "report.json")
    covered = {e for r in results.values() if r["passed"] for e in r["events"]}
    elapsed = round(time.monotonic() - started, 2)
    stats = dict(
        mode="host" if args.host else "azahar",
        jobs=jobs,
        seconds=elapsed,
        fast=args.fast,
        source_scripts=args.source_scripts,
        covered=sorted(covered),
        missing=sorted(set(range(1087)) - covered),
    )
    (run / "coverage.json").write_text(
        json.dumps(stats, ensure_ascii=False, indent=2), encoding="utf8"
    )
    print(
        f"通过 {sum(r['passed'] for r in results.values())}/{len(names)}，耗时 {elapsed}s，触发 {len(covered)} 个不同事件"
    )
    raise SystemExit(0 if all(r["passed"] for r in results.values()) else 1)


if __name__ == "__main__":
    main()
