extends SceneTree

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(1)
		return
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_line(Engine.get_license_text())
	for component in Engine.get_copyright_info():
		file.store_line(str(component.name))
		for part in component.parts:
			file.store_line("\n".join(part.copyright))
			file.store_line(str(part.license))
	var licenses := Engine.get_license_info()
	for key in licenses:
		file.store_line(str(key))
		file.store_line(str(licenses[key]))
	file.close()
	quit()
