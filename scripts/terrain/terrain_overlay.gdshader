shader_type spatial;
// V19 桌 B 三维军事沙盘着色器：同一张纸长出山河。
//   - vertex：growth 控制顶点 y 从纸面高度连续生长到地形高度（同网格同一套顶点）
//   - fragment：多方向晕渲 + 象牙白“白模”底色 + 坡度明暗 + 极淡的真实米数等高线
//   - paper_mix：纸纹/地图线条与地形色之间的渐隐
// 方向：桌 B 与桌 A 2D 战役图统一为“PPT 样片”浅色纸面风 —— 白模靠晕渲读出山形，
//      省界/省名/河道/路线用 2D 同色板叠在白模上（省线由 TerrainViewer 贴地画）。
// 数据边界：高程来自 DEM 采样（顶点色 R = 归一化高程），不伪造 DEM 分辨率以外的细节；
//          等高线间距用真实米数标注，elev_min_m/elev_max_m 由 TerrainField 写入。

render_mode cull_disabled, diffuse_lambert_wrap;

// ---- 展开演出 ----
uniform sampler2D map_tex : source_color, filter_linear_mipmap;
uniform float paper_mix : hint_range(0.0, 1.0) = 0.0;   // 1=纸, 0=山河
uniform float growth : hint_range(0.0, 1.0) = 1.0;        // 0=平铺纸面, 1=隆起成山
uniform float flat_y = 0.006;                            // 纸面高度（与 BASE_Y 对齐）

// ---- 真实高程（米）与等高线 ----
uniform float elev_min_m = 105.0;
uniform float elev_max_m = 2869.0;
uniform float contour_major = 500.0;   // 主等高线间距（真实米）
uniform float contour_minor = 100.0;   // 次等高线间距（真实米）

// ---- 多方向晕渲（主光西北 + 补光东南）----
uniform vec3 light_main = vec3(-0.55, 0.78, -0.42);
uniform vec3 light_fill = vec3(0.45, 0.30, 0.55);

// ---- 高亮（关注地点）----
uniform vec2 highlight_uv = vec2(-10.0, -10.0);
uniform float highlight_active = 0.0;

// ---- 象牙白“白模”底色（与 2D 米色纸面 PAPER(0.953,0.933,0.886) 同一家族）----
// 只保留极轻的高程过渡：河谷略冷灰、山脊偏亮，靠晕渲而不是靠设色读出山形。
uniform vec3 c_low    : source_color = vec3(0.60, 0.58, 0.54); // 河谷低地（暖灰白）
uniform vec3 c_mid    : source_color = vec3(0.70, 0.68, 0.64); // 中山坡（象牙灰）
uniform vec3 c_high   : source_color = vec3(0.80, 0.78, 0.74); // 高坡（象牙白）
uniform vec3 c_peak   : source_color = vec3(0.88, 0.86, 0.82); // 山顶（亮象牙）
uniform vec3 contour_col : source_color = vec3(0.40, 0.34, 0.26); // 淡棕灰等高线

void vertex() {
	// 同一套顶点：从纸面(flat_y)连续生长到地形高度(VERTEX.y)
	VERTEX.y = mix(flat_y, VERTEX.y, growth);
}

float band_line(float h_m, float step_m, float width) {
	// h_m 米高度处的等高线细线：返回 0..1
	float f = abs(fract(h_m / step_m + 0.5) - 0.5) * step_m;
	return 1.0 - smoothstep(0.0, width, f);
}

void fragment() {
	float hn = clamp(COLOR.r, 0.0, 1.0);            // 归一化高程（顶点色 R）
	float h_m = elev_min_m + hn * (elev_max_m - elev_min_m);

	// 多方向晕渲：以法线对两光源求点积（白模要留出暗部层次，避免暖光下糊成一片奶油色）
	vec3 n = normalize(NORMAL);
	float lam = dot(n, normalize(light_main));
	float fill = dot(n, normalize(light_fill));
	float shade = 0.38 + 0.50 * max(lam, 0.0) + 0.16 * max(fill, 0.0);
	// 坡度明暗：越陡越暗（坡面向下的自遮蔽感，白模的“山形”主要靠这一项）
	float slope = clamp(1.0 - n.y, 0.0, 1.0);
	shade *= (1.0 - 0.26 * slope);

	// 白模底色：极轻的高程过渡
	vec3 terr = mix(c_low, c_mid, smoothstep(0.05, 0.42, hn));
	terr = mix(terr, c_high, smoothstep(0.42, 0.78, hn));
	terr = mix(terr, c_peak, smoothstep(0.78, 0.99, hn));

	// 等高线（真实米）：比旧版更淡，只做地形“骨架线”提示，不抢省界与路线
	float minor = band_line(h_m, contour_minor, 5.0);
	float major = band_line(h_m, contour_major, 9.0);
	float contour_vis = step(0.35, growth);
	terr = mix(terr, contour_col, minor * 0.07 * contour_vis);
	terr = mix(terr, contour_col, major * 0.16 * contour_vis);

	// 地形着色随生长增强（纸面阶段不做山体明暗）
	terr *= shade * mix(0.85, 1.0, growth);

	// 关注地点高亮（朱砂金环，混色而非加色，避免在白模上直接过曝成白圈）
	if (highlight_active > 0.5) {
		float d = distance(UV, highlight_uv);
		float ring = exp(-pow((d - 0.055) / 0.011, 2.0));
		float pulse = 0.75 + 0.25 * sin(TIME * 4.0);
		terr = mix(terr, vec3(0.95, 0.64, 0.16), clamp(ring * pulse * 0.92, 0.0, 1.0));
	}

	// 纸纹/地图线条渐隐
	vec4 paper = texture(map_tex, UV);
	vec3 col = mix(terr, paper.rgb, paper_mix);

	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.98, growth);
	METALLIC = 0.0;
	SPECULAR = 0.18;
}