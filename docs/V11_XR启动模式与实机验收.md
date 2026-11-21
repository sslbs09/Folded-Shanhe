# V11 收口：XR 启动模式、Action Map 核对与实机验收清单

生成：2026-11-21 ｜ 分支 `feat/v11-dual-scale-xr`
定位：只收口 XR 启动与验收准备，不重构双尺度空间、不制作新人物、不重新设计会议界面。
诚实边界：**本机没有 OpenXR 运行时和头显；以下所有“通过”均为静态检查或桌面模拟，不是头显实测。**

## 1. 启动模式（desktop / xr-auto / xr-on）

Godot 4.7.2 内建 `--xr-mode` 只有 `default/off/on`，没有 `auto`。因此：

| 模式 | 入口 | 行为 | 无运行时结果 |
| --- | --- | --- | --- |
| desktop | `启动_XR.bat desktop` | 启动 `scenes/main/main.tscn`，完全不请求 OpenXR | 正常桌面运行 |
| xr-auto | `启动_XR.bat auto` | 预检 ActiveRuntime；有运行时传 `--xr-mode on -- --xr-auto`，失败回退桌面模拟并继续 | 直接桌面模拟回退 |
| xr-on | `启动_XR.bat on` | 预检 ActiveRuntime；有运行时强制 `--xr-mode on`；初始化失败退出 3 | **启动前退出 2**，不进入引擎 |

实现位置：
- `tools/xr_launch.ps1`：ActiveRuntime 预检（HKLM/HKCU）、模式分派、完整日志、退出码。
- `启动_XR.bat`：入口包装。
- `scripts/xr/xr_bootstrap.gd`：脚本内二级判定；`xr-on` 未初始化时打印 `XR_STARTUP_FAIL ... code=3` 并退出 3。
- `project.godot`：`xr/openxr/enabled=false` 保持桌面默认；新增 `xr/openxr/default_action_map="res://openxr_action_map.tres"`。

为什么需要两层：本机实测 `--xr-mode on` 在无 OpenXR 运行时时，引擎会先打印
`OpenXR was requested but failed to start... Godot will start in normal mode`，但随后在进入主循环前挂起（40s 超时，脚本日志未出现）。这是引擎启动期问题，脚本无法兜底；启动器预检把“无运行时”的强制请求变成**可读错误 + 明确退出码 2**，不再让用户面对卡死。

### 启动状态矩阵（本机实测）

| 场景 | 命令 | 结果 | 证据 |
| --- | --- | --- | --- |
| desktop | `--headless ... -- --xrstartup` | `XRSTARTUP_PASS`，request=desktop | `E:/ZCODE/work/V11_xr_startup/startup_matrix_desktop_fallback.json` |
| xr-auto 无运行时 | `--headless ... -- --xr-auto --xrstartup` | `XRSTARTUP_PASS`，result=xr-auto-fallback | `.../startup_matrix_xr-auto_fallback.json` |
| xr-on 无运行时 | `tools/xr_launch.ps1 -Mode on -DryRun` | 预检失败，退出码 **2** | `xr_start_on_*.log` |
| xr-on 引擎强制（无运行时） | `--xr-mode on` | 引擎启动期挂起（U1），未进入脚本 | 本轮复现日志 |
| 桌面模拟 XR 会话 | `-- --xrsim` | `XRSIM_PASS`（5/5） | `E:/ZCODE/work/V101_xr/` |

## 2. OpenXR Action Map 核对

文件：`openxr_action_map.tres`（action set 名 `godot`）。

| 检查 | 结果 | 说明 |
| --- | --- | --- |
| 已写入 `xr/openxr/default_action_map` | 通过 | 静态读回路径一致 |
| 必需 action | 通过 | `trigger` / `trigger_click` / `grip` / `grip_click` / `aim_pose`，均声明左右手 toplevel path |
| Interaction Profile | 4 个 | KHR generic controller、Oculus Touch、ByteDance Pico4、hand interaction ext |
| 左右手覆盖 | 通过 | 每个 profile 均检查 `trigger_click` / `grip_click` / `aim_pose` 左右手绑定 |
| 头部 pose → XRCamera3D | 静态通过 | `Head` 为 `XRCamera3D`，XR 激活时 `make_current()`、`use_xr=true` |
| 左右手 pose → XRController3D | 静态通过 | `LeftHand`/`RightHand`，tracker=`left_hand`/`right_hand`，`pose=&"aim"` |
| 选择操作 → XR Action | 静态通过 | `button_pressed` 的 `trigger_click` → `_do_select`；`grip_click` → `_do_return` |
| 射线选择与 Beat 交互接通 | 模拟通过 | `XRSIM-3`：射线命中人物 → 观点覆盖层，当前 Beat 不丢 |
| 失焦不误触发 | 静态 + 状态注入通过 | 以 `get_session_state()==5 FOCUSED` 为输入条件；非 FOCUSED 时 `_interaction_allowed()=false`，射线禁用 |
| 恢复后状态正确 | 静态 + 状态注入通过 | 回到 FOCUSED 后 250ms 去抖再开放交互；当前 Beat 不清空 |

**未验证**：真实手柄按键边沿、真实运行时对 `aim_pose` 的映射、双眼渲染、头手追踪延迟。不得表述为“已通过真实手柄测试”。

## 3. 无型号假设的 PCVR 实机准备

### 3.1 环境（兼容 PCVR，不绑定品牌）

- Windows 10/11 x64，独立显卡满足所用头显/运行时的最低要求。
- 已安装并启动一个 **OpenXR 运行时**，且 `HKLM\SOFTWARE\Khronos\OpenXR\1\ActiveRuntime`
  或 `HKCU\SOFTWARE\Khronos\OpenXR\1\ActiveRuntime` 指向存在的 runtime json。
- 头显通过厂商官方链路连接（有线/无线串流均可），运行时能看到设备“就绪”。
- 首次测试前关闭其他占用 XR 会话的程序；确认运行时没有被切换为其他 OpenXR 后端。

### 3.2 启动步骤

1. 先运行 `启动_XR.bat desktop`，确认普通桌面主流程正常（不依赖运行时）。
2. 运行 `启动_XR.bat auto`，观察日志：
   - `ActiveRuntime=<路径>`；
   - `[XR][STARTUP] request=xr-auto result=xr-active` 表示进入 XR；
   - `result=xr-auto-fallback` 表示回退桌面模拟（检查运行时/头显）。
3. 需要强制验证时运行 `启动_XR.bat on`：
   - 退出码 2 = 运行时未注册（预期拒绝）；
   - 退出码 3 = 运行时存在但 OpenXR 初始化失败（查头显/运行时）；
   - 正常进入则日志出现 `result=xr-active`、`session_state=5`。
4. 日志目录：`E:\ZCODE\work\V11_xr_startup\`。

## 4. 实机验收表（拿到设备后逐项填写）

> 状态列现在全部为 **待测**。只有真实头显+运行时+真实手柄完成后才能改为“通过”。

| # | 验收项 | 操作 | 通过标准 | 状态 |
| --- | --- | --- | --- | --- |
| 1 | OpenXR 正常初始化 | `启动_XR.bat on` | 日志 `result=xr-active`，`session_state=5`，无退出码 2/3 | **待测** |
| 2 | 左右眼画面正常 | 戴上头显看院坝/人物/UI | 双眼无单眼黑屏、无严重错位/重影；UI 在视野内 | **待测** |
| 3 | 头部六自由度追踪 | 前后/左右/上下移动+转头 | XRCamera3D 跟随，无漂移、无跳变；日志无 pose 错误 | **待测** |
| 4 | 真实手柄指向和选择 | 右手柄 aim 指向人物，扣扳机 | 射线命中人物→观点覆盖层打开；Beat 不丢 | **待测** |
| 5 | 沙盘→历史会议切换 | 桌面沙盘进入会议→沉浸→返回 | 同一会议实例，Beat/判断/时间轴连续 | **待测** |
| 6 | 史料文字头显可读 | 近距查看观点卡/史料覆盖层 | 主要文字可读；无需摘头显 | **待测** |
| 7 | 眩晕/穿模/卡顿 | 走动、转头、开关覆盖层 5 分钟 | 无明显眩晕；相机不穿墙/不入地；帧率稳定（记录实测） | **待测** |
| 8 | 退出 VR 后学习记录保留 | 退出会话后查 `user://learning_records/latest.json` | `gouba_beat_viewed`/`gouba_viewpoint_viewed`/判断记录仍在 | **待测** |

补充记录项（实机时填写）：头显型号/运行时版本、刷新率、单眼渲染分辨率、GPU、平均 FPS/P95/P99、最大卡顿、串流方式、测试时长。

## 5. 本轮明确未做

- 未在真实头显上运行任何一帧；未验证双眼渲染、手柄追踪、佩戴舒适度。
- 未引入 XR Tools 或其他 XR 框架；未做 VR 内 world-space UI。
- 未以桌面 FPS 推断头显性能；未把桌面模拟称为“VR 实测”。
- 未修改双尺度空间、会议界面、历史人物或事件/证据系统。

## 6. 复验命令

```bat
rem 启动状态矩阵（无头，桌面/auto 回退）
Godot_v4.7.2-stable_win64_console.exe --headless --path . --scene res://scenes/xr/gouba_xr.tscn -- --xrstartup
Godot_v4.7.2-stable_win64_console.exe --headless --path . --scene res://scenes/xr/gouba_xr.tscn -- --xr-auto --xrstartup
rem 强制模式预检
powershell -NoProfile -ExecutionPolicy Bypass -File tools/xr_launch.ps1 -Mode on -DryRun
rem 模拟 XR 会话
Godot_v4.7.2-stable_win64_console.exe --headless --path . --scene res://scenes/xr/gouba_xr.tscn -- --xrsim
```