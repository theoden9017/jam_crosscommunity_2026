extends AimingUnit

## Volantinatore: non fa danno, rallenta i lavoratori che passano nella sua area
## (tutto intorno a sé) e si gira verso di loro.
## Più Volantinatori sovrapposti non si sommano: vale il rallentamento più forte.

## Frazione di velocità tolta (0.25 = -25%).
@export_range(0.0, 0.9, 0.05) var slow_amount: float = 0.25

## Se vero lancia volantini sempre; se falso solo quando ha un lavoratore nell'area.
@export var flyers_always_on: bool = false

#SOuND
@export var flyer_sfx_pool: Array[AudioStream] = []
@export var flyer_sfx_cooldown: float = 0.12
@export var flyer_pitch_jitter: float = 0.06
@export var sfx_bus_name: String = "SFX"
@onready var _sfx_player: AudioStreamPlayer3D = get_node_or_null("FlyerSfxPlayer3D")
var _last_sfx_index: int = -1
var _sfx_cooldown_timer: float = 0.0
#-------

# Corpi rallentati da questo Volantinatore (instance_id -> true).
var _slowed: Dictionary = {}

## Particellare dei volantini (nodo "Volantini" nella scena).
@onready var _flyers: CPUParticles3D = get_node_or_null("Volantini")


func _ready() -> void:
	influence_area.body_entered.connect(_on_body_entered)
	influence_area.body_exited.connect(_on_body_exited)
	
	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer3D.new()
		_sfx_player.name = "FlyerSfxPlayer3D"
		add_child(_sfx_player)
	_sfx_player.bus = sfx_bus_name


func _process(delta: float) -> void:
	if _flyers:
		var active := flyers_always_on or get_target() != null
		if _flyers.emitting != active:
			_flyers.emitting = active
	if _sfx_cooldown_timer > 0.0:
		_sfx_cooldown_timer = maxf(0.0, _sfx_cooldown_timer - delta)


func _on_body_entered(body: Node3D) -> void:
	if body.has_method("apply_slow"):
		body.apply_slow(self, slow_amount)
		_slowed[body.get_instance_id()] = true
		_play_flyer_sfx()


func _on_body_exited(body: Node3D) -> void:
	if _slowed.erase(body.get_instance_id()) and body.has_method("remove_slow"):
		body.remove_slow(self)

func _play_flyer_sfx() -> void:
	if flyer_sfx_pool.is_empty() or _sfx_player == null:
		return
	if _sfx_cooldown_timer > 0.0:
		return

	var next_index := randi() % flyer_sfx_pool.size()
	if flyer_sfx_pool.size() > 1 and next_index == _last_sfx_index:
		next_index = (next_index + 1) % flyer_sfx_pool.size()

	_last_sfx_index = next_index
	_sfx_player.stream = flyer_sfx_pool[next_index]
	_sfx_player.pitch_scale = randf_range(1.0 - flyer_pitch_jitter, 1.0 + flyer_pitch_jitter)
	_sfx_player.play()
	_sfx_cooldown_timer = flyer_sfx_cooldown

# Se il Volantinatore viene rimosso, libera chi stava rallentando.
func _exit_tree() -> void:
	for body_id in _slowed.keys():
		var body := instance_from_id(body_id) as Node
		if is_instance_valid(body) and body.has_method("remove_slow"):
			body.remove_slow(self)
	_slowed.clear()
