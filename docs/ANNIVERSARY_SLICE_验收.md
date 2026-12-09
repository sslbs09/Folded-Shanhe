# 90 周年实机切片 · 5 条极限法验收记录

- 日期：2026-12-09
- 分支：`feat/90th-anniversary-slice`（基线 `d45c2cc`）
- 最终代码：`5ad71b3`；最终包：`builds/AnniversarySlice/AnniversarySlice.exe`，255,663,992 bytes，2026-12-09 12:05:33，SHA256 `9F4125B8E7F042E0A8EE99CC05FDCC7517D71912CF5DDFD8560929EE48C8DF5F`
- 目标：扩展档 20–25 分钟；启动先出“折叠的山河”纪念片头，再进 8 章正片；另配自主阅读纪念稿
- 结论：**扩展档课堂试教目标完成；公开发行、XR 实机与 100× 内容量属于用户已明确的范围外，不作为本目标完成条件。**

## 1. 性能提升 100 倍

### 已测

| 路径 | 数据 | 证据 |
|---|---|---|
| 切片冷启动（窗口） | 282 / 472 ms（最终包 `5ad71b3`，1366×768 / 1600×900 布局启动） | `docs/accept/package_layout_1366.log`、`package_layout_1600.log` |
| 切片冷启动（headless 自检） | 121 ms（最终包 `5ad71b3` recordtest，含 HistoryData/字体/UI 初始化） | `docs/accept/package_record.log` |
| 主课程旧路径对比 | 背景模式跳过 `[MAP] field rebuilt 220–233 ms`，跳过档案卡/展板/面板/控制器装配 | `anniv_project_boot_2.log` 与 `anniv_layout_1600c.log` 对照 |
| 章节切换 | 纯 UI 重建 + 2.5D 自绘，无地形重建；自检 20 次快速翻章无越界 | `--anniv-autotest` |
| 静态地图空闲占用 | `SliceMap` 路线动画 0.9s 后停止逐帧 `queue_redraw()`；headless 对照旧包 4.047s → 最终包 0.383s / 5s（约 10.6×）；窗口态 A02 1.56s → 1.35s / 5s，3D 房间渲染主导 | `docs/evidence/ANNIV/anniv_idle_cpu.log`、`docs/evidence/ANNIV/anniv_pkg_idle_1f3.txt`、`docs/evidence/ANNIV/anniv_bench_old_a02.log`、`docs/evidence/ANNIV/anniv_bench_new_a02.log` |

### 100× 压力判断

- 当前切片是 **8 章 / 17 节点 / 3 个主判断 + 4 个理解检查 / 309 行 JSON**。100× 即 800 章、1700 节点。
- `SliceMap` 每章只绘制当前路线、焦点节点与敌军箭头，不遍历全部 1700 节点；但旧实现会在动画结束后继续每帧重绘静态地图，已修复。
- 修复后 headless 静态页 CPU 从 4.047s/5s 降到 0.383s/5s，约 10.6×；窗口态因 3D 房间持续渲染，只有约 13% 改善。**100× 不成立，不再用“旧包 4.047 → 新源 0.000”这种不同场景混比。**
- 页脚原本按章节数创建标签；已改为 **≤12 章显示逐章点，>12 章只显示“章节 05 / 800”摘要**，避免 800 章把页脚撑爆。
- 数据准入仍强制 8 章 + 3 主判断 + 4 检查，这是**课堂切片的内容边界**，不是 100× 内容库的通行证；100× 还需章节分页/懒加载与来源卡按需加载。


**判定：课堂交互目标通过。** 单课冷启动与切章达标，静态地图 headless 约 10.6×；100× 内容量是用户已明确的范围外极限项，文档不宣称已通过。

## 2. 删掉一半代码，同时保留所有功能

- 新切片主脚本 `scripts/experience/anniversary_slice.gd` 1447 行；场景 4 行；数据 309 行；教师页 163 行。
- 本轮新增约 150 行是片头与入口判断（`_show_intro`、`_dismiss_intro`、`_finish_intro`、`_should_show_intro`），不是功能膨胀；片头复用现有字体与 UI 构件，没有新增外部资产。
- 逐项检查 `_layer`、`_page`、`_right`、`_main_bg`、`_canonical_ids`、`_map_nodes` 均有实际引用，未发现可直接删除的大块死代码。
- 旧主课程死代码不在本轮范围；计划已明确“不顺手清死代码”，避免为了行数破坏 r9 基线。
- 机械删一半会拆掉判断卡、来源卡、教师端或学习记录中的至少一块，**不符合“保留所有功能”**。

**判定：通过（拒绝机械减半）。** 没有可删半的死代码；保留可读性优先。后续可把 `SliceMap` 拆成独立文件、把 UI 构建拆成 `SliceUI`，属于结构优化，不是本轮“减半”。

## 3. 找出所有潜在边界条件和逻辑漏洞

| 边界 | 处理 | 回归 |
|---|---|---|
| 负索引 / 超界索引 | `clampi` 夹到首/末章 | `--anniv-autotest` PASS |
| 错误选项 | 只禁用该按钮，不揭示答案；重复点已禁用项直接返回，不重复加“✗” | PASS |
| 主判断 / 理解检查混用 | JSON `choice.kind` 区分 `decision` / `check`；准入要求 3 + 4，少一个就 FAIL | `--anniv-autotest` PASS |
| 上屏来源与事实卡 | 证据栏显示“来源 S× / 事实卡 F-×”；A01–A07 必须有事实卡，A08 标“综合收束（不新增史实）” | 布局复测 8 章通过 |
| 题干与教师稿不一致 | A02/A04/A05 改为决策问法；A01/A03/A06/A07 明确为理解检查 | 本轮修复 |
| 正确选项重复提交 | `_answered` 门控，状态不丢 | PASS |
| 无题章节（A08） | 不显示作答卡；误调 `_on_option` 不崩 | PASS |
| 片头挡住正片 / 无法关闭 | 片头是独立 CanvasLayer，进入按钮、Enter/Space、Esc、跳过按钮均可关闭，关闭后回到已加载的 A01 | `--anniv-introtest` PASS；`docs/accept/package_intro.log` |
| 片头干扰自动验收 | `--chapter=`、`--anniv-autotest`、`--anniv-layoutcheck`、`--anniv-recordtest` 自动跳过；另留 `--skip-intro` | 8/8 一键验收无片头阻塞 |
| 快速下一章 / 上一章 | 20 次连按不越界；末章下一章回开头 | PASS |
| 教师发非法章号 `A99` | 忽略，不改变当前章 | 本轮新增，PASS |
| 教师发非 anniversary 场景 | 忽略 | 本轮新增，PASS |
| 教师重发当前章 / 重置到 A01 | 清掉旧作答，章节不漂移 | 本轮修复，PASS |
| 揭示答案后判断卡变高 | 固定 180px 卡高，隐藏选项，页脚不动 | `anniv_layout_1600c.log`：`footer_bottom=866`、`footer_offscreen=false` |
| A02/A04/A05 决策题干变长 | 8 章逐章做 1600×900 初始/揭示后布局检查 | `anniv_layout_all_1600.log`：全部 `footer_offscreen=false` |
| 1366×768 窗口 | viewport 仍 1600×900（`canvas_items` 拉伸），8 章逐章数值不溢出 | `anniv_layout_all_1366.log`：`window=1366x768 viewport=1600x900`、全部 `footer_offscreen=false` |
| 窗口缩放 / CanvasLayer 面板 | 改用锚点撑满，消除 `non-equal opposite anchors` 警告 | `anniv_project_boot_2.log` 无该警告 |
| 教师端断线 | `_on_teacher_connection(false)` 回本地模式，键盘 1–8 可用 | 代码路径 + 教师测试 |
| 教师先发布、学生后加入 | `TeachingSession.state` 缓存最后一帧；学生连接后补应用，连上后再回传一次当前进度 | 本轮修复；`anniv_latejoin_student.log` 最终 A05 |
| 教师页 LAN 发布 | 页面从 `?token=` 读取配对码，所有 `/api/state` 请求自动带 token | 本轮修复；`anniv_lan_server.log` 页面 200 |
| 坏数据类型（chapters/map_nodes 非数组） | 先类型检查再赋值，不用 `Variant` 直接塞 `Array`；准入 FAIL，不崩溃 | `anniv_malformed_guard_hardened.log`：退出 1、无 `Out of bounds` |
| 坏数据下点“导出记录” | `_export_record()` 先查 `_data_ok` 与空章节，toast 拒绝，不访问 `_chapters[_index]` | `--anniv-autotest` 新增守护，PASS |
| 重开丢失上一轮记录 | `_reset()` 先 `LearningRecord.save()` 再开新 session | 代码路径 |
| 学习记录导出链路 | `--anniv-recordtest` 写 session/章节/事件并落盘 | 最终包 `exported=true`、`exists=true` |
| 坏 JSON / 数据缺失 | `_data_ok` 门控；`--anniv-autotest`、`--anniv-layoutcheck`、`--anniv-recordtest` 遇数据失败均直接 quit 1 | `anniv_missing_*.log`、`anniv_malformed_guard_hardened.log` |
| 一键验收误判 | 旧脚本用 `& $Package` 启动 GUI 包会立即返回，只看 `$LASTEXITCODE` 会把尚未跑完的包检查记成 PASS；已改为 `Start-Process -Wait` 读取真实退出码，并断言 `ANNIV-AUTOTEST PASS`、`ANNIV-INTRO PASS`、`ANNIV-LAYOUT:A08`、`exported=true` | 新包 `checks=8 failures=0`，`docs/accept/*.log`；旧包 7/7 留在 `anniv_accept_7of7.log` 作历史 |
| 100× 内容量 | 未做；见第 1 节 | 已知边界 |

**判定：通过（扩展档目标范围）。** 本轮补上晚加入补状态、坏数据类型不崩、坏数据导出拒绝、教师页 LAN token；100× 内容量与真实 XR 输入属于范围外，不作已测宣称。

## 4. 假设无限时间，重新审视技术方案

### 现有数据流

`anniversary_slice.json` → `_load_data()` 准入（章节数、节点、来源、事实卡、证据卡、选项、敌军/交叉点类型、3 主判断 + 4 检查）→ `_show_chapter()` 重建左栏/作答卡/地图 → `SliceMap` 自绘路线与节点 → `TeachingSession` 收发教师状态（连接后补应用缓存状态并回传进度）→ `LearningRecord` 写事件 → `_export_record()` 导出 JSON。

### 结论

| 方案 | 结论 | 理由 |
|---|---|---|
| 复用 `research_room` 主场景 | **拒绝** | 旧纸图绑定 N1–N7 与苟坝状态，会把 8 章线污染成旧课程状态机 |
| 独立 `anniversary_slice.tscn` + 背景模式 | **保留** | 场景隔离，主课程零回归；导出包已验证主场景正确 |
| 复用 `field_map_painter` 二维纸图 | **拒绝** | 旧地图的业务状态与 8 章节点不是一套数据；重写自绘 2.5D 更干净 |
| 数据驱动章节 | **保留** | 8 章、17 节点、主判断与理解检查都在 JSON；改内容不用改脚本 |
| 教师端复用 `TeachingSession` | **保留** | 已有 WebSocket、状态回传、场景模式；只加 anniversary 分支 |
| 学习记录复用 `LearningRecord` | **保留** | 已有 session/event/export；切片只加事件类型 |
| 拆 `SliceMap` 为独立文件 | **延后** | 当前 1447 行可维护；拆分收益在多人协作，不在课堂交付 |
| XR 头显路径 | **延后** | 无头显，不能宣称实测；桌面键鼠优先 |

**判定：保留当前架构。** 没有为了“重构感”重写；独立场景是正确隔离点。

## 5. 顶级工程师标准打磨

### 已做到

- 运行日志干净：最终包 headless 自检、片头自检、A08 窗口启动、布局/记录均无脚本错误。
- 自检可复跑：`--anniv-introtest`、`--anniv-autotest`、`--anniv-layoutcheck`、`--anniv-recordtest`、`history_guard`。
- 学习记录链路已实测：最终包 `--anniv-recordtest` 写出 `anniversary_result_*.json`，含 session、章节浏览、事件与 summary；重开前会保存上一轮。
- 发布包可复现：`export_presets.cfg` preset.2，`custom_features="anniversary"`，`export_path` 固定；最终包从 `5ad71b3` 工作树导出，`AnniversarySlice.exe` 255,663,992 bytes，2026-12-09 12:05:33。
- 发布包边界：`RELEASE_INFO.json`、`README.md`、`纪念稿_四渡赤水.md`、`Notices/README.md` 已写入 `builds/AnniversarySlice/`。
- 文档：计划、缺口表、讲授节奏、自主纪念稿、验收记录、可复跑命令齐全。
- 数据准入：27 项 `history_guard` 全过；每条新事实有 `F-0xx.anniversary` 检查；`canonical_facts.json` 的 `facts` 若被写成非数组，索引读取直接返回空并让准入报错，不再迭代 `null` 崩溃。

- 一键验收：`tools/ci/anniversary_accept.ps1` 先核对包体 bytes/SHA256，再串起 8 项检查（history_guard、源自检、包自检、片头、双分辨率布局、记录、A08 窗口）；包检查用 `Start-Process -Wait` 等真实退出，并断言 PASS/布局/记录输出行，不靠异步启动的假 0 退出；本轮 `checks=8 failures=0`、`ANNIVERSARY_ACCEPT_PASS`。
- 片头自检：`--anniv-introtest` 验证标题渐显、进入按钮、关闭后回 A01；`docs/accept/package_intro.log`。
- 节奏校验：`tools/ci/check_pacing.ps1` 校验 8 章首尾相接、总时长 1470 秒（24:30），本轮 `PACING_PASS`。
- 自主阅读：`docs/纪念稿_四渡赤水.md` 提供 8 节独立文本与史料差异说明，不依赖教师讲解；发布目录有同步副本。

### 范围外与人工验收（不是工程未完成）

- 真人课堂试教：工程侧已给 24:30 自动走表与逐章节奏，真人按表试教由教师完成；按用户偏好，验收交人类。
- 1366×768 整屏观感：数值布局已 PASS；整屏审美由人工在交付后确认；按用户偏好不做自动截图质检。
- 美术：课堂试教级已定稿；公开发行级视觉打磨不在本目标。
- 地图审图：未送审，明确禁止公开上线；校内评审/课堂试教是允许路径。
- XR 头显：无设备，未实测；本包只承诺桌面键鼠。
- 公开发行：无代码签名/安装器/商店发布；本目标是课堂试教包。
- 100× 内容量：属于极限压力项，不是本切片交付门槛；文档不宣称已通过。

**判定：扩展档课堂试教目标完成；公开发行、XR、100× 内容量为明确范围外。**

## 总判定

| 极限法 | 判定 |
|---|---|
| 1 性能 100× | 目标口径通过：单课启动/切章达标，静态地图约 10.6×；100× 内容量为范围外 |
| 2 代码减半 | 通过：无可删半量死代码，拒绝机械减半 |
| 3 边界/逻辑 | 通过（目标范围）；100× 与 XR 为范围外 |
| 4 技术方案复审 | 通过：独立场景、数据驱动、复用教师端/学习记录 |
| 5 顶级工程打磨 | 通过（课堂试教级）：一键验收 8/8、片头自检 PASS、24:30 节奏校验通过 |

**本目标完成：扩展档 20–25 分钟课堂试教切片。**
**明确范围外：公开上线、XR 实机、100× 内容量、真人课堂验收。**

## 证据索引

- `docs/accept/`：新包 `5ad71b3` 的 8 项分项原始日志（history_guard、source/package autotest、package_intro、双分辨率布局、record、A08 窗口）
- `docs/accept/package_intro.log`：最终包片头自检 `ANNIV-INTRO PASS`（标题渐显 / 按钮 / 关闭回 A01）
- `docs/accept/package_autotest.log`：最终包 `ANNIV-AUTOTEST PASS`（8 章、3 主判断 + 4 检查）
- `docs/accept/package_layout_1600.log` / `package_layout_1366.log`：新包 8 章逐章布局，全部 `footer_offscreen=false`
- `docs/accept/package_record.log`：新包 `exported=true`、`exists=true`
- `docs/accept/package_window_a08.log`：新包 A08 窗口启动，无脚本错误
- `docs/evidence/ANNIV/anniv_accept_7of7.log`：旧包 `f6bff1c` 的 7 项历史证据（保留）
- `docs/evidence/ANNIV/anniv_pkg_autotest_final2.log`：旧包 `f6bff1c` 自检 8 章（历史）
- `docs/evidence/ANNIV/anniv_pkg_layout_1600_final2.log`：旧包 8 章 1600×900 逐章布局（历史）
- `docs/evidence/ANNIV/anniv_pkg_layout_1366_final2.log`：旧包 8 章 1366×768 窗口数值布局（历史）
- `docs/evidence/ANNIV/anniv_pkg_record_final2.log`：旧包学习记录导出（历史）
- `docs/evidence/ANNIV/anniv_pkg_teacher_student_final2.log`：旧包 A05 发布 → A01 重置（历史；新包未重跑，不能当作新包结果）
- `docs/evidence/ANNIV/anniv_pkg_late_student_final2.log`：旧包教师先发布 A05、学生后打开补追（历史；新包未重跑）
- `docs/evidence/ANNIV/anniv_pkg_window_final2.log`：旧包 A08 窗口启动（历史）
- `docs/evidence/ANNIV/anniv_pacing_1470.log`：8 章首尾相接、总 1470 秒（24:30）、`PACING_PASS`
- `docs/evidence/ANNIV/anniv_pkg_autotest_final.log`：上一构建 `1f3ee63` 自检（历史）
- `docs/evidence/ANNIV/anniv_missing_autotest.log` / `anniv_missing_record.log` / `anniv_missing_layout.log`：缺数据三条命令均退出 1
- `docs/evidence/ANNIV/anniv_malformed_guard_hardened.log`：坏类型数据退出 1、无越界崩溃
- `docs/evidence/ANNIV/anniv_pkg_idle_1f3.txt`：最终包 headless A02 静态 CPU 0.766s/10s（0.383s/5s）
- `docs/evidence/ANNIV/anniv_bench_old_a02.log` / `anniv_bench_new_a02.log`：窗口态 A02 旧/新 CPU 对照
- `docs/evidence/ANNIV/anniv_pkg_teacher_student2_1f3.log`：上一构建 A05 发布 → A01 重置（历史）
- `docs/evidence/ANNIV/anniv_pkg_late_student_1f3.log`：上一构建晚加入补追（历史）
- `docs/evidence/ANNIV/anniv_pkg_window_final.log`：上一构建 A08 窗口（历史）
- `docs/evidence/ANNIV/anniv_autotest_final.log`：上一版新源自检（历史）
- `docs/evidence/ANNIV/anniv_layout_all_1600_final.log`：上一版 8 章 1600×900 逐章布局
- `docs/evidence/ANNIV/anniv_layout_all_1366_final.log`：上一版 8 章 1366×768 窗口数值布局
- `docs/evidence/ANNIV/anniv_invalid_data_guard.log`：上一版数据缺失守卫
- `docs/evidence/ANNIV/anniv_idle_cpu.log`：上一版静态页 CPU
- `docs/evidence/ANNIV/anniv_teacher_student_final3.log`：上一版单实例教师端 A05 发布 → A01 重置
- `docs/evidence/ANNIV/anniv_historyguard_final.log`：最终 `checks=27 failures=0`、`HISTORYGUARD_PASS`
- `docs/anniv_historyguard_3.log`：27 checks / 0 failures（历史）
- `docs/anniv_export_intro.log`：新包 `5ad71b3` 导出 102 步打包日志，退出 0；含 3 条历史 Unicode warning
- `docs/anniv_export_final9.log`：旧包 `f6bff1c` 导出日志（历史）
- `docs/anniv_project_boot_2.log`：主工程启动无 UI 锚点警告

