class_name Gazebo
extends Node3D

## Gazebo: le unità alleate dentro la sua area (AreaInfluence) attaccano più in fretta.
## Le unità non sono corpi fisici, quindi l'area non le "vede": sono loro a chiedere
## ai Gazebo se la loro posizione è dentro (vedi Gazebo.get_attack_speed_multiplier).
## Più Gazebo sovrapposti non si sommano: vale il bonus più alto.

## Velocità d'attacco aggiuntiva per le unità nell'area (0.2 = +20%).
@export_range(0.0, 3.0, 0.05) var attack_speed_bonus: float = 0.2

#Sound
@export var place_sfx_pool: Array[AudioStream] = []
@export var place_pitch_jitter: float = 0.06
@export var sfx_bus_name: String = "SFX"
## Evita che il suono parta durante il ripristino strutture a inizio giornata.
@export var play_on_restore: bool = false
@onready var _sfx_player: AudioStreamPlayer3D = get_node_or_null("PlaceSfxPlayer3D")
var _last_sfx_index: int = -1
#------

const GROUP := "attack_speed_auras"

@onready var influence_area: Area3D = $AreaInfluence


func _ready() -> void:
	add_to_group(GROUP)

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

## Moltiplicatore della velocità d'attacco per un'unità in questa posizione (1 = nessun bonus).
static func get_attack_speed_multiplier(tree: SceneTree, world_position: Vector3) -> float:
	var best := 0.0
	for gazebo in tree.get_nodes_in_group(GROUP):
		# Il fantasma dell'anteprima non è "placeables": non dà bonus.
		if gazebo is Gazebo and gazebo.is_in_group("placeables") and gazebo.contains(world_position):
			best = maxf(best, gazebo.attack_speed_bonus)
	return 1.0 + best


## Vero se il punto (sul piano XZ) sta dentro una delle forme di AreaInfluence.
func contains(world_position: Vector3) -> bool:
	for child in influence_area.get_children():
		var collision := child as CollisionShape3D
		if collision == null or collision.shape == null or collision.disabled:
			continue
		var local := collision.global_transform.affine_inverse() * world_position
		var shape := collision.shape
		if shape is SphereShape3D or shape is CylinderShape3D:
			var radius: float = shape.radius
			if Vector2(local.x, local.z).length() <= radius:
				return true
		elif shape is BoxShape3D:
			var half: Vector3 = (shape as BoxShape3D).size * 0.5
			if absf(local.x) <= half.x and absf(local.z) <= half.z:
				return true
	return false
