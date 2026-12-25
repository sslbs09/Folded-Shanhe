# GitHub 上传说明（2026-12-25）

本仓库已经整理为可上传状态。上传前请先核对本文档中的边界：**仓库只放源码、数据与教学资产；录屏成片、Windows 可执行发布包、离线压缩包等大体积产物通过 GitHub Releases 分发，不进入 Git 历史。**

## 1. 当前仓库实测状态（2026-12-25）

- **当前分支**：`fix/audit-20261220`（`main` 为其祖先分支，可无冲突快进合并 `git merge --ff-only`）
- **远程仓库**：尚未绑定 `origin`（`git remote -v` 为空；上传前由项目负责人填入实际 GitHub 仓库地址，禁止在本机自动 push）
- **已有标签**：`v18.1-stable`、`v19.0-quality-overhaul`、`v20.0-dual-edition-ui`（按需可在推送前另建最终版本标签，如 `v20.0-final-20261225`，不覆盖旧标签）
- **跟踪文件规模**：约 1039 个受跟踪文件，工作区受跟踪内容约 188 MB；最大单文件为 `assets/fonts/NotoSerifSC-VF.ttf`（约 23.97 MB，远小于 GitHub 单文件 100 MB 硬限制），**无需启用 Git LFS**。

## 2. 仓库内容边界

**进入 Git 仓库的内容**
- `tools/teacher/`：双版本教师端（`index.html`）、浏览器学生端（`student.html`）、纪念切片页（`anniversary.html`）、Node 教学服务（`server.js`）、二维码脚本（`make_qr.py`）与页面内图解（`guide/*.png`）。
- `Start-Host.cmd`、`启动-正常讲座版.cmd`、`启动-毛选讲课版.cmd`：双版本课堂启动脚本（源码仓与发布包共用）。
- `tools/export_windows.ps1`、`export_presets.cfg`：Windows 双版本统一发布包导出脚本与 Godot 预设。
- `scripts/`、`scenes/`、`project.godot`：Godot 4.7.2 工程（含 `scripts/core/edition.gd` 双版本判定）。
- `data/`：历史基线、教学流程、双版本默认文案（`data/editions/lecture/timeline_nodes.json`、`data/editions/maoxuan/lectures.json`）、省界（`provinces_plan.json`）与赤水河 802 点干流等教学示意数据。
- `assets/`：三维地形白模（`assets/terrain/shanhe_terrain.glb`）、开源字体（SIL OFL 1.1）、人物与场景资产。
- `docs/`、`README.md`：使用说明、史实审查报告（`FACT_AUDIT_REPORT_20261225.md`）、打包前修复报告（`BUGFIX_REPORT_20261224.md`）、地理审查与肖像授权档案（注：`docs/evidence/`、`docs/accept*` 内保留既有里程碑验收留痕日志）。

**不进入 Git 仓库（已写入 `.gitignore` 并通过 `git ls-files` 核验）**
- `builds/` 与 `releases/`：本机导出的 Windows 可执行包与压缩包。
- `data/copy_overrides/`：教师端文案编辑运行时覆盖稿（两版独立保存）。
- `tools/teacher/student-qr.png`：每次重启生成的动态二维码。
- `*.mp4` / `*.webm` / `*.mov`：课堂实录成片与录屏原件。
- `.godot/`、本机学习记录（位于用户目录 `%APPDATA%\Godot\app_userdata\`）、临时运行日志与任何个人凭据/Token。

## 3. 上传前自检命令

```powershell
cd E:\PROJECTS\FOLDED-SHANHE\development\reading-room

# 1) 工作区必须干净
git status --short

# 2) 确认无视频/构建/覆盖稿/二维码/学习记录被跟踪
git -c core.quotepath=false ls-files | Select-String -Pattern '\.(mp4|webm|mov)$|^builds/|^data/copy_overrides/|student-qr\.png|^\.godot/|learning_records'

# 3) 查看当前 HEAD、分支与标签
git log -1 --oneline
git branch -a
git tag --list
```

## 4. 绑定远程与推送到 GitHub（人工执行）

先在 GitHub 网页创建一个**空仓库**（不要勾选自动生成 README / `.gitignore` / License），将下方 `<你的GitHub用户名>` 和 `<仓库名>` 替换为实际值后执行：

```powershell
cd E:\PROJECTS\FOLDED-SHANHE\development\reading-room

# 1) 绑定远程仓库（仅需执行一次）
git remote add origin https://github.com/<你的GitHub用户名>/<仓库名>.git

# 2) 推送当前发布分支
git push -u origin fix/audit-20261220

# 3) 如需将 main 作为默认展示分支（可快进合并）
git checkout main
git merge --ff-only fix/audit-20261220
git push -u origin main
git checkout fix/audit-20261220

# 4) 如确认新建最终版本标签（不覆盖旧标签）
git tag -a v20.0-final-20261225 -m "折叠的山河 2026-12-25 双版本最终交付基线"
git push origin --tags
```

推送完成后，在 GitHub 仓库 **Settings → Branches** 将默认分支设为 `main`。

## 5. GitHub Releases 附件分工

以下大文件不进入 Git 历史，请在 GitHub **Releases → Draft a new release** 作为附件上传（可参考总交付目录 `04_GitHub上传准备\GitHub-Release-草稿.md`）：

- **项目精华演示片**（`01_讲课视频\折叠的山河-项目精华演示片-20261225.mp4`，约 3 分钟，推荐评审优先观看）
- **正常讲座版课堂实录成片**（`01_讲课视频\折叠的山河-正常讲座版-课堂实录-短VR演示版-20261225.mp4`，93 分钟 v5 终版）
- **毛概讲述版课堂实录成片**（`01_讲课视频\折叠的山河-毛概讲述版-课堂实录-短VR演示版-20261225.mp4`，91 分钟 v5 终版）
- **Windows 双版本统一发布包**（`02_折叠的山河本体\Spatial-Atlas-20261225-dual-edition.zip` 或解压目录，含 `ShanheUnified.exe`、`Teacher\`、`Notices\`、`RELEASE_INFO.json`）
- **终版 PPT 与资料包**（`03_PPT与资料来源文档\`）
- **校验清单**（`SHA256SUMS.txt`）

## 6. 人工待办与已知边界（发布页须如实声明）

1. **真 OpenXR 头显未实测**：本机无头显，VR 入口按单眼模拟演示视野验证，真实头显透视与手柄交互需在实机上补测。
2. **真实教室 Wi-Fi 多机压测未实测**：服务端 32 项自动化回归与双版本浏览器联调均已通过，但大班真实局域网多学生机并发需在教室现场抽测。
3. **真实桌面 GUI 鼠标手点抽查**：核心链路已由自动化覆盖，正式开课前建议教师真机手点一遍「学生提交苟坝判断 → 揭示历史后来 → 发布 N5 → 导出 7/7」。
4. **地图审图状态为 `unapproved`**：省界、DEM 地形、OSM 赤水河干流与天地图路线派生图仅限校内教学与赛事评审使用，公开上线或出版前须按《地图管理条例》完成送审或替换合规底图。
