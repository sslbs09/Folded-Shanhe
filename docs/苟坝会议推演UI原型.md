# 苟坝会议推演 UI 原型（会议对话 + 地点快照/兵线态势）

生成：2026-11-21 ｜ 分支 `feat/gouba-dialogue-snapshot`（自 V11 收口 `beb1858` 切出）
定位：路线调整后的独立原型。**不继续强化 3D 会址演出**；旧 3D 会议场景保留为非主线资产。
本轮目标：验证“左人物、中对话、右地点快照/兵线态势”的教学表达是否成立，而不是再做一套 3D 会场。

## 1. 运行

```bat
rem 直接运行原型
E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64_console.exe --path E:\ZCODE\work\FOLDED-SHANHE-VR --scene res://scenes/prototype/gouba_dialogue.tscn

rem 自检（无头，18 项）
... --headless --path . --scene res://scenes/prototype/gouba_dialogue.tscn -- --prototest

rem 关键截图（窗口化）
... --path . --scene res://scenes/prototype/gouba_dialogue.tscn -- --shots=E:/ZCODE/work/GOUBA_DIALOGUE/shots

rem 完整走查录像（引擎输入注入，非真人操作）
... --path . --scene res://scenes/prototype/gouba_dialogue.tscn --write-movie E:/ZCODE/work/GOUBA_DIALOGUE/gouba_dialogue_tour.avi --fixed-fps 30 --resolution 1600x900 -- --demo
```

交付物：
- 截图：`E:\ZCODE\work\GOUBA_DIALOGUE\shots\`（13 张，含 4 个快照、观点卡、判断前后、专注态势、返回）
- 录像：`E:\ZCODE\work\GOUBA_DIALOGUE\gouba_dialogue_tour.mp4`（1600×900 / 30fps / 41.1s）
- 自检日志：`E:\ZCODE\work\GOUBA_DIALOGUE\prototest.log`
- 说明：录像由脚本按帧驱动界面状态与演示光标，属于**引擎输入注入的走查演示**，不是真人鼠标操作录像。

## 2. 布局

```
┌──────────────────────────────────────────────────────────────┐
│ 标题 ｜ 节拍/时间/快照/学习记录状态                          │
├──────────────┬───────────────────────────┬───────────────────┤
│ 左：与会人物 │ 中：会议对话/观点/史料/判断 │ 右：地点快照/态势 │
│ 当前发言者   │ 当前发言条（肖像+立场）      │ 4 个快照切换      │
│ 大肖像卡     │ Beat 问题 + 话语类型徽标     │ 地形+河流+兵线示意 │
│ 六人缩略图   │ 可展开“史料依据”面板         │ 当时可知/尚未知/后世│
│ +两个集体条目│ 可点击地名 / GX 编号         │                   │
│              │ B5/B9 判断与修正             │                   │
├──────────────┴───────────────────────────┴───────────────────┤
│ 上一拍 ｜ 1–9 节拍按钮 ｜ 下一拍 ｜ 进度与快捷键提示           │
└──────────────────────────────────────────────────────────────┘
```

- 当前发言者：左栏顶部大肖像卡（124×165，金色边框）+ 中栏顶部“当前发言”条（44×58 肖像 + 姓名 + 立场）；其余人物为缩略图（约 78×100），固定顺序，不因切换 Beat 重排。
- 无单一发言者的节拍（B9 会后复盘）显示“○ 本拍无单独发言”，不指定任何人；集体条目（与会多数 / 林彪·聂荣臻）用原创剪影并注明“不做单人口吻推定”。
- 中间的话语类型始终区分：`A 直接引语/回忆转述`、`B 史料概述`、`C 教学改编`。
- 右侧地图为现代 DEM/OSM 教学底图裁剪；红色=红军、蓝灰=国民党军、虚线=区域带/示意线，图内与图下双重标注。

## 3. 交互

| 交互 | 结果 |
| --- | --- |
| 点击对话中的蓝色地名（鲁班场/打鼓新场/苟坝/茅台/三渡赤水等） | 右侧切换到对应快照；当前 Beat 不变 |
| 点击“地名联动：◈…”按钮 | 同上；用于不方便点正文时 |
| 点击快照标签（鲁班场/打鼓新场/苟坝/茅台·三渡） | 切换快照；当前 Beat 不变 |
| 点击“查看态势 / 专注态势”（或按 F） | 打开全屏专注态势；右侧地图放大，左侧人物与中间对话保留在原页面，不重建状态 |
| 专注态势右上“返回会议 / Esc” | 关闭专注层，回到原 Beat 与已查看状态 |
| 点击人物缩略图 / “人物档案” | 打开人物档案：肖像 + 来源/机构/年代/作者/许可/可否参赛 + “照片与观点分开” + 观点入口 + 出现节拍；不改变 Beat |
| 点击“观点卡” | 打开观点卡（观点概述、claims、出处、确定性）；左侧附同一张肖像 |
| 点击“史料依据 ▸（N）” | 展开/收起 GX 原文按钮；正文仍保留“依据：GX-xx（点击查原文）” |
| 点击 GX 编号 / “GX-xx 原文” | 打开已收录原文；未收录编号显示“出处注记（未收录原文）”，不伪造原文 |
| B5 / B9 判断 | 选择支持进攻/反对进攻/信息不足，填写理由与“还缺什么信息”；B9 自动带出 B5 初始判断供修正 |
| 底部节拍/←→ | 切换 1–9 Beat；顶部状态与右侧快照联动 |
| 点击快照地图上的地点圆点 | 若有对应快照则切换；否则显示该地点坐标与核验状态 |

## 4. 数据复用

| 数据 | 用途 | 是否改动结构 |
| --- | --- | --- |
| `data/prototype/gouba_meeting.json` | 9 Beat、6 观点、18 claims、6 条可展开史料、话术类型 | 未改动 |
| `data/prototype/ops_v09.json` | 行动（O/K）与 5 条示意线，供快照“双方兵线/行动方向” | 未改动 |
| `data/prototype/locations_v09.json` | 地点名称/坐标/精度/核验状态 | 未改动 |
| `data/terrain_real/cache9/v09_global_albedo.png` | 快照底图裁剪 | 未改动 |
| `data/terrain_real/chishui_river_layer.json` | 赤水河矢量线 | 未改动 |
| `data/prototype/gouba_snapshots.json` | 新增：4 个快照的 bbox、行动/路线引用、三层信息、Beat→快照映射 | 新增只读数据 |
| `LearningRecord` | 记录 Beat/观点/史料/快照/判断修正 | 追加式字段：`snapshots_viewed`、`judgment_sequence`；旧字段未改 |

## 5. 四个地点快照

| 快照 | 时间 | 核心内容 | 可展开原文 |
| --- | --- | --- | --- |
| 鲁班场 | 会议时（3/10）→3/15 | 周浑元纵队在鲁班场—坛厂筑碉坚守；会议后红军进攻未克 | GX-01 / GX-13 |
| 打鼓新场 | 3/10 1时—11日 | 林聂建议电；多数主张进攻；毛泽东指出滇军会合、川军侧击、主力 12 日才能赶到 | GX-04 / GX-07 |
| 苟坝（新房子） | 3/10—12日 | 20 多人会议、一人反对、马灯夜访、3/11 取消进攻、3/12 三人团 | GX-01 / GX-07 / GX-08 |
| 茅台·三渡 | 3/15—17日 | 鲁班场未克→撤出→进占茅台→三渡赤水 | GX-13 / GX-12（注记） |

每个快照均含：
1. 地点名称与时间点；
2. 双方兵线/行动方向（行动来自 ops 数据，示意线注明“非逐时位置”）；
3. 当时可知；
4. 尚未知；
5. 后世确认（如适用）；
6. 来源编号与视角说明。

## 6. 自检结果（2026-11-21）

`--prototest` 23 项全部通过（新增 5 项见 `docs/苟坝会议人物肖像与授权档案.md` §7）：

```
beats_9, snapshots_4, viewpoints_6, evidence_6,
snapshot_layers, snapshot_refs, beat_snapshot_map,
figure_cards, snapshot_map, default_snapshot,
state_continuity, speaker_sync, portrait_archive, evidence_panel,
judgment_record, viewpoint_overlay, evidence_overlay, unresolved_ref_note,
location_link, focus_roundtrip, learning_export,
portraits_6, portrait_assets, portrait_map
```

回归（本轮改动 `LearningRecord` 追加字段后复跑）：
- autotest 22 项 PASS（`AUTOTEST_PASS`）
- gtest 20 项 PASS（`GTEST_PASS`，含 G11 导出、V1–V8）
- xtest 7/7 PASS（`XTEST_PASS`）

## 7. 诚实边界与未完成项

- 本原型是**教学推演 UI**，不是完整 3D 会址复现；地图是 2D 现代底图 + 历史示意，不宣称逐小时部队位置。
- 未做真人鼠标/键盘全程走查；录像为引擎输入注入。真人体感、课堂可用性、教师审看均待做。
- 未做生成式人物对话；所有发言均来自既有 Beat/claim 数据，A/B/C 类型显式区分。
- 只收录 6 条可展开原文证据；其余 GX 编号作为出处注记，点击时明确提示“未收录原文”，不生成内容。
- 未接入 3D 场景/XR；本轮不继续推进 XR 会议内表现。
- 未做移动端/小屏适配；当前按 1600×900 设计。
- P2（更多地点、更多人物关系、视觉精修）未展开。

## 8. 文件

- `scenes/prototype/gouba_dialogue.tscn`
- `scripts/prototype/gouba_dialogue.gd`
- `scripts/prototype/snapshot_map.gd`
- `data/prototype/gouba_snapshots.json`
- `data/prototype/portraits_gouba.json`（六人 + 两集体的肖像来源与授权档案）
- `assets/portraits/gouba/*.png`（600×800 统一黑白人物卡）
- `scripts/records/learning_record.gd`（追加 `snapshots_viewed` / `judgment_sequence`）