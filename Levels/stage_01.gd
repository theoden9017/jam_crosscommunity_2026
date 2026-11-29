extends Node3D



@export_range(1, 5, 1) var _level:int
@onready var match_controller: Node = $MatchController
@onready var match_controller_target: Node3D = $Target
@onready var grey_box: Node3D = $GreyBox
@onready var camera_3d: Camera3D = $Camera3D

@onready var flow_field_bounds: FlowField3D = $FlowFieldBounds
@onready var target: Node3D = $Target
@onready var spawn_area_shape01: CollisionShape3D = $Spawn01/SpawnArea/CollisionShape3D
@onready var spawn_area_shape02: CollisionShape3D = $Spawn02/SpawnArea/CollisionShape3D
@onready var spawn_01: Node3D = $Spawn01
@onready var spawn_02: Node3D = $Spawn02

var _flow_debug_root: Node3D
var _blocks_count := 0
@onready var block_placing: Node = $BlockPlacing
@onready var hud: Control = $HUD
@onready var workday: Workday = $Workday
@onready var sun: DirectionalLight3D = $DirectionalLight3D
@onready var dialogue_box: DialogueBox = get_node_or_null("DialogueBox")

@export_group("Dialoghi")
## File di dialogo prima dell'inizio della giornata (vuoto = nessun dialogo).
@export_file("*.txt") var intro_dialogue: String
## File di dialogo a giornata vinta, prima del pannello del risultato.
@export_file("*.txt") var win_dialogue: String
## File di dialogo a giornata persa, prima del pannello del risultato.
@export_file("*.txt") var lose_dialogue: String
@export_group("")

@export_group("Notte")
## Velocità del tempo dopo l'ultima ondata, quando il campo è vuoto.
@export_range(1.0, 100.0, 1.0) var night_time_scale: float = 30.0
## Rotazione della luce attorno all'asse Z del mondo, fino a fine giornata.
@export_range(-360.0, 360.0, 5.0, "suffix:°") var night_light_rotation_degrees: float = 180.0
@export_group("")

var _all_waves_spawned := false
var _night_started := false

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	_level = GameController.actual_level 
	GameController.reset_union_funds()
	level_setup(_level)
	_flow_debug_root = Node3D.new()
	_flow_debug_root.name = "FlowFieldDebug"
	add_child(_flow_debug_root)
	flow_field_bounds.init_grid_from_bounds(_flow_debug_root)
	# Spawn che devono restare collegati al target. Per il multi-spawn basterà aggiungere spawn_02.
	flow_field_bounds.set_spawn_areas([spawn_01])
	flow_field_bounds.rebuild_flow_field(update_field(), target)
	# Percorso "normale" del livello, prima di qualsiasi struttura: serve a calcolare i ritardi.
	flow_field_bounds.snapshot_baseline_distances()
	match_controller_target = target
	hud.bind_block_placing(block_placing)
	hud.bind_match_controller(match_controller)
	# Giornata lavorativa: durata, capitale e soglia stanno nella WaveTable del livello.
	workday.setup(match_controller.wave_table, flow_field_bounds)
	match_controller.enemy_spawned.connect(workday.register_worker)
	match_controller.all_waves_spawned.connect(func(): _all_waves_spawned = true)
	workday.day_won.connect(_on_day_ended.bind(true))
	workday.day_lost.connect(_on_day_ended.bind(false))
	hud.bind_workday(workday)
	# Scenetta introduttiva: la giornata e le ondate partono solo quando è finita.
	await _play_dialogue(intro_dialogue)
	workday.start()
	# Le ondate, le pause e gli intervalli sono definiti nella WaveTable del MatchController.
	match_controller.start_waves(spawn_01)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	#fps_label.text = "FPS: %d" % Engine.get_frames_per_second()
	# Ultima ondata uscita e nessuno più per strada: notte e tempo veloce fino alle 17:00.
	if _all_waves_spawned and not _night_started and workday.is_running() \
			and get_tree().get_nodes_in_group("enemies").is_empty():
		_start_night()


func _start_night() -> void:
	_night_started = true
	var remaining := maxf(workday.day_duration - workday.elapsed, 0.01)
	Engine.time_scale = night_time_scale
	hud.set_time_speed(night_time_scale)
	# La luce ruota gradualmente: la durata è in tempo di gioco, quindi finisce alle 17:00.
	var start_basis := sun.global_basis
	var tween := create_tween()
	tween.tween_method(func(degrees: float) -> void:
		sun.global_basis = Basis(Vector3(0, 0, 1), deg_to_rad(degrees)) * start_basis,
		0.0, night_light_rotation_degrees, remaining)


# Fine giornata: tempo normale, dialogo di vittoria/sconfitta, poi il pannello del risultato.
func _on_day_ended(total_loss: float, won: bool) -> void:
	_end_fast_forward()
	await _play_dialogue(win_dialogue if won else lose_dialogue)
	hud.show_day_result(won, total_loss)


# Mostra un dialogo nascondendo l'HUD; se il file è vuoto ritorna subito.
func _play_dialogue(path: String) -> void:
	if path.is_empty() or dialogue_box == null:
		return
	block_placing.cancel_placement()
	hud.visible = false
	await dialogue_box.play_file(path)
	hud.visible = true


func _end_fast_forward() -> void:
	Engine.time_scale = 1.0
	hud.set_time_speed(1.0)


# Se si esce dal livello (menu, pausa -> menu) il tempo torna normale.
func _exit_tree() -> void:
	Engine.time_scale = 1.0


func level_setup(level: int):
	if level== 1:
		pass
	elif level== 2:
		pass
	else:
		pass

func update_field()->  Array[Node3D]:
	var blocks: Array[Node3D]
	_collect_blocks(self, blocks)
	return blocks


func _collect_blocks(parent: Node, blocks: Array[Node3D]) -> void:
	for node in parent.get_children():
		if node.is_in_group("blocks") and node is Node3D:
			blocks.append(node as Node3D)
		_collect_blocks(node, blocks)

	
func _on_block_placing_block_added(blocking: bool) -> void:
	if blocking:
		# Un ostacolo cambia i percorsi: ricostruisce tutto (occupazione compresa).
		flow_field_bounds.rebuild_flow_field(update_field(), target)
	else:
		# Un'unità non bloccante occupa solo celle: basta aggiornare l'occupazione.
		flow_field_bounds.refresh_occupancy()





func _on_hud_stricioni_selected() -> void:
	block_placing.begin_placement("STRISCIONE")

func _on_hud_strillone_selected() -> void:
	block_placing.begin_placement("STRILLONE")

func _on_hud_volantinatore_selected() -> void:
	block_placing.begin_placement("VOLANTINATORE")

func _on_hud_gazebo_selected() -> void:
	block_placing.begin_placement("GAZEBO")
