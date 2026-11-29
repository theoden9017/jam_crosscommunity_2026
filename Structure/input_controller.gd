extends Node

@export var camera: Camera3D
@export var pan_sensitivity: float = 0.01
@export var smooth_speed: float = 7.0 #Smoot spostamento camrea, più basso = più morbido
@export var pan_limit_bottom: Vector2 = Vector2(-4, 6)
@export var pan_limit_top: Vector2 = Vector2(10, 9)
var _is_panning: bool = false
var _target_position: Vector3

func _ready() -> void:
	if camera != null:
		_target_position = _clamp_to_limits(camera.global_position)

func _unhandled_input(event: InputEvent) -> void:
	if camera == null:
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_is_panning = event.pressed
		if _is_panning:
			_target_position = _clamp_to_limits(camera.global_position)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion and _is_panning:
		_add_pan_delta(event.relative)
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if camera == null:
		return

	var weight := 1.0 - exp(-smooth_speed * delta)
	camera.global_position = camera.global_position.lerp(_target_position, weight)

func _add_pan_delta(mouse_delta: Vector2) -> void:
	var right := camera.global_basis.x
	right.y = 0.0
	if right.length_squared() > 0.001:
		right = right.normalized()

	var forward := -camera.global_basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.001:
		forward = forward.normalized()

	var movement := -right * mouse_delta.x + forward * mouse_delta.y
	_target_position += movement * pan_sensitivity
	_target_position = _clamp_to_limits(_target_position)

func _clamp_to_limits(pos: Vector3) -> Vector3:
	pos.x = clampf(pos.x, pan_limit_bottom.x, pan_limit_top.x)
	pos.z = clampf(pos.z, pan_limit_bottom.y, pan_limit_top.y)
	return pos
	
