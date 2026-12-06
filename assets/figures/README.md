# 苟坝会议六人三维群像

本组人物为克制的教学艺术重建，不是肖像复原，不声称还原 1935 年 3 月苟坝会议的逐人衣着、发型、座次或动作。会议 JSON、对白和史料分类未被本次人物重制修改。

## 实际构成

- `generated/{mao,zhou_enlai,zhang_wentian,zhu_de,wang_jiaxiang,chen_yun}.glb`：六个完整着装、骨骼蒙皮的运行时模型。尺度为米，Y 向上，脸朝 +Z。
- `source/editable/*.blend`：可编辑 Blender 源场景。`source/.gdignore` 防止源文件被 Godot 当运行时模型重复导入。
- `source/makehuman_base.obj`：MakeHuman hm08 核心人体网格。实际采用其中身体头颈、五指手、眼部辅助面和连续服装辅助拓扑。
- `source/*.target`：官方 Asian male young 与 average muscle / average weight 基础形变。这只是中性成人男性解剖基础，**不是六位历史人物的相貌模型**。
- `source/default.mhskel` 与 `default_weights.mhw`：官方 CC0 骨架数据与权重。构建器独立读取数据，不引用 MakeHuman/MPFB 的程序代码。
- `tools/figures/build_figures.py`：原创服装余量、轮廓褶皱、领口、布质红领章、前襟、口袋、纽扣、布帽及帽檐、绑腿、布鞋、椅子与六人姿势构建器。

头颈、鼻口、耳、眼睑与五指手保留连续人体拓扑。六人分别调整面部宽度、下颌、发际、衣色、站距与手臂角度。周恩来的胡须和唇线是同一皮肤网格上的顶点颜色。镜圈以各自的虹膜中心定位，镜腿贴至耳侧。四顶灰布帽从各自的头围截面起模，帽墙和八片帽冠连成一体，配薄布帽檐。王稼祥的坐姿、木椅与两手位置分别建模。

原始服装使用连续四边面，前襟、领章、口袋和绑腿缠绕线随各自衣面布置。GLB 保留几何和顶点颜色，包括面部与头发、帽片和裤管织布色。Blender 程序化布纹只存在于可编辑场景。

六人共 326,052 个源网格顶点、645,204 个三角面，每人 163 骨骼。六个 GLB 合计约 21.8 MB。逐人统计和帽围几何距离见 `generated/build_stats.json`。

## 运行时适配

`FigureV10.build(cfg)`、`measured_aabb(root)`、`set_speaking(root,bool)`、`gaze_at(root,target)` 保留。人物仍读取现有 `person_id`、`display` 和 `seated` 配置。六人是完整艺术资产，服装基础色已写入 GLB；调整 `coat` 或帽/眼镜开关后需重新构建资产。

`HeadPivot`、`ArmR` 作为兼容节点保留；实际注视及抬手由骨骼驱动。`SpeakRing` 继续控制脚下发言光环，帽人物具有 `RedStar` 网格节点。身份名牌仍是人物根节点直接子级，字号 22 / pixel_size 0.0022，会议脚本的隐藏与错位逻辑继续有效。

`measured_aabb` 排除身份牌和光环，以模型的真实网格范围返回身高。现有会议脚本仍可按 `target_h / measured_h` 归一化；坐姿的 `height_m * 0.78` 仍由原调用方处理，人物模块不重复缩放。

从仓库根目录运行 Blender 5 命令。第二条命令直接读取导出的六个 GLB，在项目的验证目录生成全身、正面和斜侧渲染。

```powershell
E:/JIANMO/blender.exe -b --factory-startup --python tools/figures/build_figures.py
E:/JIANMO/blender.exe -b --factory-startup --python tools/figures/render_figures.py
```

离屏检查不启动 Godot 学生项目。真实会议视角和实际交互由主任务验证。

## 上游许可与出处（核查日期 2026-12-02）

MakeHuman Community 官方说明：**core assets 为 CC0**；软件代码分别为 AGPL/GPL，二者不可混同。官方还特别提醒社区第三方素材须逐件核许可。本次只使用官方仓库的核心图形数据，未采用第三方社区服装、头发、皮肤贴图或未经许可的肖像素材。

- 官方许可说明：<https://www.makehumancommunity.org/about/license.html>
- 官方完整分项许可：<https://github.com/makehumancommunity/makehuman/blob/master/LICENSE.md>
- 本地保留的 CC0 全文：`source/LICENSE-MAKEHUMAN-CC0.md`，来自 <https://raw.githubusercontent.com/makehumancommunity/makehuman/master/LICENSE.ASSETS.md>
- 人体文件：<https://raw.githubusercontent.com/makehumancommunity/makehuman/master/makehuman/data/3dobjs/base.obj>。文件首部自行注明 2020 年 9 月以 CC0 发布，并保留 Data Collection AB、Joel Palmius、Jonas Hauquier 原权利人说明。
- 男性基础形变：<https://raw.githubusercontent.com/makehumancommunity/makehuman/master/makehuman/data/targets/macrodetails/asian-male-young.target>
- 体格基础形变：<https://raw.githubusercontent.com/makehumancommunity/makehuman/master/makehuman/data/targets/macrodetails/universal-male-young-averagemuscle-averageweight.target>
- 骨架：<https://raw.githubusercontent.com/makehumancommunity/makehuman/master/makehuman/data/rigs/default.mhskel>
- 权重：<https://raw.githubusercontent.com/makehumancommunity/makehuman/master/makehuman/data/rigs/default_weights.mhw>

两个 target 的文件首部自行声明 CC0；mhskel 和 mhw JSON 的 `license` 字段均为 `CC0`。上游图形数据为 CC0 1.0。新制作的服装、姿势、配件与导出衍生图形也以 CC0 1.0 提供；项目其余软件许可不因这些资产发生变化。

## 历史外观依据及限度

- 新华网《长征中红军军装是什么样子》（2016-09-09）：<https://www.xinhuanet.com/politics/2016-09/09/c_1119537525.htm>，支持粗布、八角帽、红布五星及红领章这些通用识别元素，并说明长征着装并非完全一致。
- 中国军网《红色戎装忆峥嵘——中国工农红军第一套军装》（2024）：<https://www.81.mil.cn/js_208592/16317019.html>，支持八角布帽、布质五星、中山装式口袋、绑腿等红军军装形制；该条描述的是早期典型军装，**不是苟坝参会者逐人服装证据**。
- 中央党史和文献研究院《遵义会议的那些历史细节》：<https://www.dswxyjy.org.cn/n/2015/0115/c244523-26390537.html>，支持王稼祥负伤、担架行军相关历史背景。当前椅坐姿沿用现有教学简化；**不能表述为苟坝现场椅坐姿的史实复原**。
- 中央党史和文献研究院《长征是一条什么样的“路”》（2026-09-11）：<https://www.dswxyjy.org.cn/n1/2026/0911/c434085-40797100.html>，记述周恩来长征途中不刮胡须，支持有须的长征期通识；苟坝时点的精确长度与边界仍无逐项依据。

毛泽东的后梳发、周恩来的胡须、张闻天及陈云的眼镜、朱德的较宽厚形体继续作为既有教学识别符号；均不宣称精确肖像相似度。史料总体限度亦见 `docs/V10-1历史外观与场景来源清单.md`。
