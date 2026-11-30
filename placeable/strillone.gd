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
@export_group("Upgrade 1")
@export_range(0.0, 100.0, 0.5) var upgrade1_damage_per_second: float = 15.0
@export_range(10.0, 360.0, 5.0, "suffix:°") var upgrade1_cone_angle_degrees: float = 120.0
@export_group("Upgrade 2")
@export_range(0.0, 100.0, 0.5) var upgrade2_damage_per_second: float = 22.0
@export_range(10.0, 360.0, 5.0, "suffix:°") var upgrade2_cone_angle_degrees: float = 150.0
@export_group("")

## Skin per livello (nodi sotto Skeleton3D): 0 = base, 1 = upgrade, 2 = upgrade2.
const SKIN_NODES: Array[String] = ["base", "upgrade", "upgrade2"]
const MAX_UPGRADE_LEVEL := 2

## Livello di upgrade attuale (0 = base). Si cambia con apply_upgrade_level().
var upgrade_level := 0
# Valori del livello base, presi dall'Inspector all'avvio.
var _base_damage_per_second := 0.0
var _base_cone_angle_degrees := 0.0
var _base_captured := false

# Secondi accumulati nel cono per ogni corpo nell'area (danno a scatti di 1 secondo,
# più frequenti dentro l'area di un Gazebo).
var _damage_timers: Dictionary = {}


func _ready() -> void:
	# Valori, skin e indicatore del livello attuale (anche se impostato prima del _ready).
	apply_upgrade_level(upgrade_level)
	influence_area.body_entered.connect(_on_body_entered)
	influence_area.body_exited.connect(_on_body_exited)
	
	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer3D.new()
		_sfx_player.name = "ShoutSfxPlayer3D"
		add_child(_sfx_player)
	_sfx_player.bus = sfx_bus_name


# ----------------------------------------
# UPGRADE (usato da BlockPlacing: menu contestuale e passaggio tra le giornate)
# ----------------------------------------

func get_max_upgrade_level() -> int:
	return MAX_UPGRADE_LEVEL


## Imposta il livello: valori di danno e cono, skin e indicatore dell'area.
func apply_upgrade_level(level: int) -> void:
	_capture_base_values()
	upgrade_level = clampi(level, 0, MAX_UPGRADE_LEVEL)
	match upgrade_level:
		0:
			damage_per_second = _base_damage_per_second
			cone_angle_degrees = _base_cone_angle_degrees
		1:
			damage_per_second = upgrade1_damage_per_second
			cone_angle_degrees = upgrade1_cone_angle_degrees
		2:
			damage_per_second = upgrade2_damage_per_second
			cone_angle_degrees = upgrade2_cone_angle_degrees
	_show_skin(upgrade_level)
	if has_meta("range_indicator"):
		(get_meta("range_indicator") as RangeIndicator).set_sector_degrees(cone_angle_degrees)


# Salva una volta sola i valori base dell'Inspector, prima di qualsiasi upgrade.
func _capture_base_values() -> void:
	if _base_captured:
		return
	_base_captured = true
	_base_damage_per_second = damage_per_second
	_base_cone_angle_degrees = cone_angle_degrees


## Mostra solo la skin del livello indicato e nasconde le altre.
func _show_skin(level: int) -> void:
	for i in SKIN_NODES.size():
		var skin := get_node_or_null("Skeleton3D/" + SKIN_NODES[i]) as Node3D
		if skin:
			skin.visible = i == level


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var dealt_tick_damage := false
	
	# Un colpo al secondo, più spesso dentro l'area di un Gazebo (bonus velocità d'attacco).
	var attack_interval := 1.0 / Gazebo.get_attack_speed_multiplier(get_tree(), global_position)
	for body_id in _damage_timers.keys():
		var body := instance_from_id(body_id) as Node3D
		if not is_instance_valid(body):
			_damage_timers.erase(body_id)
			continue
		# Il tempo conta solo mentre il lavoratore è nel cono.
		if not is_in_cone(body.global_position):
			continue
		var elapsed: float = _damage_timers[body_id] + delta
		while elapsed >= attack_interval and is_instance_valid(body):
			elapsed -= attack_interval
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
