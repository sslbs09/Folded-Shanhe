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
| `project.godot` xr/openxr/enabled=true + shaders/enabled | ✅ 已配置 | 有运行时的机器启动即进 XR；无运行时回退桌面 |
| 模式自动探测（main.gd `_detect_mode`） | ✅ 已实现 | `XRServer.find_interface("OpenXR")` + `use_xr` 切换 |
| `XRRig`（XROrigin3D + XRCamera + 双 XRController3D） | ✅ 已实现，**未实机验证** | aim 姿势、激光指示线 |
| 抓取（grip 球形查询 + reparent） | ✅ 已实现，**未实机验证** | 地图/档案卡 `grabbable=true`；松手保持世界位姿 |
| 扳机射线交互 | ✅ 已实现，**未实机验证** | 与桌面共用 `Interactable.on_interact` |
| 摇杆移动 + 45° 快转 | ✅ 已实现，**未实机验证** | 绕头显位置旋转，减少眩晕 |
| 右摇杆旋转地形 / 左摇杆缩放地形 | ✅ 已实现，**未实机验证** | 与桌面共用 `TerrainViewer` |
| XR 世界空间 UI 面板 | ❌ 未实现（P1） | 当前 UI 为屏幕 CanvasLayer（头显内不可见，供教师显示器观察）；计划改为世界空间面板（激光选取） |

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
