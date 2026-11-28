extends AimingUnit

## Strillone: convince i lavoratori (danno al secondo) solo dentro un cono
## davanti a sé, ampio cone_angle_degrees, e si gira verso i lavoratori nell'area.

@export_range(0.0, 100.0, 0.5) var damage_per_second: float = 10.0
## Ampiezza dell'area d'effetto davanti allo Strillone (360 = tutto intorno).
@export_range(10.0, 360.0, 5.0, "suffix:°") var cone_angle_degrees: float = 90.0

# Secondi accumulati nel cono per ogni corpo nell'area (danno a scatti di 1 secondo).
var _damage_timers: Dictionary = {}


func _ready() -> void:
	influence_area.body_entered.connect(_on_body_entered)
	influence_area.body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	for body_id in _damage_timers.keys():
		var body := instance_from_id(body_id) as Node3D
		if not is_instance_valid(body):
			_damage_timers.erase(body_id)
			continue
		# Il tempo conta solo mentre il lavoratore è nel cono.
		if not is_in_cone(body.global_position):
			continue
		var elapsed: float = _damage_timers[body_id] + delta
		while elapsed >= 1.0 and is_instance_valid(body):
			elapsed -= 1.0
			body.call("take_damage", damage_per_second)
		_damage_timers[body_id] = elapsed


## Vero se il punto sta nel cono davanti allo Strillone (distanza esclusa: la decide l'area).
func is_in_cone(world_position: Vector3) -> bool:
	if cone_angle_degrees >= 360.0:
		return true
	var to_point := world_position - global_position
	to_point.y = 0.0
	if to_point.length_squared() < 0.0001:
		return true
	return get_facing().angle_to(to_point.normalized()) <= deg_to_rad(cone_angle_degrees) * 0.5


func _on_body_entered(body: Node3D) -> void:
	if body.has_method("take_damage"):
		_damage_timers[body.get_instance_id()] = 0.0


func _on_body_exited(body: Node3D) -> void:
	_damage_timers.erase(body.get_instance_id())
