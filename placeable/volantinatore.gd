extends AimingUnit

## Volantinatore: non fa danno, rallenta i lavoratori che passano nel cono davanti
## a sé, ampio cone_angle_degrees, e si gira verso i lavoratori nell'area.
## Più Volantinatori sovrapposti non si sommano: vale il rallentamento più forte.

## Frazione di velocità tolta (0.25 = -25%).
@export_range(0.0, 0.9, 0.05) var slow_amount: float = 0.25
## Ampiezza dell'area d'effetto davanti al Volantinatore (360 = tutto intorno).
@export_range(10.0, 360.0, 5.0, "suffix:°") var cone_angle_degrees: float = 90.0

## Se vero lancia volantini sempre; se falso solo quando sta rallentando qualcuno.
@export var flyers_always_on: bool = false
## Volantini per ogni 90° di cono: più l'area è ampia, più volantini lancia.
@export_range(1, 60, 1) var flyers_per_90_degrees: int = 10
## Spinta verso l'alto dei volantini rispetto a quella in avanti.
@export_range(0.0, 2.0, 0.05) var flyers_lift: float = 0.5

#SOuND
@export var flyer_sfx_pool: Array[AudioStream] = []
@export var flyer_sfx_cooldown: float = 0.12
@export var flyer_pitch_jitter: float = 0.06
@export var sfx_bus_name: String = "SFX"
@onready var _sfx_player: AudioStreamPlayer3D = get_node_or_null("FlyerSfxPlayer3D")
var _last_sfx_index: int = -1
var _sfx_cooldown_timer: float = 0.0
#-------

@export_group("Upgrade 1")
@export_range(0.0, 0.9, 0.05) var upgrade1_slow_amount: float = 0.25
@export_range(10.0, 360.0, 5.0, "suffix:°") var upgrade1_cone_angle_degrees: float = 180.0
## Modello del livello 1: serve un MeshInstance3D con lo scheletro mixamo.
## Se sotto Skeleton3D c'è già un nodo "upgrade" viene usato quello.
@export var upgrade1_model: PackedScene = preload("res://Assets/Mesh/Characters/T-PoseVolantini.fbx")
@export_group("Upgrade 2")
@export_range(0.0, 0.9, 0.05) var upgrade2_slow_amount: float = 0.3
@export_range(10.0, 360.0, 5.0, "suffix:°") var upgrade2_cone_angle_degrees: float = 270.0
## Modello del livello 2 (o nodo "upgrade2" sotto Skeleton3D).
@export var upgrade2_model: PackedScene = preload("res://Assets/Mesh/Characters/T-PoseVolantini.fbx")
## Scala del modello al livello 2 (come lo Strillone, che all'ultimo livello è più grande).
@export_range(0.5, 3.0, 0.05) var upgrade2_model_scale: float = 1.5
@export_group("")

## Skin per livello (nodi sotto Skeleton3D): 0 = mesh già presenti nella scena,
## 1 = upgrade, 2 = upgrade2 (creati dai modelli qui sopra se non esistono).
const SKIN_NODES: Array[String] = ["base", "upgrade", "upgrade2"]
const MAX_UPGRADE_LEVEL := 2

## Livello di upgrade attuale (0 = base). Si cambia con apply_upgrade_level().
var upgrade_level := 0
# Valori del livello base, presi dall'Inspector all'avvio.
var _base_slow_amount := 0.0
var _base_cone_angle_degrees := 0.0
var _base_captured := false
var _initialized := false

@onready var _skeleton: Skeleton3D = get_node_or_null("Skeleton3D")
# Mesh del livello base: quelle presenti sotto Skeleton3D nella scena.
var _base_skins: Array[MeshInstance3D] = []

# Corpi nell'area (instance_id -> true): vengono rallentati solo mentre sono nel cono.
var _in_area: Dictionary = {}
# Corpi rallentati da questo Volantinatore (instance_id -> true).
var _slowed: Dictionary = {}

## Particellare dei volantini (nodo "Volantini" nella scena).
@onready var _flyers: CPUParticles3D = get_node_or_null("Volantini")


func _ready() -> void:
	if _skeleton:
		for child in _skeleton.get_children():
			if child is MeshInstance3D and not SKIN_NODES.slice(1).has(String(child.name)):
				_base_skins.append(child)
	_initialized = true
	# Valori, skin, volantini e indicatore del livello attuale (anche se impostato prima del _ready).
	apply_upgrade_level(upgrade_level)

	influence_area.body_entered.connect(_on_body_entered)
	influence_area.body_exited.connect(_on_body_exited)

	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer3D.new()
		_sfx_player.name = "FlyerSfxPlayer3D"
		add_child(_sfx_player)
	_sfx_player.bus = sfx_bus_name


# ----------------------------------------
# UPGRADE (usato da BlockPlacing: menu contestuale e passaggio tra le giornate)
# ----------------------------------------

func get_max_upgrade_level() -> int:
	return MAX_UPGRADE_LEVEL


## Imposta il livello: rallentamento, ampiezza del cono, skin, volantini e indicatore dell'area.
func apply_upgrade_level(level: int) -> void:
	_capture_base_values()
	upgrade_level = clampi(level, 0, MAX_UPGRADE_LEVEL)
	match upgrade_level:
		0:
			slow_amount = _base_slow_amount
			cone_angle_degrees = _base_cone_angle_degrees
		1:
			slow_amount = upgrade1_slow_amount
			cone_angle_degrees = upgrade1_cone_angle_degrees
		2:
			slow_amount = upgrade2_slow_amount
			cone_angle_degrees = upgrade2_cone_angle_degrees
	# Prima del _ready i nodi non ci sono ancora: ci pensa _ready.
	if not _initialized:
		return
	_show_skin(upgrade_level)
	_update_flyers()
	_refresh_slows()
	if has_meta("range_indicator"):
		(get_meta("range_indicator") as RangeIndicator).set_sector_degrees(cone_angle_degrees)


# Salva una volta sola i valori base dell'Inspector, prima di qualsiasi upgrade.
func _capture_base_values() -> void:
	if _base_captured:
		return
	_base_captured = true
	_base_slow_amount = slow_amount
	_base_cone_angle_degrees = cone_angle_degrees


# Dopo un upgrade chi è già rallentato riceve subito il nuovo valore.
func _refresh_slows() -> void:
	for body_id in _slowed.keys():
		var body := instance_from_id(body_id) as Node3D
		if is_instance_valid(body):
			body.apply_slow(self, slow_amount)


## Mostra solo la skin del livello indicato e nasconde le altre.
func _show_skin(level: int) -> void:
	if _skeleton == null:
		return
	var upgrade_shown := false
	for i in range(1, SKIN_NODES.size()):
		var skin := _skeleton.get_node_or_null(SKIN_NODES[i]) as Node3D
		if skin == null and i == level:
			skin = _build_upgrade_skin(i)
		if skin:
			skin.visible = i == level
			upgrade_shown = upgrade_shown or i == level
	# Se il modello dell'upgrade manca resta visibile quello base.
	for skin in _base_skins:
		if is_instance_valid(skin):
			skin.visible = not upgrade_shown


# Crea sotto Skeleton3D la mesh del livello, presa dal modello (es. un .fbx mixamo):
# la Skin lega i vertici alle ossa per nome, così segue l'animazione dello scheletro.
func _build_upgrade_skin(level: int) -> MeshInstance3D:
	var model := upgrade1_model if level == 1 else upgrade2_model
	if model == null:
		return null
	var root := model.instantiate()
	# Preferisce una mesh con Skin (il personaggio) a eventuali mesh statiche.
	var source: MeshInstance3D = root as MeshInstance3D
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var candidate := node as MeshInstance3D
		if candidate.mesh and (source == null or (candidate.skin and source.skin == null)):
			source = candidate
	var skin_node: MeshInstance3D = null
	if source and source.mesh:
		skin_node = MeshInstance3D.new()
		skin_node.name = SKIN_NODES[level]
		skin_node.mesh = source.mesh
		skin_node.skin = source.skin
		# Stessa texture del modello base (atlante TrimCharacter condiviso dai personaggi).
		var base_material := _get_base_material()
		if base_material:
			skin_node.material_override = base_material
		if level == 2:
			skin_node.scale = Vector3.ONE * upgrade2_model_scale
		skin_node.visible = false
		_skeleton.add_child(skin_node)
		skin_node.skeleton = NodePath("..")
	else:
		push_warning("Volantinatore: nessuna mesh trovata in %s." % model.resource_path)
	root.free()
	return skin_node


func _get_base_material() -> Material:
	for skin in _base_skins:
		if is_instance_valid(skin) and skin.mesh and skin.mesh.get_surface_count() > 0:
			return skin.get_active_material(0)
	return null


## Volantini lanciati solo nel cono davanti all'unità, più numerosi se il cono è ampio.
func _update_flyers() -> void:
	if _flyers == null:
		return
	# "Davanti" nello spazio locale dell'unità (il nodo ruota insieme a lei).
	var offset := deg_to_rad(model_forward_offset_degrees)
	var forward := Vector3(-sin(offset), 0.0, -cos(offset))
	_flyers.direction = (forward + Vector3.UP * flyers_lift).normalized()
	# Spread è la metà dell'apertura: 90° di cono = ±45° attorno alla direzione.
	_flyers.spread = clampf(cone_angle_degrees * 0.5, 0.0, 180.0)
	var amount := maxi(1, roundi(flyers_per_90_degrees * cone_angle_degrees / 90.0))
	if _flyers.amount != amount:
		_flyers.amount = amount


# ----------------------------------------
# RALLENTAMENTO
# ----------------------------------------

func _process(delta: float) -> void:
	if _flyers:
		var active := flyers_always_on or not _slowed.is_empty()
		if _flyers.emitting != active:
			_flyers.emitting = active
	if _sfx_cooldown_timer > 0.0:
		_sfx_cooldown_timer = maxf(0.0, _sfx_cooldown_timer - delta)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	# Rallenta chi è nel cono, libera chi ne esce (anche quando l'unità si gira).
	for body_id in _in_area.keys():
		var body := instance_from_id(body_id) as Node3D
		if not is_instance_valid(body):
			_in_area.erase(body_id)
			_slowed.erase(body_id)
			continue
		var inside := is_in_cone(body.global_position)
		if inside and not _slowed.has(body_id):
			body.apply_slow(self, slow_amount)
			_slowed[body_id] = true
			_play_flyer_sfx()
		elif not inside and _slowed.has(body_id):
			body.remove_slow(self)
			_slowed.erase(body_id)


## Vero se il punto sta nel cono davanti al Volantinatore (distanza esclusa: la decide l'area).
func is_in_cone(world_position: Vector3) -> bool:
	if cone_angle_degrees >= 360.0:
		return true
	var to_point := world_position - global_position
	to_point.y = 0.0
	if to_point.length_squared() < 0.0001:
		return true
	return get_facing().angle_to(to_point.normalized()) <= deg_to_rad(cone_angle_degrees) * 0.5


func _on_body_entered(body: Node3D) -> void:
	if body.has_method("apply_slow") and body.has_method("remove_slow"):
		_in_area[body.get_instance_id()] = true


func _on_body_exited(body: Node3D) -> void:
	var body_id := body.get_instance_id()
	_in_area.erase(body_id)
	if _slowed.erase(body_id) and body.has_method("remove_slow"):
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
	_in_area.clear()
