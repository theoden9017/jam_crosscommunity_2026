extends Node3D

## Striscione: ostacolo che rallenta i lavoratori dentro la sua area (AreaInfluence).
## Come per il Volantinatore i rallentamenti non si sommano: vale il più forte.

#Sound
@export var place_sfx_pool: Array[AudioStream] = []
@export var place_pitch_jitter: float = 0.06
@export var sfx_bus_name: String = "SFX"
## Evita che il suono parta durante il ripristino strutture a inizio giornata.
@export var play_on_restore: bool = false
@onready var _sfx_player: AudioStreamPlayer3D = get_node_or_null("PlaceSfxPlayer3D")
var _last_sfx_index: int = -1
#------

## Frazione di velocità tolta (0.1 = -10%).
@export_range(0.0, 0.9, 0.05) var slow_amount: float = 0.1

@onready var influence_area: Area3D = $AreaInfluence

# Corpi rallentati da questo Striscione (instance_id -> true).
var _slowed: Dictionary = {}


func _ready() -> void:
	influence_area.body_entered.connect(_on_body_entered)
	influence_area.body_exited.connect(_on_body_exited)
	
	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer3D.new()
		_sfx_player.name = "PlaceSfxPlayer3D"
		add_child(_sfx_player)
	_sfx_player.bus = sfx_bus_name

func play_place_sfx() -> void:
	if place_sfx_pool.is_empty() or _sfx_player == null:
		return

	var next_index := randi() % place_sfx_pool.size()
	if place_sfx_pool.size() > 1 and next_index == _last_sfx_index:
		next_index = (next_index + 1) % place_sfx_pool.size()

	_last_sfx_index = next_index
	_sfx_player.stream = place_sfx_pool[next_index]
	_sfx_player.pitch_scale = randf_range(1.0 - place_pitch_jitter, 1.0 + place_pitch_jitter)
	_sfx_player.play()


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
