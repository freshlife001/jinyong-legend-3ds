# 苍龙逐日剧情测试

在仓库根目录运行。所有命令使用 Python 3 和 Pillow。逐格测试沿用原来的 test_fox_walk.py 入口。

```sh
# 看编号和中文剧情名
python3 tools/test_fox_walk.py --list

# 本机 Lua 5.4 跑所有已登记路线，默认按逻辑核心数并发
python3 tools/test_fox_walk.py --host
# 指定多条路线。-j 1 可以串行运行
python3 tools/test_fox_walk.py --host -j 2 fox-good fox-evil
# 单档十四天书到结局
python3 tools/test_fox_walk.py --host campaign

# Azahar 用当前源码并发跑，跳过部分绘制与延时
python3 tools/test_fox_walk.py --source-scripts --fast -j 12
# 严格核对 CIA 内脚本，保留正常显示，单独跑飞狐正线
python3 tools/test_fox_walk.py fox-good
# 逐事件对照 kdef 原始指令与分支
python3 tools/test_game.py --events
```

Azahar 需要 RetroArch、Azahar 核心、ctrtool、makerom、苍龙 CIA 和 build/clzr/engine.elf。可通过 RETROARCH、AZAHAR_CORE、CTRTOOL、MAKEROM 指定路径。默认核对包内脚本和配置，若源码更新可重新执行 `make clzr-cia`，或用 `--source-scripts` 将当前 Lua、对白和配置写入临时副本。后者不能验证已发布 CIA 的内容。两种方式都会在临时游戏中加入测试代码。

## 并发与报告

每条路线从独立的新游戏开始。不同路线可以并发，单条路线内的行走、选择、交物品和战斗依次执行。长路线优先启动。Azahar 默认并发数为逻辑核心数的一半，至少 1。可用 `-j N` 或 `--jobs N` 覆盖，最多同时启动所选路线数。模拟器会打开多个窗口，共享 CPU 与 GPU。单线进程超时默认 3600 秒，可用 `--timeout` 调整。

首行打印本次目录 `build/clzr/story-*`。每条路线独立保存日志和结果，临时 ROM 和虚拟 SD 在该线结束后释放。任一失败会返回非零退出码，其他路线继续跑完。

- `report.json` 在每条路线完成时更新，包含耗时、结论和实际触发的事件序列。
- `coverage.json` 记录总耗时、并发数、通过路线触发的事件编号和未覆盖编号。选择部分路线时仅统计本次运行。
- `路线名/result.txt` 可查操作、事件、战斗、步数及失败原因。没有此文件时先看同目录下的 game.log 和模拟器日志。

## 如何读路线

剧情顺序在 [story_routes.py](../tools/story_routes.py)。例如 `3:3/n` 表示在场景 3 触发事件 3 并选否，`49:11@207 -207 +204` 表示用七心海棠触发事件 11，再确认消耗了物品 207 并拿到 204。单个场景号仅进门。p、q 分别检查在队、离队，d 表示下一次进入大地图时用菜单遣散。除拜师路线外，默认先去青城派交介绍信。

添加路线使用 `route(英文名, 中文名, 目标物品编号, 步骤字符串)`。目标为 -1 时在步骤中写明最终断言，0 要求到达 GAME_END。新路线自动加入全套，也能单选。需要在同一存档验证多条线时，应像 campaign 一样合并重复前置、处理背包和队伍变化。

[Python 入口](../tools/test_fox_walk.py) 用 A* 找大地图道路。[Lua 驱动](fox_walk.lua) 在场景内按实时碰撞做广度优先搜索，发送方向键，按事件格类型对话、用物品或踩格。它记录游戏实际加载的事件，核对指定事件确实发生。测试强化主角并使用群攻和自动战斗，武当传功需要主角实际落败三次。不会把战斗结果改成指定值。

[本机后端](walk_host.lua) 用 Lua 模拟地图和内存接口，固定随机种子，跳过显示、音频和对白文本。适合快速检查剧情逻辑，无法验证 3DS 原生接口或画面。Azahar 也由 Lua 注入按键，无需人工操作。

当前清单包含十四天书的 26 条分线、17 条支线和 1 条单档通关路线。逐格覆盖取决于路线清单。所有 1087 个事件的指令测试由 [clzr_events.lua](clzr_events.lua) 单独完成，其中模拟的条件分支不能证明该事件在地图上可达。
