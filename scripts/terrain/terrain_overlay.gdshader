shader_type spatial;
// V19 桌 B 三维军事沙盘着色器：同一张纸长出山河。
//   - vertex：growth 控制顶点 y 从纸面高度连续生长到地形高度（同网格同一套顶点）
//   - fragment：多方向晕渲 + 高程分层设色 + 坡度明暗 + 基于真实米数的等高线
//   - paper_mix：纸纹/地图线条与地形色之间的渐隐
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

// ---- 高程分层设色（暖赭/橄榄地形，与夜间档案室协调）----
uniform vec3 c_low    : source_color = vec3(0.20, 0.22, 0.13); // 河谷低地（深橄榄）
uniform vec3 c_mid    : source_color = vec3(0.34, 0.31, 0.17); // 中山坡（橄榄）
uniform vec3 c_high   : source_color = vec3(0.50, 0.41, 0.24); // 高坡（暖赭）
uniform vec3 c_peak   : source_color = vec3(0.60, 0.55, 0.44); // 山顶岩面
uniform vec3 contour_col : source_color = vec3(0.20, 0.16, 0.10);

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

	// 多方向晕渲：以法线对两光源求点积
	vec3 n = normalize(NORMAL);
	float lam = dot(n, normalize(light_main));
	float fill = dot(n, normalize(light_fill));
	float shade = 0.42 + 0.62 * max(lam, 0.0) + 0.22 * max(fill, 0.0);
	// 坡度明暗：越陡越暗（坡面向下的自遮蔽感）
	float slope = clamp(1.0 - n.y, 0.0, 1.0);
	shade *= (1.0 - 0.30 * slope);

	// 高程分层设色
	vec3 terr = mix(c_low, c_mid, smoothstep(0.05, 0.42, hn));
	terr = mix(terr, c_high, smoothstep(0.42, 0.78, hn));
	terr = mix(terr, c_peak, smoothstep(0.78, 0.99, hn));

	// 等高线（真实米）：次线细、主线粗，仅在生长完成后显形
	float minor = band_line(h_m, contour_minor, 6.0);
	float major = band_line(h_m, contour_major, 11.0);
	float contour_vis = step(0.35, growth);
	terr = mix(terr, contour_col, minor * 0.22 * contour_vis);
	terr = mix(terr, contour_col, major * 0.42 * contour_vis);

	// 地形着色随生长增强（纸面阶段不做山体明暗）
	terr *= shade * mix(0.85, 1.05, growth);

	// 关注地点高亮（黄铜色呼吸环）
	if (highlight_active > 0.5) {
		float d = distance(UV, highlight_uv);
		float ring = exp(-pow((d - 0.055) / 0.011, 2.0));
		float pulse = 0.75 + 0.25 * sin(TIME * 4.0);
		terr += vec3(0.98, 0.74, 0.22) * ring * pulse * 1.4;
	}

	// 纸纹/地图线条渐隐
	vec4 paper = texture(map_tex, UV);
	vec3 col = mix(terr, paper.rgb, paper_mix);

	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.98, growth);
	METALLIC = 0.0;
	SPECULAR = 0.22;
}
