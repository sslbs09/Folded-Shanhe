class_name ImageIO
extends RefCounted
## CPU image loading in source projects and exported PCKs.
## Terrarium DEMs are data, not display textures: their .import uses Godot's
## "Keep File (exported as is)" so every RGB byte survives export unchanged.
## Do not substitute Texture2D.get_image(): it needs a rendering device and
## imported texture compression can change encoded elevation values.

static func load_image(path: String) -> Image:
	var is_dem := path.get_file().ends_with("_dem.png")
	if FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() > 8:
			var img := Image.new()
			if img.load_png_from_buffer(bytes) == OK and not img.is_empty():
				return img
	if is_dem:
		push_error("DEM raw PNG unavailable: %s. Import as Keep File and re-export; texture readback is not elevation data." % path)
		return null
	# Display images retain the usual resource-remap fallback.
	if ResourceLoader.exists(path):
		var resource: Resource = ResourceLoader.load(path)
		if resource is Image:
			return resource as Image
		if resource is Texture2D:
			var image := (resource as Texture2D).get_image()
			if image != null and not image.is_empty():
				return image
	return null
