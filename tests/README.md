# 苍龙逐日剧情测试

在仓库根目录运行。所有命令使用 Python 3 和 Pillow。逐格测试沿用原来的 test_fox_walk.py 入口。

```sh
# 看编号和中文剧情名
python3 tools/test_fox_walk.py --list

# 用打包后的 GBK 脚本检查两版菜单、六种对白位置、物品和人物状态的边界
python3 tools/test_game.py --layout
lua5.4 tests/editor.lua

# 本机 Lua 5.4 检查两版全部场景，再跑所有已登记路线，默认按逻辑核心数并发
python3 tools/test_fox_walk.py --host
# 指定多条路线。-j 1 可以串行运行
python3 tools/test_fox_walk.py --host -j 2 fox-good fox-evil
# 单独检查出入口、跳转口和初始事件触发方式
lua5.4 tests/walk_host.lua --scenes clzr
lua5.4 tests/walk_host.lua --scenes original
# 三座闯王宝藏洞，覆盖初始银两、五千两和一万两
python3 tools/test_fox_walk.py --host snow snow-5000 snow-10000
# 全员菜单离队、小村重招和有剧情前置的队伍路线
python3 tools/test_fox_walk.py --host party party-fox party-guo party-ake party-ling party-tian party-reserve party-final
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

剧情顺序在 [story_routes.py](../tools/story_routes.py)。例如 `3:3/n` 表示在场景 3 触发事件 3 并选否，`49:11@207 -207 +204` 表示用七心海棠触发事件 11，再确认消耗了物品 207 并拿到 204。单个场景号仅进门。p、q 分别检查在队、离队，d 表示下一次进入大地图时用菜单遣散。m5000 表示将银两设为 5000，藏宝图仍由任务事件分配。除拜师路线外，默认先去青城派交介绍信。

添加路线使用 `route(英文名, 中文名, 目标物品编号, 步骤字符串)`。目标为 -1 时在步骤中写明最终断言，0 要求到达 GAME_END。新路线自动加入全套，也能单选。需要在同一存档验证多条线时，应像 campaign 一样合并重复前置、处理背包和队伍变化。

[Python 入口](../tools/test_fox_walk.py) 用 A* 找大地图道路。[Lua 驱动](fox_walk.lua) 在场景内按实时碰撞做广度优先搜索，发送方向键，按事件格类型对话、用物品或踩格。它记录游戏实际加载的事件，核对指定事件确实发生。测试强化主角并使用群攻和自动战斗，武当传功需要主角实际落败三次。不会把战斗结果改成指定值。

[本机后端](walk_host.lua) 用 Lua 模拟地图和内存接口，固定随机种子，跳过显示、音频和对白文本。适合快速检查剧情逻辑，无法验证 3DS 原生接口或画面。Azahar 也由 Lua 注入按键，无需人工操作。

[场景检查](scene_transitions.lua) 在独立进程中开放入口，直接放置人物并跳过路过剧情，检查切图后原地停留是否回跳，以及地图上需要用物品触发的事件是否挂错栏。逐格路线则按实际剧情解锁入口，出场后空等三帧。闯王宝藏还检查军刀开门、取书、离场，以及在 85 号洞口撞墙后走开再主动进洞。标题读档测试会在临时存档中模拟旧版 84 号机关，核对修复后已开启的机关不会重置。

[队伍检查](party.lua) 从离队脚本独立提取 50 个队员编号，郭靖两个阶段分别计算。每个编号依次放在队伍第 2 至第 6 位，从大地图菜单离队，逐格走回小村重招。核对队友顺序、拒绝、满员、指定队友在队或不在队、重招后小村事件清除和重复入队保护。队伍初始构成由测试指定。另有七条路线按剧情招募，郭靖线提高品德，霍都线在邀请前降低品德。乔峰仅在钓鱼岛临时参战，随战后轮换离队。标题读档测试还模拟重复队员和候战位置冲突。

当前清单共 54 条，包含原有的 28 条天书分线、17 条支线、1 条单档通关，以及 8 条队伍测试（其中 1 条也通关）。逐格覆盖取决于路线清单。所有 1087 个事件的指令测试由 [clzr_events.lua](clzr_events.lua) 单独完成，其中 589 和 590 按修正后的霍都候战位置单独校验。模拟的条件分支不能证明该事件在地图上可达。

## 无窗口并发录制

macOS 下加 `--dump`。需要本机 C 编译器、FFmpeg、Azahar libretro 动态库和上述 CIA 构建工具。默认核心在 build/mac-test/azahar_libretro.dylib，也可设置 AZAHAR_CORE。这个模式不启动 RetroArch，不创建显示窗口或打开音频设备，不录桌面或麦克风。不能和 `--fast`、`--host` 同用。省略路线名会录制全部已登记路线，长线需预留磁盘空间，必要时增大超时。

```sh
# 飞狐攻略需要的两路素材，snow 包含飞狐正线
python3 tools/test_fox_walk.py --dump --source-scripts -j 2 snow fox-evil

# 全套并发录制
python3 tools/test_fox_walk.py --dump --source-scripts -j 8 --timeout 14400

# 单档录到结局。示例使用 v0.7 构建时留存的 ELF，根目录 CIA 也要对应同一版本。
python3 tools/test_fox_walk.py --dump --engine build/map-delta/compile/game/build/clzr/engine.elf --timeout 14400 campaign
```

录制发行版时可用 `--engine` 指定对应的 ELF。启动前会逐字节比对临时测试包和根目录 `canglong-zhuri-3ds.cia` 的 `code.bin`，匹配后把 SHA-256 写入路线目录的 `engine.log`。此模式保留 CIA 的资源和脚本，仅在临时副本追加自动操作脚本，不能和 `--host` 或 `--source-scripts` 同用。

[录制进程](../tools/azahar_dump.c) 从软件渲染回调读双屏，从同一个核心的音频回调读立体声，以采样数计时。每个进程的 HOME、存档、ROM、视频管道和临时音频单独创建。缺帧、完全静音、时间轴与游戏事件不符或编码失败会报错，不回退到桌面播放。每条路线输出以下文件。

- capture.mp4 保存上下两屏 400×480、30 fps、H.264 和 AAC 双声道。
- events.tsv 每行记录录像秒数和游戏动作，可按 event、battle、entered 查找剪辑点。
- result.txt、game.log 和 dump.log 用于复查路线、加载过程和编码。

## 复剪第一期攻略

[飞狐剪辑脚本](../tools/guide/fox.py) 使用 macOS 系统字体、Python 的 OpenCV、Pillow 和 NumPy，以及 FFmpeg。两条路线必须在同一批中录制。解说分句见 [fox.json](../tools/guide/fox.json)，配音目录按从 0 起算的 段号-句号.wav 命名。剪辑脚本按参考时间表和实录事件重新定位镜头，重录后仍应检查战斗和道具弹窗是否对齐。

```sh
python3 tools/guide/fox.py build/clzr/story-批次号 build/guide/voice build/guide/out
```

输出的 MP4 自带章节。章节导航.html 和成片放在一起，打开网页可以手动跳转。发布后在页面输入 BV 号生成带时间参数的链接。也可在剪辑命令后加 `--index-only --bv 实际BV号` 重新生成索引文本。B 站端的章节展示和跳转需在投稿后确认。
