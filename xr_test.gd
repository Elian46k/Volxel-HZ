extends Node3D
# Arranque minimo de OpenXR. Sin visor, la escena se ve en la ventana normal.


func _ready() -> void:
	var xr := XRServer.find_interface("OpenXR")
	if xr == null or not xr.is_initialized():
		push_warning("OpenXR no inicializado: se muestra la escena sin XR.")
		return

	# OpenXR marca el ritmo de cuadros, no el monitor.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true
	print("OpenXR inicializado.")
