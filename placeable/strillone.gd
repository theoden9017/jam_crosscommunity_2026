extends AimingUnit

## Strillone: convince i lavoratori (danno al secondo) solo dentro un cono
## davanti a sé, ampio cone_angle_degrees, e si gira verso i lavoratori nell'area.

@export_range(0.0, 100.0, 0.5) var damage_per_second: float = 10.0
## Ampiezza dell'area d'effetto davanti allo Strillone (360 = tutto intorno).
@export_range(10.0, 360.0, 5.0, "suffix:°") var cone_angle_degrees: float = 90.0

#SOUND
@export var shout_sfx_pool: Array[AudioStream] = []
@export var shout_pitch_jitter: float = 0.06
@export var sfx_bus_name: String = "SFX"
@onready var _sfx_player: AudioStreamPlayer3D = get_node_or_null("ShoutSfxPlayer3D")
var _last_sfx_index: int = -1
#-----

# Secondi accumulati nel cono per ogni corpo nell'area (danno a scatti di 1 secondo).
var _damage_timers: Dictionary = {}


func _ready() -> void:
	influence_area.body_entered.connect(_on_body_entered)
	influence_area.body_exited.connect(_on_body_exited)
	
	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer3D.new()
		_sfx_player.name = "ShoutSfxPlayer3D"
		add_child(_sfx_player)
	_sfx_player.bus = sfx_bus_name


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var dealt_tick_damage := false
	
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
			dealt_tick_damage = true
		_damage_timers[body_id] = elapsed
	
	if dealt_tick_damage and damage_per_second > 0.0:
		_play_shout_sfx()

func _play_shout_sfx() -> void:
	if shout_sfx_pool.is_empty() or _sfx_player == null:
		return

	var next_index := randi() % shout_sfx_pool.size()
	if shout_sfx_pool.size() > 1 and next_index == _last_sfx_index:
		next_index = (next_index + 1) % shout_sfx_pool.size()

	_last_sfx_index = next_index
	_sfx_player.stream = shout_sfx_pool[next_index]
	_sfx_player.pitch_scale = randf_range(1.0 - shout_pitch_jitter, 1.0 + shout_pitch_jitter)
	_sfx_player.play()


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
