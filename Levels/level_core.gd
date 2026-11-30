extends Node3D

## Meccaniche comuni a tutti i livelli: ondate, piazzamento, giornata lavorativa,
## HUD, pausa, dialoghi e progressione tra le giornate.
##
## Uso: istanziare LevelCore.tscn come figlio della radice del livello e assegnare
## nell'Inspector i nodi della mappa (camera, sole, flow field, target).
##
## Giornate: i figli della radice chiamati Parte1, Parte2, ... ParteN.
## A ogni giornata la scena viene ricaricata; qui si tiene solo la Parte del giorno
## (GameController.day_index) e si eliminano le altre PRIMA di costruire il flow field.
##
## Spawn: tutti i nodi "SpawnXX" del livello (struttura SpawnXX/SpawnArea/CollisionShape3D).
## Fuori dalle Parti sono attivi ogni giorno, dentro una Parte solo in quella giornata.
##
## Strutture del giocatore: restano tra le Parti dello stesso livello (GameController.saved_structures).
##
## Dialoghi: l'intro è della giornata (StrikeDay.intro_dialogue), win e lose del livello.
## Lose può arrivare in qualsiasi giornata, win solo dopo l'ultima.

@export_group("Mappa")
@export var camera: Camera3D
@export var sun: DirectionalLight3D
@export var flow_field: FlowField3D
## Target dei lavoratori: Target/TargetArea/CollisionShape3D (come in stage01).
## Campo singolo, si somma a "targets": per i livelli con un solo target basta questo.
@export var target: Node3D
## Più target: ogni lavoratore va verso il più vicino raggiungibile.
## Un target dentro una ParteN vale solo in quella giornata.
@export var targets: Array[Node3D] = []
@export_group("")

@export_group("Giornate")
## Tabella delle ondate se la Parte del giorno non ne ha una.
@export var default_wave_table: WaveTable
## Intro usata se la Parte non ne ha una (o se il livello non ha Parti).
@export_file("*.txt") var default_intro_dialogue: String
@export_group("")

@export_group("Dialoghi di fine livello")
## Dopo l'ultima giornata, se vinta.
@export_file("*.txt") var win_dialogue: String
## Dopo una giornata persa (qualsiasi giornata).
@export_file("*.txt") var lose_dialogue: String
@export_group("")

@export_group("Unità massime")
## Numero massimo di elementi piazzabili in questo livello (vale per tutte le sue giornate:
## le strutture restano tra le Parti, quindi contano anche quelle dei giorni precedenti).
@export_range(0, 50) var max_strillone: int = 6
@export_range(0, 50) var max_volantinatore: int = 3
@export_range(0, 50) var max_gazebo: int = 2
@export_range(0, 50) var max_transenna: int = 8
@export_range(0, 50) var max_striscione: int = 4
@export_group("")

@export_group("Notte")
## Velocità del tempo dopo l'ultima ondata, quando il campo è vuoto.
@export_range(1.0, 100.0, 1.0) var night_time_scale: float = 30.0
## Rotazione della luce attorno all'asse Z del mondo, fino a fine giornata.
@export_range(-360.0, 360.0, 5.0, "suffix:°") var night_light_rotation_degrees: float = 180.0
@export_group("")

@export_group("Audio")
@export var day_start_siren: AudioStream
@export var siren_bus_name: String = "SFX"
@export var siren_volume_db: float = 0.0
@export_group("")
var _siren_player: AudioStreamPlayer

@onready var match_controller: Node = $MatchController
@onready var block_placing: Node = $BlockPlacing
@onready var workday: Workday = $Workday
@onready var hud: Control = $HUD
@onready var dialogue_box: DialogueBox = $DialogueBox

static var _part_regex := RegEx.create_from_string("^Parte(\\d+)$")

var _level_root: Node3D
var _today: Node3D
var _spawns: Array[Node3D] = []
# Target attivi oggi (target + targets, senza quelli delle Parti eliminate).
var _targets: Array[Node3D] = []
var _flow_debug_root: Node3D
var _all_waves_spawned := false
var _night_started := false
var _day_over := false


func _ready() -> void:
	_level_root = get_parent() as Node3D
	if not _check_setup():
		return
	# Durante il _ready dei figli la radice non permette remove_child ("Parent node is busy"):
	# si aspetta che sia pronta (stesso frame, prima del primo disegno).
	if not _level_root.is_node_ready():
		await _level_root.ready
	GameController.sync_with_scene(_level_root.scene_file_path)
	_select_today()
	GameController.reset_union_funds()
	
	_siren_player = AudioStreamPlayer.new()
	_siren_player.name = "DayStartSirenPlayer"
	_siren_player.bus = siren_bus_name
	_siren_player.volume_db = siren_volume_db
	add_child(_siren_player)

	block_placing.setup(_level_root, camera, flow_field)
	block_placing.set_max_counts({
		"STRILLONE": max_strillone,
		"VOLANTINATORE": max_volantinatore,
		"GAZEBO": max_gazebo,
		"TRANSENNA": max_transenna,
		"STRISCIONE": max_striscione,
	})
	match_controller.setup(_targets, flow_field, _today_wave_table())
	block_placing.block_added.connect(_on_block_added)
	hud.strillone_selected.connect(func(): block_placing.begin_placement("STRILLONE"))
	hud.volantinatore_selected.connect(func(): block_placing.begin_placement("VOLANTINATORE"))
	hud.stricioni_selected.connect(func(): block_placing.begin_placement("STRISCIONE"))
	hud.gazebo_selected.connect(func(): block_placing.begin_placement("GAZEBO"))
	hud.transenna_selected.connect(func(): block_placing.begin_placement("TRANSENNA"))

	# Flow field: le Parti degli altri giorni sono già state eliminate.
	_flow_debug_root = Node3D.new()
	_flow_debug_root.name = "FlowFieldDebug"
	add_child(_flow_debug_root)
	flow_field.init_grid_from_bounds(_flow_debug_root)
	flow_field.set_spawn_areas(_spawns)
	flow_field.rebuild_flow_field(_collect_blocks(), _targets)
	# Percorso "normale" della giornata, prima di qualsiasi struttura: serve a calcolare i ritardi.
	flow_field.snapshot_baseline_distances()
	# Strutture delle giornate precedenti (block_added ricostruisce il flow field).
	var refund: int = block_placing.restore_structures(GameController.saved_structures)
	if refund > 0:
		GameController.add_union_funds(refund)

	hud.bind_block_placing(block_placing)
	hud.bind_match_controller(match_controller)
	# Durata, capitale e soglia della giornata stanno nella sua WaveTable.
	workday.setup(match_controller.wave_table, flow_field)
	match_controller.enemy_spawned.connect(workday.register_worker)
	match_controller.all_waves_spawned.connect(func(): _all_waves_spawned = true)
	workday.day_won.connect(_on_day_ended.bind(true))
	workday.day_lost.connect(_on_day_ended.bind(false))
	hud.bind_workday(workday)
	hud.speed_requested.connect(_on_speed_requested)

	# Intro della giornata: tempo e ondate partono solo quando è finita.
	await _play_dialogue(_today_intro())
	workday.start()
	_play_day_start_siren()
	match_controller.start_waves(_spawns)
	hud.set_speed_control_enabled(true)

func _play_day_start_siren() -> void:
	if day_start_siren == null or _siren_player == null:
		return
	_siren_player.bus = siren_bus_name
	_siren_player.volume_db = siren_volume_db
	_siren_player.stream = day_start_siren
	_siren_player.play()

func _check_setup() -> bool:
	var missing: Array[String] = []
	if _level_root == null: missing.append("radice Node3D del livello")
	if camera == null: missing.append("camera")
	if sun == null: missing.append("sun")
	if flow_field == null: missing.append("flow_field")
	if target == null and targets.is_empty(): missing.append("target o targets")
	if missing.is_empty():
		return true
	push_error("LevelCore: assegna nell'Inspector -> %s" % ", ".join(missing))
	return false


# ----------------------------------------
# GIORNATE (ParteN)
# ----------------------------------------

## Le Parti del livello, ordinate per numero (Parte1, Parte2, ... anche Parte10).
func _find_parts() -> Array[Node3D]:
	var numbered := []
	for child in _level_root.get_children():
		var found := _part_regex.search(child.name)
		if found and child is Node3D:
			numbered.append([found.get_string(1).to_int(), child])
	numbered.sort_custom(func(a, b): return a[0] < b[0])
	var parts: Array[Node3D] = []
	for entry in numbered:
		parts.append(entry[1])
	return parts


# Tiene solo la Parte del giorno ed elimina subito le altre:
# nascoste continuerebbero a collidere e a essere contate dal flow field.
func _select_today() -> void:
	var parts := _find_parts()
	GameController.days_in_level = maxi(parts.size(), 1)
	GameController.day_index = clampi(GameController.day_index, 0, GameController.days_in_level - 1)
	GameController.StrikeDays = GameController.day_index + 1
	_today = parts[GameController.day_index] if not parts.is_empty() else null
	for part in parts:
		if part != _today:
			_level_root.remove_child(part)
			part.queue_free()
	# Target di oggi: quelli delle Parti eliminate non sono più nell'albero.
	_targets.clear()
	var all_targets: Array[Node3D] = targets.duplicate()
	if target and not all_targets.has(target):
		all_targets.push_front(target)
	for single in all_targets:
		if is_instance_valid(single) and _level_root.is_ancestor_of(single):
			_targets.append(single)
	if _targets.is_empty():
		push_error("LevelCore: nessun target attivo in %s." % (_today.name if _today else "questo livello"))
	_spawns.clear()
	_find_spawns(_level_root)
	if _spawns.is_empty():
		push_error("LevelCore: nessun nodo SpawnXX attivo in %s." % (_today.name if _today else "questo livello"))


# Uno spawn è un Node3D chiamato "Spawn..." con un'Area3D come primo figlio.
func _find_spawns(parent: Node) -> void:
	for child in parent.get_children():
		if child == self:
			continue
		if child is Node3D and child.name.begins_with("Spawn") and child.get_child_count() > 0 \
				and child.get_child(0) is Area3D:
			_spawns.append(child)
		else:
			_find_spawns(child)


func _today_wave_table() -> WaveTable:
	if _today is StrikeDay and (_today as StrikeDay).wave_table:
		return (_today as StrikeDay).wave_table
	return default_wave_table  # null = resta quella già impostata nel MatchController


func _today_intro() -> String:
	if _today is StrikeDay and not (_today as StrikeDay).intro_dialogue.is_empty():
		return (_today as StrikeDay).intro_dialogue
	return default_intro_dialogue


# ----------------------------------------
# FINE GIORNATA
# ----------------------------------------

func _on_day_ended(total_loss: float, won: bool) -> void:
	if _day_over:
		return
	_day_over = true
	block_placing.interaction_enabled = false
	match_controller.stop()
	block_placing.cancel_placement()
	_end_fast_forward()
	var loss_text: String = hud.format_euro(total_loss)
	if not won:
		await _play_dialogue(lose_dialogue)
		hud.show_result(false, "Fine turno: obiettivo mancato (%sK €)" % roundf(total_loss/1000), "Riprova")
		await hud.result_confirmed
		GameController.retry_day()
	elif not GameController.is_last_day():
		hud.show_result(true, "Giorno %d di sciopero riuscito! L'azienda ha perso %s €" \
				% [GameController.day_index + 1, loss_text], "Giorno successivo")
		await hud.result_confirmed
		GameController.complete_day(block_placing.snapshot_structures())
	else:
		await _play_dialogue(win_dialogue)
		hud.show_result(true, "Sciopero vinto! L'azienda ha perso %s €" % loss_text, "Continua")
		await hud.result_confirmed
		GameController.complete_day()


# ----------------------------------------
# NOTTE, DIALOGHI, FLOW FIELD (come in stage01)
# ----------------------------------------

func _process(_delta: float) -> void:
	# Ultima ondata uscita e nessuno più per strada: notte e tempo veloce fino alle 17:00.
	if _all_waves_spawned and not _night_started and workday.is_running() \
			and get_tree().get_nodes_in_group("enemies").is_empty():
		_start_night()


func _start_night() -> void:
	_night_started = true
	var remaining := maxf(workday.day_duration - workday.elapsed, 0.01)
	hud.set_speed_control_enabled(false)
	Engine.time_scale = night_time_scale
	hud.set_time_speed(night_time_scale)
	# La luce ruota gradualmente: la durata è in tempo di gioco, quindi finisce alle 17:00.
	var start_basis := sun.global_basis
	var tween := create_tween()
	tween.tween_method(func(degrees: float) -> void:
		sun.global_basis = Basis(Vector3(0, 0, 1), deg_to_rad(degrees)) * start_basis,
		0.0, night_light_rotation_degrees, remaining)


func _end_fast_forward() -> void:
	Engine.time_scale = 1.0
	hud.set_time_speed(1.0)
	hud.set_speed_control_enabled(false)


# Pulsante avanti veloce: vale solo di giorno (la notte ha la sua velocità).
func _on_speed_requested(speed: float) -> void:
	if _day_over or _night_started or not workday.is_running():
		return
	Engine.time_scale = speed
	hud.set_time_speed(speed)


# Mostra un dialogo nascondendo l'HUD; se il file è vuoto ritorna subito.
func _play_dialogue(path: String) -> void:
	if path.is_empty():
		return
	block_placing.cancel_placement()
	block_placing.interaction_enabled = false
	hud.visible = false
	await dialogue_box.play_file(path)
	hud.visible = true
	block_placing.interaction_enabled = not _day_over


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _collect_blocks() -> Array[Node3D]:
	var blocks: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group("blocks"):
		if node is Node3D and _level_root.is_ancestor_of(node) and not node.is_queued_for_deletion():
			blocks.append(node as Node3D)
	return blocks


func _on_block_added(blocking: bool) -> void:
	if blocking:
		# Un ostacolo cambia i percorsi: ricostruisce tutto (occupazione compresa).
		flow_field.rebuild_flow_field(_collect_blocks(), _targets)
	else:
		# Un'unità non bloccante occupa solo celle: basta aggiornare l'occupazione.
		flow_field.refresh_occupancy()
