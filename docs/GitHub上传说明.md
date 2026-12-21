# GitHub 上传说明（2026-12-21）

本仓库已经整理为可上传状态。上传前请先确认本文档中的边界：**仓库只放源码、数据与教学资产，不包含录屏成片和本机导出包。**

## 1. 仓库内容边界

**会进入仓库**
- `tools/teacher/`：双版本教师端、浏览器学生端、Node 教学服务与页面内图解（`guide/`）。
- `scripts/`、`scenes/`、`project.godot`：Godot 工程（含 `scripts/core/edition.gd` 双版本判定）。
- `data/`：历史、教学、地图示意数据（`timeline_nodes.json` 为默认文案）。
- `assets/`：三维地形模型、字体、人物/场景资产。
- `docs/`、`README.md`：说明与审计文档。

**不会进入仓库（已写入 `.gitignore`）**
- `builds/`：本机导出的演示包。
- `data/copy_overrides/`：教师端文案编辑的运行时覆盖稿（两版各自独立保存）。
- `tools/teacher/student-qr.png`：运行时生成的课堂二维码。
- `*.mp4` / `*.webm` / `*.mov`：审看视频与录屏原件（在交付目录单独交付，需要的话作为 GitHub Release 附件上传）。
- `.godot/`、日志与系统文件。

## 2. 上传前自检

```powershell
cd E:\PROJECTS\FOLDED-SHANHE\development\reading-room

# 1) 工作区应当干净
git status --short

# 2) 确认没有录屏或运行期文件被跟踪
git ls-files | Select-String -Pattern '\.(mp4|webm|mov)$|copy_overrides|student-qr\.png'

# 3) 查看基线提交与标签
git log -1 --oneline
git tag --list | Select-Object -Last 5
```

仓库当前约 190 MB（最大单文件为 `assets/fonts/NotoSerifSC-VF.ttf` 约 24 MB，小于 GitHub 单文件 100 MB 硬限制；不需要 Git LFS 即可上传）。如果后续加入更大的地形缓存，再考虑 Git LFS。

## 3. 上传到 GitHub

先在 GitHub 网页创建一个**空仓库**（不要勾选自动生成 README / .gitignore / License），然后在本机仓库执行：

```powershell
cd E:\PROJECTS\FOLDED-SHANHE\development\reading-room

# 绑定远程（只需执行一次；<你的用户名> 和 <仓库名> 换成实际地址）
git remote add origin https://github.com/<你的用户名>/<仓库名>.git

# 上传当前整理分支和标签
git push -u origin fix/audit-20261220
git push origin --tags
```

如果希望 GitHub 默认分支 `main` 直接显示当前版本（本地 `main` 是当前分支的祖先，可快进）：

```powershell
git checkout main
git merge --ff-only fix/audit-20261220
git push -u origin main
git checkout fix/audit-20261220
```

完成后到 GitHub 仓库的 **Settings → Branches** 把默认分支设为实际展示的分支（建议 `main`）。

## 4. 视频与 Release

两个审看视频不放进 Git 历史（避免仓库膨胀）：

- `折叠的山河-本体演示视频-20261221.mp4`
- `四渡赤水-课堂重做版-PPT审看视频-20261221.mp4`

需要公开时，在 GitHub 仓库 **Releases → Draft a new release** 里作为附件上传，并关联标签 `v20.0-dual-edition-ui`（本次已打标签）。

## 5. 上传后建议检查

1. README 在 GitHub 上能正常显示（表格、命令块、路径）。
2. 仓库首页文件数与体积正常，没有 `builds/`、`data/copy_overrides/`、`*.mp4`。
3. `assets/terrain/shanhe_terrain.glb`、`tools/teacher/guide/*.png` 均已入库。
4. 在干净目录重新 clone 后，按 README 第 1 节启动两版服务验证 `/` 与 `/s` 可打开。