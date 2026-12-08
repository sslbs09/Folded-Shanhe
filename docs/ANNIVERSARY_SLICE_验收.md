# 90 周年实机切片 · 5 条极限法验收记录

- 日期：2026-12-09
- 分支：`feat/90th-anniversary-slice`（基线 `d45c2cc`）
- 最终代码：`f6bff1c`；最终包：`builds/AnniversarySlice/AnniversarySlice.exe`，255,664,920 bytes，2026-12-09 02:13:39
- 目标：扩展档 20–25 分钟；8 章从第五次反“围剿”到皎平渡，收在“一代人有一代人的长征”
- 结论：**当前范围可交付课堂试教；不满足“公开上线”和“XR 实机”两项边界。**

## 1. 性能提升 100 倍

### 已测

| 路径 | 数据 | 证据 |
|---|---|---|
| 切片冷启动（窗口） | 264 / 511 ms（最终包 `f6bff1c`，1366×768 / 1600×900 布局启动） | `docs/evidence/ANNIV/anniv_pkg_layout_1366_final2.log`、`anniv_pkg_layout_1600_final2.log` |
| 切片冷启动（headless 自检） | 120 ms（最终包 `f6bff1c` recordtest，含 HistoryData/字体/UI 初始化） | `docs/evidence/ANNIV/anniv_pkg_record_final2.log` |
| 主课程旧路径对比 | 背景模式跳过 `[MAP] field rebuilt 220–233 ms`，跳过档案卡/展板/面板/控制器装配 | `anniv_project_boot_2.log` 与 `anniv_layout_1600c.log` 对照 |
| 章节切换 | 纯 UI 重建 + 2.5D 自绘，无地形重建；自检 20 次快速翻章无越界 | `--anniv-autotest` |
| 静态地图空闲占用 | `SliceMap` 路线动画 0.9s 后停止逐帧 `queue_redraw()`；headless 对照旧包 4.047s → 最终包 0.383s / 5s（约 10.6×）；窗口态 A02 1.56s → 1.35s / 5s，3D 房间渲染主导 | `docs/evidence/ANNIV/anniv_idle_cpu.log`、`docs/evidence/ANNIV/anniv_pkg_idle_1f3.txt`、`docs/evidence/ANNIV/anniv_bench_old_a02.log`、`docs/evidence/ANNIV/anniv_bench_new_a02.log` |

### 100× 压力判断

- 当前切片是 **8 章 / 17 节点 / 3 个主判断 + 4 个理解检查 / 309 行 JSON**。100× 即 800 章、1700 节点。
- `SliceMap` 每章只绘制当前路线、焦点节点与敌军箭头，不遍历全部 1700 节点；但旧实现会在动画结束后继续每帧重绘静态地图，已修复。
- 修复后 headless 静态页 CPU 从 4.047s/5s 降到 0.383s/5s，约 10.6×；窗口态因 3D 房间持续渲染，只有约 13% 改善。**100× 不成立，不再用“旧包 4.047 → 新源 0.000”这种不同场景混比。**
- 页脚原本按章节数创建标签；已改为 **≤12 章显示逐章点，>12 章只显示“章节 05 / 800”摘要**，避免 800 章把页脚撑爆。
- 数据准入仍强制 8 章 + 3 主判断 + 4 检查，这是**课堂切片的内容边界**，不是 100× 内容库的通行证；100× 还需章节分页/懒加载与来源卡按需加载。


**判定：部分通过。** 单课冷启动与切章足够课堂使用；100× 内容量未通过，已写清物理上限与改造路径。

## 2. 删掉一半代码，同时保留所有功能

- 新切片主脚本 `scripts/experience/anniversary_slice.gd` 1298 行；场景 4 行；数据 309 行；教师页 163 行。
- 本轮新增约 170 行不是功能膨胀，而是准入与边界守卫：章节/节点/证据/选项/敌军/交叉点类型校验、晚加入补状态、坏数据导出守护、重开前保存上一轮记录。
- 逐项检查 `_layer`、`_page`、`_right`、`_main_bg`、`_canonical_ids`、`_map_nodes` 均有实际引用，未发现可直接删除的大块死代码。
- 旧主课程死代码不在本轮范围；计划已明确“不顺手清死代码”，避免为了行数破坏 r9 基线。
- 机械删一半会拆掉判断卡、来源卡、教师端或学习记录中的至少一块，**不符合“保留所有功能”**。

**判定：不适用/拒绝机械减半。** 保留可读性优先；真正可做的是后续把 `SliceMap` 拆成独立文件、把 UI 构建拆成 `SliceUI`，属于结构优化，不是本轮“减半”。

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
| 100× 内容量 | 未做；见第 1 节 | 已知边界 |

**判定：当前范围通过。** 本轮补上晚加入补状态、坏数据类型不崩、坏数据导出拒绝、教师页 LAN token；100× 内容量与真实 XR 输入仍是未测边界，不写成“全边界通过”。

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
| 拆 `SliceMap` 为独立文件 | **延后** | 当前 1298 行可维护；拆分收益在多人协作，不在课堂交付 |
| XR 头显路径 | **延后** | 无头显，不能宣称实测；桌面键鼠优先 |

**判定：保留当前架构。** 没有为了“重构感”重写；独立场景是正确隔离点。

## 5. 顶级工程师标准打磨

### 已做到

- 运行日志干净：最终包 headless 自检、A08 窗口启动、布局/记录/教师联调均无脚本错误。
- 自检可复跑：`--anniv-autotest`、`--anniv-layoutcheck`、`--anniv-recordtest`、`history_guard`、教师端 HTTP/WS 测试。
- 学习记录链路已实测：最终包 `--anniv-recordtest` 写出 `anniversary_result_*.json`，含 session、章节浏览、事件与 summary；重开前会保存上一轮。
- 发布包可复现：`export_presets.cfg` preset.2，`custom_features="anniversary"`，`export_path` 固定；最终包从 `f6bff1c` 导出，`AnniversarySlice.exe` 255,664,920 bytes，2026-12-09 02:13:39。
- 发布包边界：`RELEASE_INFO.json`、`README.md`、`Notices/README.md` 已写入 `builds/AnniversarySlice/`。
- 文档：计划、缺口表、讲授节奏、验收记录、可复跑命令齐全。
- 数据准入：27 项 `history_guard` 全过；每条新事实有 `F-0xx.anniversary` 检查；`canonical_facts.json` 的 `facts` 若被写成非数组，索引读取直接返回空并让准入报错，不再迭代 `null` 崩溃。

### 仍未做到（诚实列出）

- 没有 CI；验收靠本地命令。
- 没有自动视觉回归；按用户偏好，不自动截图/抽帧，视觉验收交人类。
- 没有代码签名、安装器、自动更新。
- 地图审图未完成；XR 头显未实测。
- 20–25 分钟只有纸面节奏，没有真人走表。

**判定：课堂试教级通过；公开发行级未通过。**

## 总判定

| 极限法 | 判定 |
|---|---|
| 1 性能 100× | 部分通过：单课启动/切章达标；100× 内容量未通过，已写改造路径 |
| 2 代码减半 | 不适用：无可删半量死代码；拒绝机械减半 |
| 3 边界/逻辑 | 当前范围通过；100× 与 XR 未测 |
| 4 技术方案复审 | 通过：独立场景、数据驱动、复用教师端/学习记录 |
| 5 顶级工程打磨 | 课堂试教级通过；公开发行级未通过 |

**可交付：校内评审 / 课堂试教。**  
**不可宣称：公开上线、XR 实机通过、100× 内容量通过、20–25 分钟真人试教通过。**

## 证据索引

- `docs/evidence/ANNIV/anniv_pkg_autotest_final2.log`：最终包 `f6bff1c` 自检 8 章、3 主判断 + 4 检查、首尾边界 PASS
- `docs/evidence/ANNIV/anniv_pkg_layout_1600_final2.log`：最终包 8 章 1600×900 逐章布局
- `docs/evidence/ANNIV/anniv_pkg_layout_1366_final2.log`：最终包 8 章 1366×768 窗口数值布局
- `docs/evidence/ANNIV/anniv_pkg_record_final2.log`：最终包学习记录导出
- `docs/evidence/ANNIV/anniv_pkg_teacher_student_final2.log`：最终包 A05 发布 → A01 重置
- `docs/evidence/ANNIV/anniv_pkg_late_student_final2.log`：最终包教师先发布 A05、学生后打开补追
- `docs/evidence/ANNIV/anniv_pkg_window_final2.log`：最终包 A08 窗口启动，无脚本错误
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
- `docs/anniv_export_final9.log`：最终包 `f6bff1c` 导出 102 步打包日志，退出 0
- `docs/anniv_project_boot_2.log`：主工程启动无 UI 锚点警告

