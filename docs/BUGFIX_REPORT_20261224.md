# 《折叠的山河》最终打包前 Bug 修复与一致性审计报告（2026-12-24）

- **工程仓库**：`E:\PROJECTS\FOLDED-SHANHE\development\reading-room`
- **分支与基线**：`fix/audit-20261220`（修复前基线 `a0ee797`；旧发布包 `E:\PROJECTS\FOLDED-SHANHE\releases\Spatial-Atlas-20261220-classroom` 对应 `source_head=f1a6e18`，仅作对照未修改）
- **运行环境**：Windows 11 / Node.js `v24.19.0` / Python `3.13.15`（已装 `python-pptx`、`playwright`、`PIL`；未装 `qrcode`）/ Edge headless / Godot `v4.7.2.stable.official.ed1daf0bf`
- **范围边界**：只修 P0/P1 bug 与一致性硬伤；不新增功能、不重做视觉、不重新打包发布包、不重编码或替换 `.mp4` 成片、不 `git push`、不打 tag；不提交 `builds/`、`data/copy_overrides/`、`*.mp4`、`.godot/`。测试结束后已清理自建进程与 `data/copy_overrides/`，并将 Godot 用户目录 `learning_records` 还原至基线 **579 个文件**。

---

## 一、P0 逐项修复明细

### P0-1｜双版本串线与内容接入（Web 控制台 / 学生端 / Godot 双版本）

#### 1. 现象与复现步骤
1. **服务侧 `?edition=` 预览串版**：启动 `node tools/teacher/server.js --edition lecture --port 8819` 后访问 `/?edition=maoxuan`，HTML 虽设置 `data-edition="maoxuan"`，但 `/api/data?edition=maoxuan` 仍返回 `edition: "lecture"` 与 `lectures: []`；`/api/st/data?edition=maoxuan` 返回 `edition: "lecture"` 且无讲读字段；`/api/copy` 仅写入单一全局 `copyOverrides`，导致预览或切版时文案编辑互相覆盖。
2. **毛选版界面残留讲座版主线**：启动 `--edition maoxuan` 后，教师端左栏章节列表仍显示讲座版节点标题（如 `1. 遵义会议`）、事件卡仍显示讲座版 `evQuestion`（`本阶段问题：一场会议，为什么能改变一支军队的行军方式？`）；文案编辑弹窗把讲座版 `question` 排在前面且编辑讲读文案不计入阶段已编辑标记；学生端 `/s` 讲座版顶栏副标题仍显示旧字样 `学生端 · 1935`。
3. **Godot 端 `Edition.data_subdir()` 未实际接入**：`scripts/core/edition.gd` 仅返回目录名字符串，仓库缺失 `data/editions/lecture/`，Godot 未读取 `data/editions/maoxuan/lectures.json`；且 `research_room.gd:_visual_test_mode()` 把 `--edition=maoxuan` 误判为视觉测试模式，导致双版本启动时错误跳过 `StartPanel`。

#### 2. 根因（文件 + 行号/函数）
- `tools/teacher/server.js`：原 `copyOverrides` 为单一全局对象，未按 `lecture` / `maoxuan` 分文件持久化；`/api/data`、`/api/st/data`、`/api/st/status`、`/api/st/lecture`、`/api/st/goto`、`/api/st/overview`、`/api/student`、`/api/copy*`、`/api/lecture/*` 仅读取进程启动常量 `EDITION`，忽略请求 `?edition=` 或请求体 `edition`。
- `tools/teacher/index.html`：`api(u)` 未透传 `?edition=`；`revealLecture()` 直接调用 `fetch("/api/lecture/reveal")` 未走 `api()`（局域网带配对码场景会 403）；`renderChapterList()`、`updateUI()`、`buildCopyForm()` 未按 `EDITION === "maoxuan"` 切换主线与隐藏 `evQuestion` / 讲座版 `question`。
- `tools/teacher/student.html`：所有接口调用未透传 `?edition=`；顶栏副标题写死 `学生端 · 1935`。
- `scripts/core/edition.gd`（全文件）：缺少 `data_path()`、`nodes_path()`、`lectures_path()`、`load_lectures()`、`lecture_for_node()` 及 `--edition <val>` 空格形式解析。
- `scripts/data/geo_data.gd`（`_load_all()`）：硬编码读取 `res://data/experience/timeline_nodes.json`，未载入 `lectures.json`。
- `scripts/experience/research_room.gd`（`_ready()` L74、`_load_nodes()` L282、`_visual_test_mode()` L696、`_build_ui()`、`_update_objective()`）：硬编码窗口标题与节点路径；`_visual_test_mode()` 未放行 `--edition` / `--host-name`。
- `scripts/experience/hub.gd`、`start_panel.gd`、`course_panel.gd`、`stage_task_panel.gd`、`xr_course_board.gd`、`experience_hub.gd`、`gouba_meeting_entry.gd`：未按 `Edition.is_maoxuan()` 切换配色、入口文案、七讲目录与讲读卡内容。

#### 3. 修改内容
- **新增** `data/editions/lecture/timeline_nodes.json`（含 `edition: "lecture"`、`edition_label: "正常讲座版"` 元数据，与基线 7 阶段一致）。
- **`tools/teacher/server.js`**：
  - 引入 `resolveEdition(u, body)`、`nodesForEdition(ed)` 与双版本独立覆盖表 `copyOverridesByEd.lecture` / `copyOverridesByEd.maoxuan`（分别读写 `data/copy_overrides/lecture.json`、`maoxuan.json`，毛选讲读独立读写 `maoxuan_lectures.json`）。
  - 讲座版从 `data/editions/lecture/timeline_nodes.json` 加载（回退 `data/experience/timeline_nodes.json`），毛选版节点从公共基线加载、七讲原文从 `data/editions/maoxuan/lectures.json` 加载；所有网页 API 统一按 `resolveEdition()` 隔离返回，不删除任何旧字段。
- **`tools/teacher/index.html` & `tools/teacher/student.html`**：
  - `api(u)` / `stApi(u)` 透传 `?edition=`；`revealLecture()` 改走 `api("/api/lecture/reveal")`；修正讲座版学生端副标题为 `学生端 · 正常讲座版`。
  - 毛选版教师端左栏展示 `第X讲 · <short>`，隐藏并清空讲座版 `#evQuestion`；文案编辑弹窗置顶毛选讲读字段、隐藏讲座版 `question`，`isStageEdited()` 同时统计 `copyEdited` 与 `lectureEdited`。
- **Godot 端双版本真实接入**：
  - `scripts/core/edition.gd`：实现 `data_path()`、`nodes_path()`（优先读 `data/editions/<subdir>/timeline_nodes.json`，缺失直接回退公共基线 `res://data/experience/timeline_nodes.json`，绝不跨读另一版本目录）、`lectures_path()`、`load_lectures()`、`lecture_for_node()`、`window_title()`，支持 `--edition=X` 与 `--edition X`。
  - `scripts/data/geo_data.gd`：接入 `Edition.nodes_path()` 与 `Edition.load_lectures()`，提供 `lecture(nid)` 与 `display_title(nid)`。
  - `scripts/experience/hub.gd`、`start_panel.gd`、`research_room.gd`、`course_panel.gd`、`stage_task_panel.gd`、`xr_course_board.gd`、`experience_hub.gd`、`gouba_meeting_entry.gd`：按 `Edition.is_maoxuan()` 切换宣纸+朱砂 / 档案纸+黄铜主题、窗口标题、入口卡、HUD 按钮（`七讲目录（Tab）` / `本讲讲读卡（K）`）、七讲目录正文（今日读本/原文节选/读思题/批注任务/揭示后讲读要点）与任务卡；修复 `_visual_test_mode()` 放行 `--edition` / `--host-name`。
- **明确边界（Web 端 vs Godot 端）**：
  - Godot `--edition=lecture` 与 `--edition=maoxuan` 已接入真实双版本数据、主题、窗口标题、统一入口、开场面板、HUD、课程/七讲目录、阶段/讲读任务卡与 XR 课程板，两版互不串版。
  - **仅在网页端（`tools/teacher/server.js` + `index.html` + `student.html`）承载的能力**：多学生课堂批注实时汇总与关键词标黄、教师一键“揭示/收回讲读要点”广播、在线文案编辑器（`/api/copy`、`/api/lecture/copy`）的实时保存与恢复。Godot 桌面学生主机通过 WebSocket 同步课堂阶段/地图/会议状态并在本机记录个人学习日志，不承担多学生批注墙和教师文案在线编辑功能。

#### 4. 验证命令与实测结果
- `node scratch/verify_server_extended.js`：`Lecture server /api/data`、`?edition=maoxuan`、`/api/st/data?edition=maoxuan`、`/api/copy?edition=maoxuan` 隔离保存与恢复全部 PASS。
- `python -u scratch/verify_playwright.py`：`lecture` / `maoxuan` 与 `/?edition=maoxuan` 跨版预览 37/37 PASS。
- Godot 无头启动日志：`--edition=lecture` 加载 `nodes=res://data/editions/lecture/timeline_nodes.json lectures=0`；`--edition=maoxuan` 加载 `nodes=res://data/experience/timeline_nodes.json lectures=7`；`--hubtest`、`--coursecheck`、`--spacecheck`、`--historycheck`、`--xrboardcheck`、`--studycheck` 双版本全部 PASS。

#### 5. 是否需要主助手在打包阶段再处理
- **需要**：打包脚本需将新增的 `data/editions/lecture/timeline_nodes.json`、`data/editions/maoxuan/lectures.json` 纳入 `Teacher/` 与 PCK/发布包；`tools/export_windows.ps1` 目前尚未同步这些文件（详见文末打包清单）。

---

### P0-2｜课堂状态同步、门禁回归与苟坝 7/7 导出

#### 1. 现象与复现步骤
1. **教师端被 `gate`/`student` 派生消息卡住（假 dirty）**：教师端 `index.html` 原先使用 `sameState(preview, serverState)` 判定草稿是否修改，但收到 `gate`/`student` 消息后 `preview = mapAccess(preview)` 改写了 `preview.stage_revealed` 等派生字段，而 `serverState` 未变，导致页面误判“有未发布草稿”并忽略后续 `state` 广播；另外 `sameState()` 漏比 `revealed_lectures`。
2. **毛选版学生提交批注后教师端讲读台不即时刷新**：学生提交 `/api/st/lecture` 后服务端广播 `gate`，但 `index.html` 收到 `gate` 未触发 `refreshEntry()`，需苦等 6 秒轮询才能看到批注。
3. **Godot 主机断线重连重复计数**：同一主机 `PC-DUP` 在旧 TCP 连接尚未超时断开时发起新 WS `hello`，`server.js` 未替换旧连接导致 `hostList` 出现两条重复记录，进而干扰门禁计数。
4. **苟坝会议判断/揭示漏计入 `LearningRecord` 与导出 7/7**：
   - `scripts/experience/gouba_meeting_entry.gd` 进入时未调用 `LearningRecord.activate_session()`，从统一入口直进苟坝会议时 `gouba_judgment`/`gouba_reveal` 可能被静默丢弃。
   - `scripts/experience/course_panel.gd` 的 `mark_meeting_judgment()` / `mark_meeting_reveal()` 仅修改内存字典 `answered`/`revealed`（界面显示完成），未补写 `LearningRecord` 事件与 `stage_step`；`research_room.gd` 收到会议信号后未立即 `_report_status(true)`。

#### 2. 根因（文件 + 行号/函数）
- `tools/teacher/index.html`：`sameState()`、`ws.onmessage`（L2758–L2781）、用户操作事件处理器缺少显式 `userDraftDirty` 标记；`gate`/`student` 分支未调用 `refreshEntry()`。
- `tools/teacher/server.js`：WS `hello` 处理器在同 `name + ip` 重连时未清理并销毁旧 socket；`teachingState()` / `/api/lecture/reveal` 派生与 `revision` 递增。
- `scripts/experience/gouba_meeting_entry.gd`（`_ready()`）：缺少 `LearningRecord.activate_session()`。
- `scripts/experience/course_panel.gd`（`mark_meeting_judgment()`、`mark_meeting_reveal()`）与 `scripts/experience/research_room.gd`（`_on_meeting_judgment()`、`_on_meeting_reveal()`、`_on_learning_event()`）：未确保写入 `LearningRecord` 事件与 `stage_step`，且未在判断/揭示瞬间主动上送教师端状态。

#### 3. 修改内容
- **`tools/teacher/index.html`**：引入显式 `userDraftDirty` 标志（仅由教师主动点击章节/焦点/图层/时间轴/桌面模式置 `true`，发布与收到同步后清 `false`）；`sameState()` 补齐 `revealed_lectures` 比对；WS `gate`/`student` 消息只更新派生状态不置脏并立即调用 `refreshEntry()`；重连时自动刷新课堂入口与主机列表。
- **`tools/teacher/server.js`**：WS 收到主机 `hello` 时，对相同 `name` + `ip` 的旧 socket 立即注销并销毁，同时广播最新 `hosts` 与 `gate`；保留 75 秒心跳超时断线（每 25 秒 ping）。
- **`scripts/experience/gouba_meeting_entry.gd`**：`_ready()` 调用 `LearningRecord.activate_session()`。
- **`scripts/experience/course_panel.gd`**：`mark_meeting_judgment()` / `mark_meeting_reveal()` 在 `LearningRecord` 缺失对应事件时补写 `gouba_judgment` / `gouba_reveal` 及 `log_stage_step("N4_gouba", "answer"/"reveal")`，避免重复写入。
- **`scripts/experience/research_room.gd`**：`_on_meeting_judgment()`、`_on_meeting_reveal()`、`_on_learning_event()` 补齐 `stage_step` 记录并在状态变化时立即调用 `_report_status(true)`。
- **`scripts/records/learning_record.gd`**：`course_order()` 按 `Edition.nodes_path()` 读取，`export_learning_result()` 在 `course_summary` 中追加 `edition` 字段（兼容保留所有旧字段）。

#### 4. 验证命令与实测结果
- `node E:\ZCODE\work\_audit_scripts\teacher_server_test.js tools/teacher/server.js 8799`：**32/32 PASS，0 failures**（含 T4/T9/T11/T12/T14/T17 门禁汇总与重连）。
- `node scratch/verify_server_extended.js`：重复主机 `PC-A` 重连去重为 2 台、2 台纯 Godot 主机揭示后发布 N5/N6/N7 全部 200 且 `revision` 单调递增（`4->6->7->8`）、晚加入 WS 立即拿到 N7 最新帧、`/api/lecture/reveal` 递增 `revision` 并广播，全部 PASS。
- `python -u scratch/verify_playwright.py`：学生提交判断→揭示历史后来→教师发布 N5→学生即时跟随→刷新页面仍停留在 N5；毛选版学生提交批注→教师讲读台即时呈现并标黄→教师揭示→学生即刻可见要点，全部 PASS。
- Godot `--coursecheck --edition=maoxuan` 导出 `teaching_result_latest.json`：`COURSECHECK_EXPORT summary= maoxuan 4 4 4 N4= True True meeting`；7 阶段闭环脚本 `scratch/verify_7of7.gd`：`GOUBA_7OF7_PASS`（`answered=7, revealed=7, completed_stages=7, completed=true, n4={answered:true, revealed:true, source:"meeting"}`）。

#### 5. 是否需要主助手在打包阶段再处理
- **否**（随代码构建即可生效）。

---

### P0-3｜教师端服务稳定性、鉴权与启动参数

#### 1. 现象与复现步骤
1. **CLI 等号参数与非法参数崩溃**：基线执行 `node tools/teacher/server.js --edition=maoxuan --port=8819` 时两个参数被静默忽略（落回 `lecture` / `8765`）；执行 `--port abc` 抛出未捕获 `RangeError [ERR_SOCKET_BAD_PORT]`；执行 `--edition bad` 静默按 `lecture` 启动。
2. **仓库缺失 `Start-Host.cmd` 与 `tools/teacher/make_qr.py`**：导致无法通过统一入口测试 `--edition` / `--lan` / `--port` 参数，且服务窗口无法区分“缺 `make_qr.py`”与“未装 `qrcode`”；若目录残留旧 `student-qr.png`，启动时未先清理。
3. **批处理编码换行隐患**：`tools/teacher/启动教师控制台.bat` 打开浏览器写死 `8765`；新建 `Start-Host.cmd` 初始 LF 换行在 Windows `cmd.exe` 下触发 `goto` 偏移解析错误（已通过实测发现并转为 CRLF 修复）。
4. **Windows `0.0.0.0` / `127.0.0.1` 端口占用意外**：`server.listen(PORT, host)` 未设 `exclusive: true`。

#### 2. 根因（文件 + 行号/函数）
- `tools/teacher/server.js`：CLI 参数解析仅匹配 `--flag value`，无合法性校验与未知参数拦截；`refreshQr()` 未在启动首步 `unlinkSync(P_QR)`；`server.listen` 未传 `exclusive: true`。
- 仓库根目录缺失 `Start-Host.cmd`；`tools/teacher/` 缺失 `make_qr.py`；`tools/teacher/启动教师控制台.bat` 硬编码端口 `8765`。

#### 3. 修改内容
- **`tools/teacher/server.js`**：
  - 严格 CLI 解析：同时支持 `--edition lecture|maoxuan`、`--edition=...`、`--port`、`--port=`、`--lan`、`--token`、`--token=`、`--help`；端口号（1–65535）、版本值与未知参数均输出明确中文错误并以退出码 `2` 退出。
  - `server.listen({ port: PORT, host: LAN ? "0.0.0.0" : "127.0.0.1", exclusive: true })`，`EADDRINUSE` 打印明确中文提示并非零退出（exit 1）。
  - 畸形请求行、`null` 与非 JSON 请求体受外层 `try/catch` + `parseJsonBody` 保护，服务不崩溃。
  - `refreshQr()` 启动即先删除残留 `student-qr.png`，仅本次调用 `make_qr.py` 成功后才置 `qrReady = true`，否则 `/student-qr.png` 返回 `404`；配对码 `TOKEN` 每次重启重新生成 12 字节随机值，非回环无码/错码访问 `/ws`、`/api/pairing`、`/api/data` 等管理接口全部返回 `403`。
  - 新增 `/favicon.ico` 返回 `204`（消除教师端控制台 404 报错）。
- **新增 `tools/teacher/make_qr.py`**：生成指向学生页的二维码；缺少 `qrcode` 依赖时主动删除旧图并以退出码 `2` 退出。
- **新增 `Start-Host.cmd`**（CRLF 换行）：支持 `--edition`、`--port`、`--lan`、`--server`、`--host`、`--teacher-host`、`--teacher-token`、`--host-name`、`--dry-run`、`--help` 及旧位置参数，参数错误给出中文提示并退出码 `2`。
- **更新 `tools/teacher/启动教师控制台.bat`**（CRLF 换行）：解析 `--port` / `--port=` 透传并打开对应端口浏览器。

#### 4. 验证命令与实测结果
- `node --check tools/teacher/server.js`：退出码 0（语法通过）。
- `teacher_server_test.js`：T5/T6/T6b/T6c/T7（畸形请求行/null/数组/坏 JSON）、T15/T15b（非回环 403）、T16（无旧二维码泄露）、T18（`EADDRINUSE` 退出 1 + 中文提示）全部 PASS。
- `verify_server_extended.js`：34/34 PASS（含非回环 LAN IP 对 `/ws`、`/api/pairing`、`/api/data` 无码/错码均 403、正确码 200/101；重启前后配对码变化 `2cqCGF8wspzfB_7V -> Eus91AuJzYv7cijP`；`Start-Host.cmd` 讲座版/毛选版/`--lan`/`--port`/非法参数全部通过）。

#### 5. 是否需要主助手在打包阶段再处理
- **需要**：发布包中应打包同步后的 `Start-Host.cmd` 与 `tools/teacher/make_qr.py`（替代旧 `Start-Teacher.cmd`）。另外本机教师 Python 环境未安装 `qrcode` 包，如课堂需扫码图，需在打包说明或教师机 Python 环境中补装 `qrcode` + `pillow`。

---

### P0-4｜地图与三处显示一致（教师/学生网页、Godot 桌 A、Godot 桌 B、VR 演示）

#### 1. 现象与复现步骤
1. **学生网页端三维地形仍显旧棕色晕渲且无省界**：检查 `assets/terrain/shanhe_terrain.glb` 内嵌纹理 RGB 均值 `(144.7, 139.1, 107.0)` 与旧 `global_relief.jpg` 完全一致；`student.html` WebGL 片段着色器直接采样该棕色贴图，且 3D 模式不画省界线与省名水印。
2. **学生端与桌 B 按阶段隐藏路线，且二渡路线 `C2` 缺失**：`data/prototype/campaign_routes_1935.json` 中 `C2`（二渡赤水）的顶层 `points` 为 `[]`，全部 42 个坐标点存放在 `segments[0..1].points`；但 `server.js:buildStudentPayload()` 按 `cutoff` 过滤路线并剥离了 `segments`，导致学生端 N1 路由数为 0、N7 也画不出 C2。`terrain_viewer.gd:_rebuild_military()` 在 N1–N5 隐藏主纵队路线、N6 只留最新一条。
3. **桌 A 预演模式仍画旧棕色底图 & 压盖隐患**：`field_map_painter.gd:_draw_legacy()`（四渡预演）仍调用 `_draw_relief(mr)` 绘制旧棕色晕渲；`_draw_plan()` 未在绘制省名/地名前将左下角图例、右上角指北针、右下角比例尺、会议小房子与左上关注标签加入 `_placed` 避让表；教师端 `index.html` 缺少会议小房子符号、画布内图例与防压盖占位，指北针与右上提示条偏近。
4. **真 XR 课程板开合未保留上次阶段**：`research_room.gd:_toggle_xr_board()` 打开课程板时无条件用 `course_panel.current_id` 覆盖 `xr_board.current_id`（VR 演示模式 `xr_room_fallback.gd:_demo_toggle_board()` 已保留）。

#### 2. 根因（文件 + 行号/函数）
- `tools/teacher/student.html`：WebGL fragment shader（采样 `uTex` 旧棕色贴图）；`drawOverlay()` 缺失 `drawProvinces3D()` 与省名水印；`drawRoutes3D()` / `drawFlat()` 仅读 `r.points` 未读 `r.segments`。
- `tools/teacher/server.js`（`buildStudentPayload()`）：对 `routes` 做 `order <= cutoff` 截断且未下发 `segments`。
- `tools/teacher/index.html`：残留 `drawRelief` 死代码；`drawCampaign()` 按 `cutoff` 过滤且仅读 `r.points`；缺少 `drawHouse()` 与左下角图例，未在 `labelBoxes` 预留图例/指北针/小房子/省名占位。
- `scripts/map/field_map_painter.gd`（`_draw_plan()` L419、`_draw_plan_province_labels()` L556、`_draw_legacy()` L903）：未先预留图例/指北针/比例尺/会议小房子占位；预演态仍调用 `_draw_relief(mr)`。
- `scripts/terrain/terrain_viewer.gd`（`_rebuild_military()` L869）与 `scripts/terrain/terrain_field.gd`（`build_water_mesh()` L302）：桌 B 按章节与 `layers` 隐藏路线；河道折线出界再入界未分段。
- `scripts/experience/research_room.gd`（`_toggle_xr_board()` L679）：真 XR 打开课程板时强制重置 `current_id`。

#### 3. 修改内容
- **统一三处数据源与样式**：
  - 教师端网页、学生端网页、Godot 桌 A、Godot 桌 B 共用 `data/prototype/provinces_plan.json`（四川/重庆/贵州/云南）与 `data/terrain_real/chishui_river_layer.json`（802 点完整干流）。
  - **`tools/teacher/student.html`**：WebGL 片段着色器替换为与 Godot 桌 B（`terrain_overlay.gdshader`）同家族的象牙白模着色器（多向光照 + 坡度压暗 + 高程层次 + 细等高线），彻底去除旧棕色贴图渲染；新增 3D 贴地省界 `drawProvinces3D()`、裁剪在模型范围 `[0.08..0.92, 0.12..0.88]` 内的省名水印（参与 `placeLabels` 避让）、会议小房子 `drawHouse()`（遵义/苟坝/扎西），以及 3D/2D 均常显全部 4 条路线（遍历 `segments`，含 C2 两段 42 点）。
  - **`tools/teacher/server.js`**：`buildStudentPayload()` 所有章节常下发全部 4 条路线及完整 `segments`。
  - **`tools/teacher/index.html`**：移除旧 `drawRelief` 代码；所有章节常显全部 4 条路线（遍历 `segments`）；补齐会议小房子 `drawHouse()`、左下角图例，调整指北针位置避开右上提示条，并把图例/指北针/小房子/省名全部纳入 `labelBoxes` 防压盖。
  - **`scripts/map/field_map_painter.gd`**：`_draw_plan()` 新增 `_reserve_plan_chrome(mr)` 提前占位图例、指北针、比例尺、关注标签与会议小房子；省名水印新增多偏移避让；`_draw_legacy()`（四渡预演）移除 `_draw_relief(mr)` 改为白底 + `_draw_plan_province_lines(mr)`。
  - **`scripts/terrain/terrain_viewer.gd` & `terrain_field.gd`**：桌 B `_rebuild_military()` 改为所有章节常显全部 4 条红军路线（`C1–C4` 全分段）与敌军示意线，经 `_clip_polyline` 裁剪并沿 DEM 精确三角面贴地绘制；`build_water_mesh()` 对越界河道分连续段绘制；桌 B 省界已为贴地虚线、省名水印裁剪在 `[0.08..0.92, 0.12..0.88]` 模型内。
  - **`scripts/experience/research_room.gd`**：`_toggle_xr_board()` 保留上次 `current_id`（仅为空时回退 `course_panel.current_id`），与 `xr_room_fallback.gd` Tab/K 开合一致；核对 `xr_course_board.gd`（768px ≤ 1064px、619px ≤ 700px）与 `xr_map_reader`（741px ≤ 780px）在 FOV 68° 视野下按钮完整可见、射线可点。

#### 4. 验证命令与实测结果
- `verify_server_extended.js`：教师 `/api/data` 含 802 点河道与 4 省；学生 `/api/st/data` 在 N1 返回全部 4 条路线且 `C2` 含 42 点。
- Godot `--routetest`、`--v17check`、`--xrboardcheck`（双版本）、`--hubroute=vr`（`[VRWHOLE] mode=demo headless_fallback=true board=true`）全部 PASS。
- **未在本次无头环境中实测的视觉项**：真窗口渲染的桌 A / 桌 B / VR 演示模式人眼视觉截图复核与真 OpenXR 头显视角（受规则 2 限制未做虚拟显示器接管，见文末汇总表）。

#### 5. 是否需要主助手在打包阶段再处理
- **需要**：确认打包清单包含 `data/prototype/provinces_plan.json` 与 `assets/terrain/shanhe_terrain.glb`；主助手打包后建议在真窗口下抽查桌 A、桌 B、学生 `/s`、VR 演示视野各 1 张实机截图以做终审视觉确认。

---

### P0-5｜双版本页面与文案运行质量

#### 1. 现象与复现步骤
1. **教师端每次打开报 1 个 Console 404**：缺失 `/favicon.ico`（基线 Playwright 复现：`Failed to load resource: the server responded with a status of 404`）。
2. **双点号拼接**：教师端 `#footInfo` 在事件模式下出现 `"视野 70 km ·  · 底图为简易示意地图..."`。
3. **内部口径与旧文案残留**：
   - `index.html` 学生状态与主机列表显示内部节点 ID `（N1_zunyi）`。
   - `anniversary.html` 顶部链接写 `返回战役地图（N1–N7）`。
   - `student.html` L988 残留禁用词 `同桌`（`和同桌对照：...`）。
   - `xr_room_fallback.gd` L391 提示语残留内部代号 `N4`。
   - `gouba_dialogue.gd` L589 按钮仍写 `看后来的记载`（且未接入 `_reveal`），L1164 提示写 `也可先看后来的记载`，L1445 `_beats_for_viewpoint()` 露出内部编号 `B1..B9`。
   - `gouba_vr_meeting.gd`、`experience_hub.gd`、`result_board.gd` 残留 `揭示 3/11 之后` / `主动揭示 3/11 之后`。

#### 2. 根因（文件 + 行号/函数）
- `tools/teacher/server.js` 未处理 `/favicon.ico`；`index.html`、`anniversary.html` 未设 `<link rel="icon" href="data:,">`。
- `tools/teacher/index.html`：`render()` `#footInfo` 拼接空段；`updateStudent()` / `hostStatusText()` 拼接 `ch.id`。
- `tools/teacher/student.html`（L988）、`tools/teacher/anniversary.html`（L49）、`scripts/xr/xr_room_fallback.gd`（L391）、`scripts/prototype/gouba_dialogue.gd`（L589/L1164/L1445/L1584）、`scripts/experience/gouba_vr_meeting.gd`（L768/L867/L1029/L1326/L1497/L1509）、`scripts/experience/experience_hub.gd`（L260）、`scripts/room/result_board.gd`（L93）。

#### 3. 修改内容
- 添加 `/favicon.ico` -> `204` 与 `<link rel="icon" href="data:,">`。
- 修复 `#footInfo` 过滤空项拼接，消除 `·  ·`。
- 清除所有用户可见内部 ID（`N1_zunyi`、`N1–N7`、`N4`、`B1..B9`）与禁用词 `同桌`（改为 `先对照核实：...`）。
- 全工程统一揭示按钮与提示为 **“揭示历史后来”**（并将 `gouba_dialogue.gd` 揭示按钮正确接到 `_reveal`）。

#### 4. 验证命令与实测结果
- Playwright `verify_playwright.py`：两版教师端 `/`、学生端 `/s` 及跨版预览页 **JS 控制台报错 = 0、pageerror = 0、HTTP 4xx/5xx = 0**；页面可见文本扫描 `["同桌","N1_zunyi","B0","第1/4拍","原型","待验证","揭示 3/11","看后来的记载","·  ·"]` 全部 **0 命中**。
- Godot `--prototest`（24 项检查全部 `true`，`PROTOTEST_PASS`）与 `history_guard.gd`（30 checks, 0 failures，`HISTORYGUARD_PASS`）全部通过。

#### 5. 是否需要主助手在打包阶段再处理
- **否**（随代码构建生效）。

---

## 二、P1 核查与修复明细

### P1-1｜PPT 源文件 8 张任务页时长硬伤修复

#### 1. 现象与复现步骤
- 检查 `D:\折叠的山河\赤水重制\交付\四渡赤水-课堂重做版.pptx`（共 33 页：正片 32 页 + 附录 1 页），对照 20261224 口播脚本 `D:\折叠的山河\赤水重制\交付\四渡赤水-正常讲座版-课堂实录口播脚本-20261224.md`（8 段 VR 演示每段 2 分钟），发现 8 张任务页底部时长标签及对应备注均残留旧时长：
  - **P6**（课堂任务 01）：底部 `4 分钟`、备注 `用时：4 分钟`
  - **P11**（课堂任务 02）：底部 `3 分钟`、备注 `用时：3 分钟` / `系统操作 2:45`
  - **P14**（课堂任务 03）：底部 `3 分钟`、备注 `用时：3 分钟` / `系统操作 2:45`
  - **P19**（课堂任务 04）：底部 `6 分钟`、备注 `用时：6 分钟` / `系统操作 4:00`
  - **P22**（课堂任务 05）：底部 `3 分钟`、备注 `用时：3 分钟` / `系统操作 2:45`
  - **P24**（课堂任务 06）：底部 `3 分钟`、备注 `用时：3 分钟` / `系统操作 2:45`
  - **P27**（课堂任务 07）：底部 `3 分钟`、备注 `用时：3 分钟` / `系统操作 2:45`
  - **P31**（复盘任务 08）：底部 `3 分钟`、备注 `用时：3 分钟` / `系统操作 1:00`
- 同时对全部 33 页正文与备注扫描历史红线词、错别字与标点硬伤：除上述时长问题外，未发现违规历史表述或标点硬伤（P7 备注中的 `“毛泽东指挥全军”这个说法，在这时还没有出现` 为刻意纠正误解的正向说明，予以保留）。

#### 2. 根因（文件 + 位置）
- `D:\折叠的山河\赤水重制\交付\四渡赤水-课堂重做版.pptx`：P6/P11/P14/P19/P22/P24/P27 的 `shape[16]`、P31 的 `shape[19]` 及对应 `notes_slide` 未随 20261224 实录成片（每段 VR 演示 2 分钟）同步更新。

#### 3. 修改内容
- 使用 `python-pptx` 按 `run` 原位替换（完全保留原字体、字号、配色、对齐与版式，未重做视觉，未触碰任何 `.mp4` 成片）：
  - **改动的 PPT 源文件**：`D:\折叠的山河\赤水重制\交付\四渡赤水-课堂重做版.pptx`
  - **改动且需主助手重渲染的 8 个页面**：**P6、P11、P14、P19、P22、P24、P27、P31**（8 页底部标签全部统一为 `2 分钟`，对应演讲者备注统一为 `用时：2 分钟` 与 `系统操作 2:00`）。

#### 4. 验证命令与实测结果
- 执行 `python scratch/fix_pptx.py` 二次读回校验：8 页 `badges=['2 分钟']`、备注全为 `系统操作 2:00` 与 `用时：2 分钟`，输出 `PPTX_VERIFY_PASS`。

#### 5. 是否需要主助手在打包阶段再处理
- **需要**：本次仅修正 `.pptx` 源文件，未重渲染 PPT 导出图与 `.mp4` 课堂成片；请主助手在后续视频/课件收口阶段对 **P6、P11、P14、P19、P22、P24、P27、P31** 共 8 页重新导出画面并按需合成。

---

### P1-2｜仓库文档与入口说明一致性

#### 1. 现象与复现步骤
- `README.md` 未列出 `Start-Host.cmd`、`data/editions/lecture/timeline_nodes.json`、`data/editions/maoxuan/lectures.json`、`tools/teacher/make_qr.py` 与 `--hubtest`/`--hubroute`，且未写清 Godot vs 网页双版本承载边界。
- `docs/Spatial-Atlas.md` 仍写旧入口 `Windows/Shanhe.exe`、`Teacher/Start-Teacher.cmd`、`揭示后来的记载`、`三维只在 N6/N7 绘主纵队路线`。
- `docs/启动与构建方法.md` 仍保留失效的旧目录路径 `E:\ZCODE\work\FOLDED-SHANHE-VR`，未包含双版本参数、`Start-Host.cmd` 与 `--hubtest`/`--hubroute`。
- `docs/RELEASE_NOTES.md` 为 2026-12-08-r9 历史归档记录，顶部缺少指向当前文档的提示。

#### 2. 修改内容
- 更新 `README.md`、`docs/Spatial-Atlas.md`、`docs/启动与构建方法.md`，对齐当前双版本启动参数、`Start-Host.cmd`、`make_qr.py`、白底省界图/白模地形/全路线常显、`揭示历史后来` 及自动化检查命令；在 `docs/RELEASE_NOTES.md` 顶部补充历史归档指向说明（不篡改 2026-12-08 历史正文）。

#### 3. 是否需要主助手在打包阶段再处理
- **需要**：发布包中的 `使用说明.md`（由 `docs/Spatial-Atlas.md` 复制）与 `RELEASE_INFO.json`（更新 `source_head` 至最新 commit hash）需在正式打包时重新生成；另外 `tools/export_windows.ps1` 仍为旧清单（缺少 `student.html`、`anniversary.html`、`make_qr.py`、`provinces_plan.json`、`data/editions/*`、`assets/terrain/shanhe_terrain.glb`、`tools/teacher/guide/*`、`Start-Host.cmd`），主助手打包前请按新清单同步打包脚本。

---

## 三、实测结果汇总（原始输出摘录）

### 1. Node 语法检查
```text
$ node --check tools/teacher/server.js
(exit code 0, 无任何语法报错)
```

### 2. 教师端服务回归（现有脚本 + 扩展校验）
- **现有回归脚本**：`node E:\ZCODE\work\_audit_scripts\teacher_server_test.js tools/teacher/server.js 8799`
  - 结果：**通过 32 / 32，失败 0**（`TEACHER_SERVER_TEST PASS checks=32 failures=0`）
  - 覆盖：T0–T18 全部项（服务启动、`/s`、门禁 409、畸形请求行/null/数组/坏 JSON、未解锁防泄题、多主机登记与揭示汇总、浏览器学生提交门槛、非回环无码 302/403、不发残留旧二维码、断开清表、端口占用 `EADDRINUSE` 退出码 1 与中文提示）。
- **扩展服务与 `Start-Host.cmd` 回归**：`node scratch/verify_server_extended.js`
  - 结果：**通过 34 / 34，失败 0**（`EXTENDED_SERVER_SUMMARY pass=34 fail=0`）
  - 覆盖：非法 `--port`/`--edition`/未知参数退出码 2 + 中文提示、`Start-Host.cmd` 双版本/`--lan`/`--port`/`--host`/非法参数、等号参数 `--edition=maoxuan --port=8819`、`EADDRINUSE`、非回环 LAN IP 对 `/ws`、`/api/pairing`、`/api/data` 无码/错码 403、重启配对码轮换、`?edition=maoxuan` 数据与文案编辑隔离、802 点河道与 4 省、N1 返回 4 路线且 C2 含 42 点、重连主机去重、纯 Godot 多主机 N5–N7 连续发布 200（`revision` 4→6→7→8）、晚加入最新帧、`/api/lecture/reveal` 广播。

### 3. 双版本教师端 / 学生端浏览器 Smoke（Playwright + Edge Headless）
- 命令：`python -u scratch/verify_playwright.py`
- 结果：**通过 37 / 37，失败 0**（`PLAYWRIGHT_SMOKE_SUMMARY pass=37 fail=0`）
  - **正常讲座版**（`http://127.0.0.1:8831/` 与 `/s`）：JS 报错 **0**、HTTP 4xx/5xx **0**、禁用/内部词 **0**；验证 N1 全 4 路线含 C2、教师发布 N4→学生提交苟坝判断→显示“历史后来”→教师发布 N5→学生跟随并刷新保留 N5、文案保存与恢复。
  - **毛选讲课版**（`http://127.0.0.1:8832/` 与 `/s`）：JS 报错 **0**、HTTP 4xx/5xx **0**、禁用/内部词 **0**；验证左栏显示 `第1讲`、隐藏讲座版 `evQuestion`、学生端主线为《改造我们的学习》读本与批注、提交批注后教师讲读台即时回收、教师点击“揭示讲读要点”后学生端立即可见要点、毛选文案编辑置顶讲读字段并隐藏讲座版 `question`、保存与恢复正常。
  - **跨版预览**（讲座服务下打开 `/?edition=maoxuan` 与 `/s?edition=maoxuan`）：JS 报错 **0**、HTTP 4xx/5xx **0**，加载真实毛选讲读内容不串版。

### 4. Godot 4.7.2 无头自检与双版本启动日志
| 检查项 | 命令（均在 `--headless --path .` 下） | 实测结果 | 退出码 / 未解释 ERROR / 泄漏 |
| --- | --- | --- | --- |
| 历史红线守卫 | `--script res://tools_src/history_guard.gd` | `HISTORYGUARD_PASS`（30 checks, 0 failures） | `0` / 0 / 0 |
| 主流程自动验收 | `-- --autotest` | `AUTOTEST_PASS`（A1–A14, B1–B12 全通过） | `0` / 0 / 0 |
| 统一入口（讲座版） | `res://scenes/experience/hub.tscn -- --hubtest --edition=lecture` | `[HUB] PASS：完整课程=true / 切片=true / 苟坝会议=true / 纪念稿=true / VR全作品=true` | `0` / 0 / 0 |
| 统一入口（毛选版） | `res://scenes/experience/hub.tscn -- --hubtest --edition=maoxuan` | `[HUB] PASS`（`lectures=7`） | `0` / 0 / 0 |
| 路由探针（5 入口） | `hub.tscn --quit-after 90 -- --hubroute=course\|slice\|meeting\|reader\|vr` | 5 条路由均正常进入对应场景（`vr` 输出 `[VRWHOLE] mode=demo headless_fallback=true board=true`） | `0` / 0 / 0 |
| 研究室双版本校验 | `-- --studycheck --edition=lecture\|maoxuan` | `STUDYCHECK_PASS`（双版本） | `0` / 0 / 0 |
| 课程闭环 + 导出校验 | `-- --coursecheck --edition=lecture\|maoxuan` | `COURSECHECK_PASS`（双版本；导出 N4 `answered=True, revealed=True, source=meeting`） | `0` / 0 / 0 |
| 7/7 完整导出校验 | `--script scratch/verify_7of7.gd` | `GOUBA_7OF7_PASS`（`answered=7, revealed=7, completed_stages=7, completed=true`） | `0` / 0 / 0 |
| 空间任务卡校验 | `-- --spacecheck --edition=lecture\|maoxuan` | `SPACECHECK_PASS`（双版本） | `0` / 0 / 0 |
| 历史门禁校验 | `-- --historycheck --edition=lecture\|maoxuan` | `HISTORYCHECK_PASS`（双版本） | `0` / 0 / 0 |
| 路线数据校验 | `-- --routetest` | `ROUTETEST_PASS`（C1 22 / C2 42 / C3 11 / C4 9，总 84 点） | `0` / 0 / 0 |
| 时间线口径校验 | `-- --timelinetest` | `TIMELINETEST_PASS` | `0` / 0 / 0 |
| XR 课程板校验 | `-- --xrboardcheck --edition=lecture\|maoxuan` | `XRBOARDCHECK_PASS`（双版本） | `0` / 0 / 0 |
| 苟坝会议对话校验 | `res://scenes/prototype/gouba_dialogue.tscn -- --prototest` | `PROTOTEST_PASS`（24/24） | `0` / 0 / 0 |
| V17 地理与流转校验 | `-- --v17check` / `-- --v17flow` | `V17CHECK_PASS` / `V17FLOW_PASS` | `0` / 0 / 0 |

**双版本无头启动日志摘录**：
```text
# 正常讲座版（--headless --path . --quit-after 60 -- --edition=lecture）
[HISTORY] HistoryData autoload ready
[HISTORY] 数据加载完成，审计问题数: 0
[EDITION] id=lecture maoxuan=false data_dir=lecture nodes=res://data/editions/lecture/timeline_nodes.json lectures=0
[GEO] 载入 13 地点 / 7 章节 / 0 讲读 / 12 行动 / 5 示意路线 / 1 河道段
[BOOT] 0/6 模式判定：桌面调试（OpenXR 接口存在=false，vr_requested=false）
[MAP] field rebuilt 355 ms bbox=[104.6, 26.8, 107.3, 29.0] grid=128x90
[TEACH] state chapter=N1_zunyi time=1935-01 focus=zunyi_site scope=event map=paper_2d scene=research_room teacher=false
(exit=0, 0 ERROR, 0 leak)

# 毛选讲课版（--headless --path . --quit-after 60 -- --edition=maoxuan）
[HISTORY] HistoryData autoload ready
[HISTORY] 数据加载完成，审计问题数: 0
[EDITION] id=maoxuan maoxuan=true data_dir=maoxuan nodes=res://data/experience/timeline_nodes.json lectures=7
[GEO] 载入 13 地点 / 7 章节 / 7 讲读 / 12 行动 / 5 示意路线 / 1 河道段
[BOOT] 0/6 模式判定：桌面调试（OpenXR 接口存在=false，vr_requested=false）
[MAP] field rebuilt 377 ms bbox=[104.6, 26.8, 107.3, 29.0] grid=128x90
[TEACH] state chapter=N1_zunyi time=1935-01 focus=zunyi_site scope=event map=paper_2d scene=research_room teacher=false
(exit=0, 0 ERROR, 0 leak)
```

### 5. 改动 PPT 与文档清单
- **仓库外 PPT 源文件**（未纳入本 git 仓库）：`D:\折叠的山河\赤水重制\交付\四渡赤水-课堂重做版.pptx`
  - **需主助手重新渲染页面**：**P6、P11、P14、P19、P22、P24、P27、P31**（共 8 页）
- **仓库内文档改动**：`README.md`、`docs/Spatial-Atlas.md`、`docs/启动与构建方法.md`、`docs/RELEASE_NOTES.md`、`docs/BUGFIX_REPORT_20261224.md`

---

## 四、总览汇总表

| 分类 | 项目 | 当前状态与实测依据 |
| --- | --- | --- |
| **已修 P0** | 双版本串线与内容接入（Web + Godot） | 已修复并通过 `verify_server_extended.js`（34/34）、`verify_playwright.py`（37/37）、Godot 双版本启动与 6 项双版本无头自检（0 报错）；Web 专属与 Godot 端边界已明文写清 |
| **已修 P0** | 课堂状态同步、门禁回归与苟坝 7/7 导出 | 已修复教师端假 dirty 锁死、毛选批注即时刷新、重复主机去重、苟坝学习记录与 7/7 导出；通过 `teacher_server_test.js`（32/32）、`verify_server_extended.js`、Playwright 闭环、`--coursecheck` 与 `verify_7of7.gd`（7/7） |
| **已修 P0** | 教师端服务稳定性、鉴权与启动参数 | 已修复 CLI 等号/非法参数校验、`EADDRINUSE` 退出与提示、`exclusive: true`、旧二维码防残留、新增 `Start-Host.cmd`（CRLF）与 `make_qr.py`；通过 `node --check`、`teacher_server_test.js`（32/32）与 `verify_server_extended.js`（34/34） |
| **已修 P0** | 地图三处显示一致（网页 / 桌 A / 桌 B / XR） | 学生 WebGL 改白模着色器+贴地省界+省名水印，三处共用 `provinces_plan.json` 与 802 点河道，所有章节常显全部 4 路线（含 C2 42 点），桌 A 预演去除旧棕色底图并预留防压盖占位，真 XR 课程板开合保留上次阶段；通过接口校验、Playwright 与 Godot `--routetest`/`--v17check`/`--xrboardcheck`/`--hubroute=vr` |
| **已修 P0** | 双版本页面与文案运行质量 | 消除 `/favicon.ico` 404、`#footInfo` 双点号、内部 ID（`N1_zunyi`/`N4`/`B1..B9`）与禁用词 `同桌`，全工程统一“揭示历史后来”；Playwright 两版 + 预览页 JS 报错 0、HTTP 4xx/5xx 0、违规词 0，Godot `--prototest` 24/24 PASS、`history_guard` 30/30 PASS |
| **已修 P1** | PPT 8 张任务页时长与仓库文档口径 | `四渡赤水-课堂重做版.pptx` P6/P11/P14/P19/P22/P24/P27/P31 全部改为 `2 分钟` 与 `系统操作 2:00`（`PPTX_VERIFY_PASS`）；同步 `README.md`、`docs/Spatial-Atlas.md`、`docs/启动与构建方法.md`、`docs/RELEASE_NOTES.md` |
| **未复现 / 未修（环境所限）** | 1. 物理 OpenXR 头显双眼立体渲染与手柄射线<br>2. 真多机 WiFi 教室 75 秒真实心跳断线与 30+ 终端并发压测<br>3. 带桌面窗口的 GUI 实机像素截图复核（`--vrdemotest` / 桌 A / 桌 B / 学生 3D 白模肉眼核对）<br>4. 教师机实机生成二维码 PNG（本机未装 `qrcode` Python 包） | 1. 本机无物理 OpenXR 头显，仅通过 `--xrboardcheck` 与 `--hubroute=vr` 无头回退验证逻辑<br>2. 本机单机验证了 75 秒超时配置与本地 LAN 403/多连接并发，未在真实教室 WiFi 实机压测<br>3. 遵守“禁止虚拟桌面/接管屏幕”规则，未弹 GUI 窗口截屏，仅验证着色器/网格/布局与无头逻辑<br>4. 已实测缺 `qrcode` 时正确删除旧图并返回 404 + 中文提示，未在已装 `qrcode` 环境生成真实 PNG |
| **剩余风险与人工待测（交主助手打包阶段）** | 1. PPT 改动 8 页需重新导出画面并与讲座成片同步<br>2. `tools/export_windows.ps1` 打包脚本尚未补全双版本新增文件列表<br>3. 发布包 `RELEASE_INFO.json` 的 `source_head` 与 `使用说明.md` 需按本分支最新 commit 重新打包<br>4. 真实浏览器鼠标手点 1 遍两版桌面窗口视觉抽查（地图防压盖、白模观感、VR 演示准星）<br>5. 公开参赛/上线前地图审图状态仍为 `unapproved`（保留原有诚实边界） | 1. 需重渲染页面：P6、P11、P14、P19、P22、P24、P27、P31（未动 `.mp4`）<br>2. 打包脚本需补齐 `Start-Host.cmd`、`启动-正常讲座版.cmd`、`启动-毛选讲课版.cmd`、`tools/teacher/student.html`、`anniversary.html`、`make_qr.py`、`tools/teacher/guide/*`、`data/prototype/provinces_plan.json`、`data/editions/lecture/timeline_nodes.json`、`data/editions/maoxuan/lectures.json`、`assets/terrain/shanhe_terrain.glb`<br>3. 正式出包时由主助手执行导出与 `RELEASE_INFO.json` 写入<br>4. 建议出包后在真实桌面窗口抽查桌 A/桌 B/网页 3D 白模与 VR 演示视野<br>5. 保持 `map_review.status = "unapproved"` 合规声明 |

---

## 五、追加人性化体验优化（9 项低风险课堂易用性增强）

在完成上述 P0/P1 修复（`4ae8b09`）基础上，按“不动已验收视觉与底层协议、提升现场讲课与学生作答顺畅度”原则，补做并实测通过以下 9 项优化：

1. **纯前端 ISO/IEC 18004 二维码 + 课堂入口大屏投屏**（`tools/teacher/index.html`）：内置 ECC-M（V1–V6）纯 JS 二维码绘制（已通过 GF(256) RS 伴随式=0、BCH 格式校验=0 数学验证），教师机未装 Python `qrcode` 也能直接出码；新增「放大投屏」按钮弹窗展示 300px 二维码与超大字号学生网址（`Esc` 关闭）。
2. **学生提交前实时字数与苟坝四要素提示灯**（`tools/teacher/student.html`、`scripts/prototype/gouba_dialogue.gd`、`scripts/experience/stage_task_panel.gd`）：网页端与 Godot 端实时显示字数计数与 `选立场 / 两条理由 / 写到时间 / 写到援军` 四项绿灯，提交前即可自查。
3. **学生选填姓名/小组 + 毛选批注放大投屏与关键词筛选**（`tools/teacher/student.html`、`tools/teacher/index.html`）：学生输入框上方新增选填姓名/小组（`localStorage` 本机记住）；教师端讲读台关键词支持点击筛选，点击任意批注弹出大字居中朗读卡（支持 `←/→` 翻条、`Esc` 关闭）。
4. **文案编辑器未保存修改离开提醒**（`tools/teacher/index.html`）：追踪表单编辑状态，有未保存改动时关闭弹窗或切换阶段弹出二次确认，防止误触丢稿。
5. **双版本零命令行一键双击脚本**（新增 `启动-正常讲座版.cmd`、`启动-毛选讲课版.cmd`，CRLF 编码）：双击自动生成当次随机配对码、开启 `--lan` 服务并在 2 秒后自动打开带码教师端浏览器（支持 `--port` 与 `--dry-run`）。
6. **学生端柔和跟随提示条**（`tools/teacher/student.html`）：学生回看旧阶段或正在输入草稿时，教师推进到下一阶段不再强行打断，改为顶部弹出「老师已推进到『…』· 点击同步」条；停留在当前段且无草稿时仍自动跟随。
7. **409 门禁直接点名待揭示主机**（`tools/teacher/server.js`、`tools/teacher/index.html`）：`gateInfo()` 新增 `pending_hosts` 并在 409 错误与教师端发布栏直接显示未揭示主机名（如 `待揭示主机：PC-A、PC-B`）。
8. **VR 演示视野 `R` 键一键回正**（`scripts/xr/xr_room_fallback.gd`）：无头显演示模式按 `R` 可一键回正到讲台课程板或展开中的桌 B 山河，顶部提示条同步说明。
9. **7/7 完成态高亮导出 + 打开记录目录快捷按钮**（`scripts/experience/course_panel.gd`、`scripts/experience/stage_task_panel.gd`）：全部阶段完成后高亮「✓ 导出学习记录（7/7）」，任务卡末阶段揭示后直接给出快捷导出按钮，导出成功后提供「打开目录」按钮（无头模式自动跳过）。

**追加项实测结果**：
- `启动-正常讲座版.cmd --dry-run` / `启动-毛选讲课版.cmd --dry-run`：均退出码 `0`
- `node --check tools/teacher/server.js`：退出码 `0`
- `teacher_server_test.js`：**32 / 32 PASS，0 失败**
- `verify_server_extended.js`（含 409 `pending_hosts` 校验）：**34 / 34 PASS，0 失败**
- `verify_playwright.py`（双版本 + 全部前端 UX 交互）：**23 / 23 PASS，0 失败，JS 报错 0，HTTP 错误 0**
- Godot 4.7.2 无头回归（`--autotest`、`--coursecheck`、`--spacecheck`、`--prototest`、`--hubroute=vr`）：**5 / 5 PASS，`exit=0, errs=0`**

