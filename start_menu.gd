extends Node3D
# Pantalla de inicio XR. El rayo de los mandos (o el raton en escritorio) se
# convierte en eventos de raton dentro del SubViewport del panel.

const NEXT_SCENE := "res://xr_test.tscn"
const PANEL_DISTANCE := 1.5
const RAY_LENGTH := 3.0
const TRIGGER_ON := 0.6
const TRIGGER_OFF := 0.4
# Separacion entre personajes, en unidades del FBX (antes de escalar).
const CHARACTER_SPACING := 3.8
const OUTSIDE := Vector2(-100, -100)

@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var hands: Array[XRController3D] = [$XROrigin3D/RightHand, $XROrigin3D/LeftHand]
@onready var panel: Node3D = $Panel
@onready var screen: MeshInstance3D = $Panel/Screen
@onready var viewport: SubViewport = $Panel/SubViewport
@onready var scan_button: Button = %ScanButton
@onready var view_button: Button = %ViewButton
@onready var message: Label = %Message

var _xr_active := false
var _active_hand := 0
var _trigger_down: Array[bool] = [false, false]
var _pointer := OUTSIDE
var _pressed := false


func _ready() -> void:
	scan_button.pressed.connect(func() -> void: message.text = "Próximamente")
	view_button.pressed.connect(_open_viewer)
	_arrange_characters()
	_start_xr()


func _start_xr() -> void:
	var xr := XRServer.find_interface("OpenXR")
	if xr == null or not xr.is_initialized():
		push_warning("OpenXR no inicializado: menu en modo escritorio (clic del raton).")
		return

	_xr_active = true
	# OpenXR marca el ritmo de cuadros, no el monitor.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true
	# La altura de los ojos solo se conoce cuando el visor ya esta rastreando.
	xr.session_focussed.connect(_place_panel)
	xr.pose_recentered.connect(_place_panel)


# Coloca el panel a PANEL_DISTANCE frente a la cabeza, a la altura de los ojos.
func _place_panel() -> void:
	for i in 3:
		await get_tree().process_frame
	var head := camera.global_transform
	var forward := -head.basis.z
	forward.y = 0.0
	if forward.length() < 0.01:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	panel.global_position = head.origin + forward * PANEL_DISTANCE
	panel.global_rotation = Vector3(0.0, atan2(-forward.x, -forward.z), 0.0)


func _arrange_characters() -> void:
	var model := $Panel/Characters
	var names := ["Armature", "Armature_001", "Armature_002"]
	for i in names.size():
		var armature: Node3D = model.get_node(names[i])
		armature.position.x = (i - 1) * CHARACTER_SPACING


func _process(_delta: float) -> void:
	if _xr_active:
		_update_hands()


func _update_hands() -> void:
	var hits: Array = [null, null]
	var clicked: Array[bool] = [false, false]
	for i in 2:
		var hand := hands[i]
		var tracked := hand.get_has_tracking_data()
		hand.visible = tracked
		var was_down := _trigger_down[i]
		var threshold := TRIGGER_OFF if was_down else TRIGGER_ON
		_trigger_down[i] = tracked and (
				hand.is_button_pressed("trigger_click") or hand.get_float("trigger") > threshold)
		clicked[i] = _trigger_down[i] and not was_down
		if tracked:
			hits[i] = _intersect(hand.global_position, -hand.global_basis.z)
			_draw_ray(hand, hits[i])

	# Solo un mando controla el cursor: el ultimo que apreto el gatillo,
	# o el otro si el activo no esta apuntando al panel.
	if not _pressed:
		for i in 2:
			if clicked[i]:
				_active_hand = i
		if hits[_active_hand] == null and hits[1 - _active_hand] != null:
			_active_hand = 1 - _active_hand

	var hit = hits[_active_hand]
	_move_pointer(OUTSIDE if hit == null else hit.pixel)
	if clicked[_active_hand] and hit != null:
		_set_pressed(true)
	elif _pressed and not _trigger_down[_active_hand]:
		_set_pressed(false)


func _draw_ray(hand: XRController3D, hit) -> void:
	var length: float = RAY_LENGTH if hit == null else hit.distance
	var ray: MeshInstance3D = hand.get_node("Ray")
	ray.scale.z = length
	ray.position.z = -length / 2.0
	var dot: MeshInstance3D = hand.get_node("Dot")
	dot.visible = hit != null
	dot.position.z = -length


# Devuelve {pixel, distance} si el rayo toca el panel, o null.
func _intersect(origin: Vector3, direction: Vector3):
	var to_local := screen.global_transform.affine_inverse()
	var local_origin := to_local * origin
	var local_direction := to_local.basis * direction.normalized()
	if local_origin.z <= 0.0 or local_direction.z >= 0.0:
		return null
	var distance := -local_origin.z / local_direction.z
	var point := local_origin + local_direction * distance
	var size: Vector2 = (screen.mesh as QuadMesh).size
	var uv := Vector2(point.x / size.x + 0.5, 0.5 - point.y / size.y)
	if not Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv):
		return null
	return {"pixel": uv * Vector2(viewport.size), "distance": distance}


func _unhandled_input(event: InputEvent) -> void:
	if _xr_active or not event is InputEventMouse:
		return
	var cam := get_viewport().get_camera_3d()
	var hit = _intersect(cam.project_ray_origin(event.position), cam.project_ray_normal(event.position))
	_move_pointer(OUTSIDE if hit == null else hit.pixel)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed or hit != null:
			_set_pressed(event.pressed)


func _move_pointer(pixel: Vector2) -> void:
	if pixel.is_equal_approx(_pointer):
		return
	var motion := InputEventMouseMotion.new()
	motion.position = pixel
	motion.global_position = pixel
	motion.relative = pixel - _pointer
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if _pressed else 0
	_pointer = pixel
	viewport.push_input(motion, true)


func _set_pressed(pressed: bool) -> void:
	if pressed == _pressed:
		return
	_pressed = pressed
	var button := InputEventMouseButton.new()
	button.position = _pointer
	button.global_position = _pointer
	button.button_index = MOUSE_BUTTON_LEFT
	button.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	button.pressed = pressed
	viewport.push_input(button, true)


func _open_viewer() -> void:
	# Diferido: no se puede liberar la escena mientras procesa la entrada del boton.
	_change_to_viewer.call_deferred()


func _change_to_viewer() -> void:
	var packed := load(NEXT_SCENE) as PackedScene
	if packed == null:
		message.text = "No se pudo abrir la escena"
		return
	var scene := packed.instantiate()
	if scene.find_children("*", "Camera3D", true, false).is_empty():
		_add_fallback_view(scene)
	var tree := get_tree()
	tree.root.add_child(scene)
	tree.current_scene = scene
	queue_free()


# Si la escena destino no trae camara, se agrega una solo en memoria para poder
# verla. El archivo .tscn no se modifica.
func _add_fallback_view(scene: Node) -> void:
	push_warning("%s no tiene camara: se agrega una vista provisional." % NEXT_SCENE)
	var origin := XROrigin3D.new()
	origin.position = Vector3(0.0, 0.0, 6.0)
	var view := XRCamera3D.new()
	view.position.y = 1.6
	origin.add_child(view)
	scene.add_child(origin)
	if scene.find_children("*", "DirectionalLight3D", true, false).is_empty():
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-40.0, 30.0, 0.0)
		scene.add_child(light)
