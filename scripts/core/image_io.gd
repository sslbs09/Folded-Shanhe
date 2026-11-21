class_name ImageIO
extends RefCounted
## V12：导出包内的图像读取。
##
## 背景：`Image.load(ProjectSettings.globalize_path("res://x.png"))` 在导出包（pck）
## 中会失败——res:// 不是真实文件系统路径。这里优先按字节读原始 PNG（需导出时
## 用 include_filter 把 *.png 原样打进包），再退回编辑器/工程内路径，最后退回
## 导入后的 Texture2D。
##
## 用于 DEM（terrarium 编码）时必须读原始字节：导入纹理可能被压缩/量化，
## 会破坏高程值。

static func load_image(path: String) -> Image:
	if FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() > 8:
			var img := Image.new()
			if img.load_png_from_buffer(bytes) == OK:
				return img
	if not OS.has_feature("template"):
		var img2 := Image.new()
		if img2.load(ProjectSettings.globalize_path(path)) == OK:
			return img2
	if ResourceLoader.exists(path):
		var res: Resource = ResourceLoader.load(path)
		if res is Texture2D:
			return (res as Texture2D).get_image()
	return null