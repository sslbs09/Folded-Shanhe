# XR 实机测试状态

**结论：本项目当前未通过任何 VR 实机验证。以下为如实的状态披露。**

## 1. 本机 XR 条件核查（2026-11-20）

| 检查项 | 结果 |
| --- | --- |
| OpenXR 运行时注册表项（HKLM\SOFTWARE\Khronos\OpenXR\1\ActiveRuntime） | **不存在** |
| SteamVR | 未安装 |
| 头显设备 | 未连接 |
| Godot OpenXR 探测 | `xrEnumerateInstanceExtensionProperties` 失败，"Godot will start in normal mode"（正常回退桌面模式） |

因此本项目**全部已验证结论均来自桌面调试模式**，不声称任何 VR 实机验证。

## 2. 已完成的 XR 工程准备（代码就绪，待验证）

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| `project.godot` xr/openxr/enabled=false + shaders/enabled | ✅ 已配置（v0.1.1 起） | 避免引擎启动期探测在无运行时机器挂起 |
| 模式自动探测（main.gd `_detect_mode`） | ✅ 已实现 | 运行时 `XRServer.find_interface("OpenXR").initialize()` 成功才进 XR，失败即回退桌面 |
| `XRRig`（XROrigin3D + XRCamera + 双 XRController3D） | ✅ 已实现，**未实机验证** | aim 姿势、激光指示线 |
| 抓取（grip 球形查询 + reparent） | ✅ 已实现，**未实机验证** | 地图/档案卡 `grabbable=true`；松手保持世界位姿 |
| 扳机射线交互 | ✅ 已实现，**未实机验证** | 与桌面共用 `Interactable.on_interact` |
| 摇杆移动 + 45° 快转 | ✅ 已实现，**未实机验证** | 绕头显位置旋转，减少眩晕 |
| 右摇杆旋转地形 / 左摇杆缩放地形 | ✅ 已实现，**未实机验证** | 与桌面共用 `TerrainViewer` |
| XR 世界空间 UI 面板 | ❌ 未实现（P1） | 当前 UI 为屏幕 CanvasLayer（头显内不可见，供教师显示器/投屏观察）；教学导入、任务A/B/C、证据分类六面板均在此列，计划改为世界空间面板（激光选取） |
| XR 内文字输入（任务C 开放题） | ❌ 未实现（P1） | TextEdit 依赖物理键盘；头显内需虚拟键盘方案。**桌面/投屏模式不受影响，已验证** |
| VR 画面投屏 | ⚠️ 部分 | 桌面窗口即投屏画面（已验证）；头显内画面的 Mirror 输出待实机验证，不作宣称 |

## 3. 实机验证计划（取得头显后）

1. SteamVR 设为默认 OpenXR 运行时，接入头显启动工程，确认 `模式：XR（OpenXR）` 出现于 HUD
2. 校准房间尺度：工作台 0.78m / 展示台 0.95m 桌高是否符合人体工学，地形 2.6×1.8m 展台俯视可读性
3. 抓取体验：对折地图握持展开（抓取触发 `start_unfold`）、档案卡抓取到面前阅读的字体大小
4. 摇杆移动/快转舒适度、地形旋转缩放的灵敏度参数
5. 帧率验证（目标：RTX 2060 级别 GPU ≥ 72fps；当前场景约 3 万三角形，预估无压力，待实测）
6. 确认 UI 面板方案（世界空间化改造完成后再测）

## 4. 诚实务工声明

在交付材料、演示与参赛答辩中，本作品将表述为：

> "VR 交互流程已完成工程实现并经桌面调试模式验证；VR 实机测试因暂无头显设备尚未执行，XR 代码路径按 OpenXR 标准实现并预留实机验证清单。"

不会出现"已通过 VR 实机验证"类表述。

## 5. V19 补强（2026-11-26，feat/v19-xr）

本机仍无头显/无运行时，以下为代码侧与桌面兜底验收，**实机仍未验证**。

### 5.1 控制器 ↔ 桌面键位映射（此前缺返回/菜单/确认）

| 控制器动作 | 桌面等价 | 作用 |
| --- | --- | --- |
| 扳机 trigger_click | E / 左键 | 射线选择·确认（Interactable） |
| 侧键 grip_click | — | 抓取/放下档案卡 |
| B/Y 键 by_button | Esc / R | 返回·取消·关面板（新增 `ui_back`） |
| A/X 键 ax_button | E（第二确认） | 降低换手负担（新增 `ui_confirm`） |
| 菜单键 menu_button | Tab / K | 开合课程主线板（新增 `ui_menu`） |
| 左摇杆 | WASD | 行走（绕头显朝向） |
| 右摇杆左右 | 鼠标 | 45° 快转（绕头显位置，不原地平移） |

action map（`openxr_action_map.tres`）已含 by/ax/menu 三键与 Oculus/Pico4/通用绑定；
`scripts/interaction/xr_rig.gd` 此前只处理 trigger/grip，现已接通上述三个信号。

### 5.2 舒适度三件套（新增，世界空间、贴相机近平面、双眼均渲染）

1. **快转黑场**：右摇杆 45° 快转瞬间闪黑 ~180ms（FADE_TIME 0.09s×2），打断视网膜流；
2. **移动晕影**：行走时四周径向压暗到 strength≈0.45，静止松开（周边视觉静止防晕）；
3. **地平线锁定**：setup_spawn 与快转只绕 Y 轴（`Basis(Vector3.UP, yaw)`），不引入横滚；
   瞬移/切场景可由外部调 `fade_to_black()` / `release_fade()`。

桌面镜像层（`scripts/xr/xr_room_fallback.gd`）用同款径向晕影代表「头显内边缘」。

### 5.3 课程板可读性（实测，非目测）

- 世界空间板 1.42×0.90 m，SubViewport 1100×700；正文 16px、标题 25px。
- 站立阅读距离 1.4 m：正文角分辨率 ≈ 0.8°，**可读但偏下限**；近看 0.8 m：正文清晰（见 `deliver/xr/after/03_board_readability.png`）。
- 对比：暖纸底 + 墨色正文，对比度充足；不反转（夜读不反白，避免眩光）。
- **待接线（属课程 UI，不在本分支改）**：`scripts/experience/xr_course_board.gd`
  第 216 行 `_add()` 正文 16px 建议在 XR 模式下提到 18–20px；板内已注明
  「头显内文字输入待实机验证」。

### 5.4 桌 B 垂直夸大（立体一致性）

- 地形侧固定 V_EXAG=3.0（`scripts/terrain/terrain_generator.gd:14`）并写进图注
  （「垂直夸大 ×3（已标注）」）。
- XR 侧 `terrain_scale_requested` 调 `viewer.scale_model(factor)` 为**整体均匀缩放**，
  X/Y/Z 同比 → 垂直/水平比不变，立体视觉下不改变夸大倍数；**禁止**为好看加 Z 向非均匀缩放。
- 图注（Label3D/世界空间注记）随沙盘一起渲染，头显内可读，无需另造。

### 5.5 桌面兜底截图（fallback）

无头显时：`tools/xr_launch.ps1 -Mode fallback`，或
`--xrfallbackshot=<dir>`（`scripts/xr/xr_room_fallback.gd`）。
复用同一份 `xr_course_board.gd`（不复制课程内容），把板摆到世界讲台 + 叠晕影，自动截图。
**这是桌面模拟头显视野，不是双眼立体渲染。**
