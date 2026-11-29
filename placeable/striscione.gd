extends Node3D

## Striscione: ostacolo che rallenta i lavoratori dentro la sua area (AreaInfluence).
## Come per il Volantinatore i rallentamenti non si sommano: vale il più forte.

## Frazione di velocità tolta (0.1 = -10%).
@export_range(0.0, 0.9, 0.05) var slow_amount: float = 0.1

@onready var influence_area: Area3D = $AreaInfluence

# Corpi rallentati da questo Striscione (instance_id -> true).
var _slowed: Dictionary = {}


func _ready() -> void:
	influence_area.body_entered.connect(_on_body_entered)
	influence_area.body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body.has_method("apply_slow"):
		body.apply_slow(self, slow_amount)
		_slowed[body.get_instance_id()] = true


func _on_body_exited(body: Node3D) -> void:
	if _slowed.erase(body.get_instance_id()) and body.has_method("remove_slow"):
		body.remove_slow(self)


# Se lo Striscione viene rimosso, libera chi stava rallentando.
func _exit_tree() -> void:
	for body_id in _slowed.keys():
		var body := instance_from_id(body_id) as Node
		if is_instance_valid(body) and body.has_method("remove_slow"):
			body.remove_slow(self)
	_slowed.clear()
