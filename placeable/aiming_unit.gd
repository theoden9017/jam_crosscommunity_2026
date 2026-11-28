class_name AimingUnit
extends Node3D

## Base per le unità che si girano verso i lavoratori nella loro area (AreaInfluence).
## Sceglie un bersaglio a caso tra quelli nell'area e lo cambia ogni retarget_interval
## secondi; se il bersaglio esce dall'area o viene convinto, ne sceglie subito un altro.
## Senza bersagli resta girata dove guardava.

## Secondi dopo cui scegliere un nuovo bersaglio a caso.
@export_range(0.5, 30.0, 0.5, "suffix:s") var retarget_interval: float = 5.0
## Velocità di rotazione verso il bersaglio.
@export_range(30.0, 1440.0, 10.0, "suffix:°/s") var turn_speed_degrees: float = 270.0
## Correzione se il modello non guarda verso -Z (il "davanti" di Godot).
@export_range(-180.0, 180.0, 1.0, "suffix:°") var model_forward_offset_degrees: float = 0.0

@onready var influence_area: Area3D = $AreaInfluence

# Non tipizzato: quando il lavoratore viene convinto il nodo viene liberato, e un
# riferimento liberato non può essere passato a parametri tipizzati.
var _target = null
var _retarget_timer := 0.0


## Il bersaglio attuale (null se non c'è nessuno nell'area).
func get_target() -> Node3D:
	return _target if is_instance_valid(_target) else null


## Direzione in cui l'unità guarda, sul piano XZ.
func get_facing() -> Vector3:
	var yaw := rotation.y + deg_to_rad(model_forward_offset_degrees)
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func _physics_process(delta: float) -> void:
	_update_target(delta)
	_turn_towards_target(delta)


func _update_target(delta: float) -> void:
	_retarget_timer -= delta
	var target_lost := not _is_valid_target(_target)
	if target_lost or _retarget_timer <= 0.0:
		var candidates := _get_targets_in_area()
		# Allo scadere del tempo cambia davvero bersaglio, se ce n'è un altro.
		if not target_lost and candidates.size() > 1:
			candidates.erase(_target)
		_target = candidates.pick_random() if not candidates.is_empty() else null
		_retarget_timer = retarget_interval


func _turn_towards_target(delta: float) -> void:
	if not is_instance_valid(_target):
		return
	var to_target: Vector3 = _target.global_position - global_position
	to_target.y = 0.0
	if to_target.length_squared() < 0.0001:
		return
	var desired := atan2(-to_target.x, -to_target.z) - deg_to_rad(model_forward_offset_degrees)
	var step := deg_to_rad(turn_speed_degrees) * delta
	rotation.y = rotation.y + clampf(wrapf(desired - rotation.y, -PI, PI), -step, step)


func _get_targets_in_area() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for body in influence_area.get_overlapping_bodies():
		if _is_valid_target(body):
			result.append(body)
	return result


func _is_valid_target(body) -> bool:
	return is_instance_valid(body) and body.is_in_group("enemies") \
		and body.is_inside_tree() and influence_area.overlaps_body(body) \
		and body.get("current_health") != null and body.current_health > 0.0
