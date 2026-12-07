# 折叠的山河 · 发布候选 2026-12-07-r4

## 基线

- 分支：`feat/spatial-history-atlas`
- 功能代码：`f1a4689`（B2 源级路线、二维/三维地图、七阶段教学与任务卡/HUD）
- 会议界面：桌面端保留旧版“人物卡 + 对话 + 地图态势 + 节拍条”记录布局；会议记录页固定座席，底部「进入堂屋漫游 (3D)」可进入同一会址的自由漫游；3D 漫游支持 WASD、右键拖动环视和堂屋/桌沿/人物碰撞。
- 打包清单脚本：`adc9c03`（在 `RELEASE_INFO.json` 记录路线来源与“派生图未送审”）
- 构建提交：导出时以 `RELEASE_INFO.json` 为准
- 构建时间：2026-12-07
- 引擎：Godot 4.7.2 stable，Windows x86_64

## 本包内容

- `Windows/Shanhe.exe`：桌面学生端，内嵌 PCK，可直接运行。
- `XR/ShanheXR.exe`：Windows OpenXR 入口，无头显时可验证桌面回退路径。
- `Teacher/`：本地教师控制台，Node.js 运行时随包提供，双击 `Start-Teacher.cmd` 打开 `http://127.0.0.1:8765/`。
- `Notices/`：字体、模型、地图数据、Godot/Node 许可证与地理审查材料。
- `验收截图/`：从本包 `Windows/Shanhe.exe` 实际窗口截取的会议 B4、B5 两态，以及堂屋 3D 漫游的入口/侧看/回看与返回会议四态；会议记录页底部节拍条可自主推进，B5 提交后可点「看后来的记载」。

## 3D 堂屋漫游

- 入口有两个：开始面板的「参观苟坝堂屋」，以及旧版会议记录页底部的「进入堂屋漫游 (3D)」。从会议页进入时，退出漫游会回到会议记录页，不打断当前拍次；从入口进入时，退出回到开始面板。
- 漫游操作：`WASD` 沿视线水平移动；按住鼠标右键拖动环视；`Esc` 返回原入口。
- 漫游边界：堂屋面阔 5.4m、进深 3.2m；相机眼高 1.8m。碰撞覆盖堂屋边界、会议桌桌沿和六个人物身体半径；这是基于教学重建几何的简单碰撞，不做物理刚体。
- 六人姓名牌只在自由漫游显示；固定座席会议仍由左侧人物卡和空间面板说明身份。人物为教学艺术原型，不是历史照片复原。

## 验收结果

- `history_guard`：PASS，19 项检查，0 失败。
- `ROUTETEST_PASS`：N2 门控 0/0→1/1；N3 2/2；N5 2/3；N6 3/4；N7 4/5；路线点 C1 22、C2 42、C3 11、C4 9，总 84。
- `TIMELINETEST_PASS`、`SPACECHECK_PASS`、`TEACHETEST_PASS`、`COURSECHECK_PASS`：全部 PASS。
- 视觉基线：`development/validation/flowtour-r5-walk-20261207/`，七阶段 36 张截图；`FLOWTOUR_DONE stages=7 shots=36`。
- 会议旧版 UI 自检：`PROTOTEST_PASS`（24 项）；桌面探针日志显示 `[MEETING] mode=2d xr=false`，三态截图在 `development/validation/meeting-2d-shortbeats3-20261207/`。
- 3D 场景自检：`V12TEST_PASS`（13 项）；自由漫游发布包探针四态与会议往返三态截图见 `validation/release-r4-walk-probe/`、`validation/release-r4-walk-roundtrip/`。
- 发布包回归：从 `releases/Spatial-Atlas-20261207-r3/Windows/Shanhe.exe` 实际窗口复跑会议探针，底图从 PCK 正常载入，B4/B5/揭示三态截图已放入包内。
- 真实鼠标只完整走通 N1、N2 到任务卡；七阶段全流程是 `--flowtour` 程序化操作同一套 UI，不冒充真人全鼠标验收。

## 发布边界

- 当前 `RELEASE_INFO.json` 的 `map_review.status` 为 `unapproved`。
- 底图为 AWS Terrain Tiles，河道为 OpenStreetMap；路线源为天地图“图”步长征路专题，源图审图号 GS（2026）5208号。**源图审图号不等于本项目派生图审图号。**
- 本包可用于校内评审、课堂试教与作品演示；公开上线或对外发行前，须完成地图审核/版权确认，或改用标准地图/天地图底图。
- 公开包不要删除 `RELEASE_INFO.json` 与 `Notices/` 中的来源、审图号和许可证说明。
