extends CharacterBody3D

# Emesso quando il lavoratore viene convinto (HP a zero), non quando arriva al target.
signal defeated(enemy: Node, stats: EnemyStats)
# Emesso quando il lavoratore entra in sede (target): da quel momento lavora.
signal arrived(enemy: Node, stats: EnemyStats)

## Tipo di lavoratore. Se assegnato, sovrascrive vita, movimento e quota sindacale.
@export var stats: EnemyStats

@onready var anim_player: AnimationPlayer = $AnimationPlayer


# Velocità massima e regolarizzazione di accelerazione e sterzata.
@export var move_speed: float = 3.0
@export var acceleration: float = 12.0
@export var turn_speed_degrees: float = 240.0
@export_range(0.0, 0.5, 0.01) var crowd_variation: float = 0.16
@export_range(0.0, 2.0, 0.05) var crowd_variation_frequency: float = 0.45
@export var stuck_timeout: float = 5.0
@export var minimum_progress_distance: float = 0.25
@export var recovery_duration: float = 1.2
@export var max_health: float = 100.0
## Usata solo se `stats` è vuoto.
@export var union_dues: int = 10
## Euro persi dall'azienda al secondo finché non è al lavoro. Usata solo se `stats` è vuoto.
@export var productivity_per_second: float = 100.0

#SOUNDS
@export var damage_sfx_pool: Array[AudioStream] = []
@export var damage_sfx_cooldown: float = 0.08
@export var damage_pitch_jitter: float = 0.08
@export var sfx_bus_name: String = "SFX"
@onready var _damage_sfx_player: AudioStreamPlayer3D = get_node_or_null("DamageSfxPlayer3D")
var _last_damage_sfx_index: int = -1
var _damage_sfx_timer: float = 0.0
#--------

var current_health: float
# Rallentamenti attivi: id della sorgente -> frazione (0.25 = -25%).
# Non si sommano: vale il più forte.
var _slows := {}
var _speed_multiplier := 1.0
var _debug_health_bar_enabled := false
var _health_bar_root: Node3D
var _health_bar_fill: MeshInstance3D
var _health_bar_fill_mesh: BoxMesh

# Riferimenti al campo di flusso e alla forma che determina il despawn.
var _flow_field: Node
var _field_revision := -1
var _move_direction := Vector3.ZERO
var _target_position := Vector3.ZERO
var _target_shape: CollisionShape3D
# Tutte le forme in cui il lavoratore può entrare (più target = più sedi).
var _target_shapes: Array[CollisionShape3D] = []
var _wander_phase := 0.0
var _lane_bias := 0.0
var _speed_factor := 1.0
var _elapsed_time := 0.0
var _progress_check_position := Vector3.ZERO
var _stuck_check_timer := 0.0
var _recovery_timer := 0.0
var _recovery_direction := Vector3.ZERO


# Assegna a ogni nemico una lieve variazione individuale di traiettoria e velocità.
func _ready() -> void:
	add_to_group("enemies")
	_apply_stats()
	current_health = max_health
	_wander_phase = randf_range(0.0, TAU)
	_lane_bias = randf_range(-crowd_variation, crowd_variation)
	_speed_factor = randf_range(0.92, 1.08)
	_progress_check_position = global_position
	anim_player.get_animation("walking").loop_mode = Animation.LOOP_LINEAR
	anim_player.play("walking")

	# Offset temporale casuale
	var random_offset = randf_range(0.0, 1.1)
	anim_player.seek(random_offset, true)
	_update_health_bar()
	
	if _damage_sfx_player == null:
		_damage_sfx_player = AudioStreamPlayer3D.new()
		_damage_sfx_player.name = "DamageSfxPlayer3D"
		add_child(_damage_sfx_player)
	_damage_sfx_player.bus = sfx_bus_name


# Consente al MatchController di attivare la visualizzazione sugli enemy generati.
func set_debug_health_bar_enabled(enabled: bool) -> void:
	_debug_health_bar_enabled = enabled
	if enabled and not is_instance_valid(_health_bar_root):
		_create_health_bar()
	if is_instance_valid(_health_bar_root):
		_health_bar_root.visible = enabled
	_update_health_bar()


## Rallenta il nemico finché la sorgente non chiama remove_slow (es. Volantinatore).
func apply_slow(source: Object, amount: float) -> void:
	_slows[source.get_instance_id()] = clampf(amount, 0.0, 0.95)
	_update_speed_multiplier()


func remove_slow(source: Object) -> void:
	_slows.erase(source.get_instance_id())
	_update_speed_multiplier()


func get_speed_multiplier() -> float:
	return _speed_multiplier


func _update_speed_multiplier() -> void:
	var strongest := 0.0
	for amount in _slows.values():
		strongest = maxf(strongest, amount)
	_speed_multiplier = 1.0 - strongest
	# Anche la camminata rallenta, così l'effetto si vede.
	if anim_player:
		anim_player.speed_scale = _speed_multiplier


# Applica danno e rimuove il nemico quando gli HP arrivano a zero.
func take_damage(amount: float) -> void:
	if amount <= 0.0 or current_health <= 0.0:
		return
	current_health = maxf(0.0, current_health - amount)
	_play_damage_sound()
	_update_health_bar()
	if current_health <= 0.0:
		_die()

func _play_damage_sound() -> void:
	if damage_sfx_pool.is_empty() or _damage_sfx_player == null:
		return
	if _damage_sfx_timer > 0.0:
		return

	var next_index := randi() % damage_sfx_pool.size()
	if damage_sfx_pool.size() > 1 and next_index == _last_damage_sfx_index:
		next_index = (next_index + 1) % damage_sfx_pool.size()

	_last_damage_sfx_index = next_index
	_damage_sfx_player.stream = damage_sfx_pool[next_index]
	_damage_sfx_player.pitch_scale = randf_range(1.0 - damage_pitch_jitter, 1.0 + damage_pitch_jitter)
	_damage_sfx_player.play()
	_damage_sfx_timer = damage_sfx_cooldown

# Il lavoratore è convinto: versa la quota sindacale ed esce di scena.
func _die() -> void:
	GameController.add_union_funds(union_dues)
	defeated.emit(self, stats)
	queue_free()


# Copia le statistiche del tipo sulle variabili usate dal movimento.
func _apply_stats() -> void:
	if stats == null:
		return
	max_health = stats.max_health
	move_speed = stats.move_speed
	acceleration = stats.acceleration
	turn_speed_degrees = stats.turn_speed_degrees
	union_dues = stats.union_dues
	productivity_per_second = stats.productivity_per_second
	var skeleton := get_node_or_null("Skeleton3D") as Node3D
	if skeleton:
		skeleton.scale *= stats.model_scale
	# Mostra solo il modello scelto dalla risorsa (Aspetto -> Models).
	var chosen := stats.pick_model_node()
	for model_name in EnemyStats.MODEL_NODES:
		var model := get_node_or_null("Skeleton3D/" + model_name) as MeshInstance3D
		if model:
			model.visible = model_name == chosen
	var mesh := get_node_or_null("Skeleton3D/" + chosen) as MeshInstance3D
	if mesh and stats.tint != Color.WHITE:
		var base := mesh.get_active_material(0) as StandardMaterial3D
		if base:
			var tinted := base.duplicate() as StandardMaterial3D
			tinted.albedo_color = base.albedo_color * stats.tint
			mesh.material_override = tinted


func _create_health_bar() -> void:
	_health_bar_root = Node3D.new()
	_health_bar_root.name = "DebugHealthBar"
	_health_bar_root.position = Vector3(0.0, 2.0, 0.0)
	_health_bar_root.visible = _debug_health_bar_enabled
	add_child(_health_bar_root)

	var background := MeshInstance3D.new()
	var background_mesh := BoxMesh.new()
	background_mesh.size = Vector3(0.8, 0.08, 0.025)
	background.mesh = background_mesh
	background.material_override = _make_health_bar_material(Color(0.12, 0.12, 0.12, 0.9))
	_health_bar_root.add_child(background)

	_health_bar_fill = MeshInstance3D.new()
	_health_bar_fill_mesh = BoxMesh.new()
	_health_bar_fill_mesh.size = Vector3(0.8, 0.08, 0.03)
	_health_bar_fill.mesh = _health_bar_fill_mesh
	_health_bar_fill.material_override = _make_health_bar_material(Color(0.2, 0.9, 0.25, 1.0))
	_health_bar_root.add_child(_health_bar_fill)


func _make_health_bar_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	return material


func _update_health_bar() -> void:
	if not is_instance_valid(_health_bar_fill):
		return
	var ratio := clampf(current_health / maxf(max_health, 0.001), 0.0, 1.0)
	var fill_width := 0.8 * ratio
	_health_bar_fill_mesh.size.x = fill_width
	_health_bar_fill.position.x = -0.4 + fill_width * 0.5

# Salva la posizione del target; utile anche se il nodo target si muove.
func set_target_position(position: Vector3) -> void:
	_target_position = position


# Salva la CollisionShape del target usata per verificare l'ingresso nel volume.
func set_target_shape(shape: CollisionShape3D) -> void:
	_target_shape = shape
	_target_shapes.clear()
	if shape:
		_target_shapes.append(shape)


## Più target: il lavoratore "arriva" entrando in una qualsiasi di queste forme.
func set_target_shapes(shapes: Array[CollisionShape3D]) -> void:
	_target_shapes = shapes.duplicate()
	_target_shape = shapes[0] if not shapes.is_empty() else null


# Collega il nemico al gestore che fornisce le direzioni del campo condiviso.
func set_flow_field(flow_field: Node, revision: int) -> void:
	_flow_field = flow_field
	_field_revision = revision


# A ogni frame fisico controlla il target e muove l'enemy lungo il campo.
func _physics_process(delta: float) -> void:
	_elapsed_time += delta
	# Durante il recupero arretra brevemente e poi riprende il flow field.
	if _recovery_timer > 0.0:
		_recovery_timer = maxf(0.0, _recovery_timer - delta)
		_move_recovery_direction(delta)
		if _recovery_timer == 0.0:
			_stuck_check_timer = 0.0
			_progress_check_position = global_position
		return
	# Rimuove l'istanza non appena il centro entra nella forma del target.
	if _is_inside_any_target():
		set_physics_process(false)
		arrived.emit(self, stats)
		queue_free()
		return
	
	#cooldown timer per sfx
	if _damage_sfx_timer > 0.0:
		_damage_sfx_timer = maxf(0.0, _damage_sfx_timer - delta)

	# Se il campo non è disponibile, rallenta dolcemente fino a fermarsi.
	if not is_instance_valid(_flow_field):
		velocity = velocity.move_toward(Vector3.ZERO, acceleration * delta)
		move_and_slide()
		return

	var direction: Vector3 = _flow_field.get_flow_direction(global_position)
	if direction.length_squared() < 0.0001:
		velocity = velocity.move_toward(Vector3.ZERO, acceleration * delta)
		move_and_slide()
		return

	# Il movimento avviene sul piano X/Z; ignora la componente verticale.
	direction.y = 0.0
	direction = direction.normalized()
	_check_for_stuck(delta, direction)
	if _recovery_timer > 0.0:
		_move_recovery_direction(delta)
		return
	# Applica un piccolo scostamento laterale, diverso per ogni istanza.
	# La sinusoide lenta evita cambi casuali bruschi da un frame al successivo.
	var lateral := Vector3(-direction.z, 0.0, direction.x)
	var sway := sin(_elapsed_time * crowd_variation_frequency + _wander_phase) * crowd_variation
	direction = (direction + lateral * (sway + _lane_bias)).normalized()
	if _move_direction.length_squared() < 0.0001:
		_move_direction = direction
	else:
		# Limita la rotazione per evitare cambi istantanei di direzione.
		var max_turn := deg_to_rad(turn_speed_degrees) * delta
		var current_angle := atan2(_move_direction.z, _move_direction.x)
		var target_angle := atan2(direction.z, direction.x)
		var angle_delta := wrapf(target_angle - current_angle, -PI, PI)
		var smoothed_angle := current_angle + clampf(angle_delta, -max_turn, max_turn)
		_move_direction = Vector3(cos(smoothed_angle), 0.0, sin(smoothed_angle))

	# Avvicina gradualmente la velocità attuale a quella desiderata.
	var desired_velocity := _move_direction * move_speed * _speed_factor * _speed_multiplier
	velocity.x = move_toward(velocity.x, desired_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, desired_velocity.z, acceleration * delta)
	look_at(global_position + _move_direction, Vector3.UP)
	move_and_slide()


# Controlla ogni cinque secondi se il nemico ha fatto abbastanza progressi.
func _check_for_stuck(delta: float, desired_direction: Vector3) -> void:
	_stuck_check_timer += delta
	if _stuck_check_timer < stuck_timeout:
		return
	var traveled_distance := global_position.distance_to(_progress_check_position)
	if traveled_distance < minimum_progress_distance:
		_begin_recovery(desired_direction)
	_stuck_check_timer = 0.0
	_progress_check_position = global_position


# Sceglie una direzione all'indietro con una componente laterale casuale.
func _begin_recovery(desired_direction: Vector3) -> void:
	var backward := -desired_direction
	var lateral := Vector3(-desired_direction.z, 0.0, desired_direction.x)
	_recovery_direction = (backward + lateral * randf_range(-0.7, 0.7)).normalized()
	_recovery_timer = recovery_duration
	_move_direction = _recovery_direction


# Muove il nemico nella direzione di recupero con velocità controllata.
func _move_recovery_direction(delta: float) -> void:
	var recovery_velocity := _recovery_direction * move_speed * 0.75 * _speed_multiplier
	velocity.x = move_toward(velocity.x, recovery_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, recovery_velocity.z, acceleration * delta)
	if _recovery_direction.length_squared() > 0.0001:
		look_at(global_position + _recovery_direction, Vector3.UP)
	move_and_slide()


func _is_inside_any_target() -> bool:
	for shape in _target_shapes:
		if is_instance_valid(shape) and _is_inside_shape(shape):
			return true
	return false


# Verifica se il nemico è dentro una CollisionShape3D di tipo BoxShape3D.
func _is_inside_shape(target_shape: CollisionShape3D) -> bool:
	var box := target_shape.shape as BoxShape3D
	if box == null:
		return false
	# Trasforma il punto del nemico nello spazio locale della forma.
	var local_position := target_shape.global_transform.affine_inverse() * global_position
	var half_size := box.size * 0.5
	return absf(local_position.x) <= half_size.x and absf(local_position.y) <= half_size.y and absf(local_position.z) <= half_size.z
