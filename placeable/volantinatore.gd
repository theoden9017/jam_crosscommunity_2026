extends AimingUnit

## Volantinatore: non fa danno, rallenta i lavoratori che passano nella sua area
## (tutto intorno a sé) e si gira verso di loro.
## Più Volantinatori sovrapposti non si sommano: vale il rallentamento più forte.

## Frazione di velocità tolta (0.25 = -25%).
@export_range(0.0, 0.9, 0.05) var slow_amount: float = 0.25

# Corpi rallentati da questo Volantinatore (instance_id -> true).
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


# Se il Volantinatore viene rimosso, libera chi stava rallentando.
func _exit_tree() -> void:
	for body_id in _slowed.keys():
		var body := instance_from_id(body_id) as Node
		if is_instance_valid(body) and body.has_method("remove_slow"):
			body.remove_slow(self)
	_slowed.clear()
