# 折叠的山河 · 发布候选 2026-12-07-r3

## 基线

- 分支：`feat/spatial-history-atlas`
- 功能代码：`f1a4689`（B2 源级路线、二维/三维地图、七阶段教学与任务卡/HUD）
- 会议界面：桌面端回退到旧版“人物卡 + 对话 + 地图态势 + 节拍条”记录布局；固定座席，不开放自由走动；底部导航可自主推进，3D 会址保留给 XR。
- 打包清单脚本：`adc9c03`（在 `RELEASE_INFO.json` 记录路线来源与“派生图未送审”）
- 构建提交：`7423e19`
- 构建时间：2026-12-07 18:10:54 +08:00
- 引擎：Godot 4.7.2 stable，Windows x86_64

## 本包内容

- `Windows/Shanhe.exe`：桌面学生端，内嵌 PCK，可直接运行。
- `XR/ShanheXR.exe`：Windows OpenXR 入口，无头显时可验证桌面回退路径。
- `Teacher/`：本地教师控制台，Node.js 运行时随包提供，双击 `Start-Teacher.cmd` 打开 `http://127.0.0.1:8765/`。
- `Notices/`：字体、模型、地图数据、Godot/Node 许可证与地理审查材料。
- `验收截图/`：从本包 `Windows/Shanhe.exe` 的会议入口截取的 B4、B5 两态；会议为固定座席，底部节拍条可自主推进，B5 提交后可点「看后来的记载」。

## 验收结果

- `history_guard`：PASS，19 项检查，0 失败。
- `ROUTETEST_PASS`：N2 门控 0/0→1/1；N3 2/2；N5 2/3；N6 3/4；N7 4/5；路线点 C1 22、C2 42、C3 11、C4 9，总 84。
- `TIMELINETEST_PASS`、`SPACECHECK_PASS`、`TEACHETEST_PASS`、`COURSECHECK_PASS`：全部 PASS。
- 视觉基线：`validation/flowtour-r4-20261207/`，七阶段 36 张截图；`FLOWTOUR_DONE stages=7 shots=36`。
- 会议旧版 UI 自检：`PROTOTEST_PASS`（24 项）；桌面探针日志显示 `[MEETING] mode=2d xr=false`，三态截图在 `development/validation/meeting-2d-20261207/`。
- 发布包回归：从 `releases/Spatial-Atlas-20261207-r3/Windows/Shanhe.exe` 实际窗口复跑会议探针，底图从 PCK 正常载入，B4/B5/揭示三态截图已放入包内。
- 真实鼠标只完整走通 N1、N2 到任务卡；七阶段全流程是 `--flowtour` 程序化操作同一套 UI，不冒充真人全鼠标验收。

## 发布边界

- 当前 `RELEASE_INFO.json` 的 `map_review.status` 为 `unapproved`。
- 底图为 AWS Terrain Tiles，河道为 OpenStreetMap；路线源为天地图“图”步长征路专题，源图审图号 GS（2026）5208号。**源图审图号不等于本项目派生图审图号。**
- 本包可用于校内评审、课堂试教与作品演示；公开上线或对外发行前，须完成地图审核/版权确认，或改用标准地图/天地图底图。
- 公开包不要删除 `RELEASE_INFO.json` 与 `Notices/` 中的来源、审图号和许可证说明。
