class_name AimingUnit
extends Node3D

## Base per le unità che si girano verso i lavoratori nella loro area (AreaInfluence).
## Il comportamento dipende da aim_mode (si cambia dal menu contestuale):
## - RANDOM: bersaglio a caso, cambiato ogni retarget_interval secondi o appena
##   esce dall'area / viene convinto;
## - WEAKEST: sempre il lavoratore con meno vita nell'area;
## - FIXED: non mira e non si gira, resta con la rotazione che ha.
## Senza bersagli resta girata dove guardava.

enum AimMode { RANDOM, WEAKEST, FIXED }
## Nomi delle modalità nel menu contestuale, nello stesso ordine di AimMode.
const AIM_MODE_LABELS: Array[String] = ["Mira casuale", "Mira il più debole", "Posizione fissa"]

## Come sceglie il bersaglio.
@export var aim_mode: AimMode = AimMode.RANDOM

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


## Cambia modalità di mira. In FIXED l'unità resta girata dove guarda ora.
func set_aim_mode(mode: int) -> void:
	aim_mode = clampi(mode, 0, AimMode.size() - 1) as AimMode
	_target = null
	_retarget_timer = 0.0


## Il bersaglio attuale (null se non c'è nessuno nell'area).
func get_target() -> Node3D:
	return _target if is_instance_valid(_target) else null


## Direzione in cui l'unità guarda, sul piano XZ.
func get_facing() -> Vector3:
	var yaw := rotation.y + deg_to_rad(model_forward_offset_degrees)
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func _physics_process(delta: float) -> void:
	if aim_mode == AimMode.FIXED:
		_target = null
		return
	_update_target(delta)
	_turn_towards_target(delta)


func _update_target(delta: float) -> void:
	if aim_mode == AimMode.WEAKEST:
		_target = _get_weakest_target()
		return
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


# Il lavoratore con meno vita nell'area; a parità resta su quello attuale (niente scatti).
func _get_weakest_target() -> Node3D:
	var best: Node3D = _target if _is_valid_target(_target) else null
	var best_health: float = best.current_health if best else INF
	for body in _get_targets_in_area():
		if body.current_health < best_health:
			best = body
			best_health = body.current_health
	return best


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
