extends Node

# Un elemento è stato piazzato o venduto: blocking = true se cambia il flow field.
signal block_added(blocking: bool)
# Cambia il numero di elementi piazzati: l'HUD aggiorna i pulsanti.
signal inventory_changed
# Cambia l'elemento in piazzamento ("" = nessuno): l'HUD evidenzia il pulsante.
signal placement_changed(obj: String)
# Clic su un punto non valido: l'HUD mostra il motivo a schermo.
signal placement_rejected(message: String)

const MSG_UNBUILDABLE := "Le forze dell'ordine non ci consentono di piazzare unità in quel punto"
# Gestisce anteprima e conferma del piazzamento degli elementi.

@onready var world: Node3D = get_parent()
@onready var camera: Camera3D = world.get_node_or_null("Camera3D")
@onready var flow_field_bounds: FlowField3D = get_node_or_null("../FlowFieldBounds")


## Usato da LevelCore: mondo, camera e flow field arrivano dalla mappa.
func setup(p_world: Node3D, p_camera: Camera3D, p_flow_field: FlowField3D) -> void:
	world = p_world
	camera = p_camera
	flow_field_bounds = p_flow_field

const COLOR_VALID := Color(0.2, 0.9, 0.35, 0.42)
const COLOR_INVALID := Color(1.0, 0.15, 0.12, 0.48)

var _ghost: Node3D
var _obj: String
var _yaw := 0.0
var _ghost_material: StandardMaterial3D
var _placement_is_valid := false
# Quanti elementi di ogni tipo sono stati piazzati (chiave = nome in OBJECTS).
var _placed_count := {}

## Distanza (in metri, sul terreno) entro cui il mouse "passa sopra" un'unità.
@export_range(0.2, 3.0, 0.1, "suffix:m") var hover_radius: float = 0.9
# Unità sotto il mouse, di cui si sta mostrando l'area d'effetto.
var _hovered: Node3D

@export_group("Upgrade e rimozione")
## Costo di ogni upgrade rispetto al costo base dell'unità (1.3 = 130%).
@export_range(0.0, 5.0, 0.05) var upgrade_cost_ratio: float = 1.3
## Parte di quanto speso (unità + upgrade) restituita alla rimozione (0 = niente, 1 = tutto).
@export_range(0.0, 1.0, 0.05) var sell_refund_ratio: float = 0.5
@export_group("")

## Falso durante i dialoghi e a giornata finita: niente selezione né menu.
var interaction_enabled := true

const MENU_UPGRADE := 0
const MENU_REMOVE := 1
# Modalità di mira: id = MENU_AIM_BASE + AimingUnit.AimMode.
const MENU_AIM_BASE := 10

# Menu contestuale (tasto destro su un'unità) e unità a cui si riferisce.
var _menu: PopupMenu
var _menu_unit: Node3D
# Suggerimento sopra l'unità puntata.
var _hint_popup: PanelContainer
var _hint_label: Label


const OBJECTS = {
	"STRILLONE": {
		"label": "Strillone",
		# Testo del popup mostrato al passaggio del mouse sul pulsante nell'HUD.
		"description": "Convinci i lavoratori a smettere di essere sfruttati a suon di urla e bestemmie.",
		"scene": preload("res://placeable/strillone.tscn"),
		"ghostname": "StrilGhost",
		"blocking": false,
		# Costo in quote sindacali e numero massimo piazzabile nel livello.
		"cost": 35,
		"max": 6
	},
	"VOLANTINATORE": {
		"label": "Volantinatore",
		"description": "Lancia volantini a chi gli passa davanti: forse li ignoreranno, ma sicuramente saranno più lenti.",
		"scene": preload("res://placeable/volantinatore.tscn"),
		"ghostname": "VolantGhost",
		"blocking": false,
		"cost": 50,
		"max": 3
	},
	"STRISCIONE": {
		"label": "Striscione",
		"description": "I nostri amici non sono abbastanza grossi da non far passare nessuno, in più fanno anche paura!",
		"scene": preload("res://placeable/stricione.tscn"),
		"ghostname": "StriscGhost",
		"blocking": true,
		"cost": 40,
		"max": 4
	},
	"GAZEBO": {
		"label": "Gazebo",
		"description": "Le tue unità sono più efficaci quando ben idratate.",
		"scene": preload("res://placeable/gazebo.tscn"),
		"ghostname": "GazebGhost",
		"blocking": true,
		"cost": 120,
		"max": 2
	},
	"TRANSENNA": {
		"label": "Transenna",
		"description": "Il percorso più efficiente per la rivoluzione dipende solo da te.",
		"scene": preload("res://placeable/transenna.tscn"),
		"ghostname": "TransennabGhost",
		"blocking": true,
		"cost": 15,
		"max": 8
	}
}


# ----------------------------------------
# COSTI E LIMITI
# ----------------------------------------

func get_cost(obj: String) -> int:
	return OBJECTS[obj]["cost"]


## Limiti del livello (impostati da LevelCore); se manca un elemento vale "max" di OBJECTS.
var _max_counts := {}


## Imposta il numero massimo piazzabile per elemento (chiavi = nomi in OBJECTS).
func set_max_counts(max_counts: Dictionary) -> void:
	_max_counts = max_counts.duplicate()
	inventory_changed.emit()


func get_max_count(obj: String) -> int:
	return _max_counts.get(obj, OBJECTS[obj]["max"])


func get_placed_count(obj: String) -> int:
	return _placed_count.get(obj, 0)


func get_remaining(obj: String) -> int:
	return maxi(0, get_max_count(obj) - get_placed_count(obj))


## Vero se ci sono fondi e unità disponibili per iniziare a piazzare questo elemento.
func can_start_placement(obj: String) -> bool:
	return get_remaining(obj) > 0 and GameController.can_afford(get_cost(obj))


# Attiva la modalità costruzione e crea una copia trasparente dell'elemento.
func begin_placement(obj: String) -> void:
	if not OBJECTS.has(obj) or not can_start_placement(obj):
		return
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	_obj = obj
	_ghost = OBJECTS[obj]["scene"].instantiate()
	_ghost.name = OBJECTS[obj]["ghostname"]
	# Il fantasma non deve processare né stare nella fisica: altrimenti la sua
	# AreaInfluence danneggerebbe i nemici durante l'anteprima.
	_ghost.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(_ghost)
	_ghost.remove_from_group("blocks")
	_ghost.remove_from_group("placeables")
	_yaw = 0.0
	_set_ghost_material()
	_update_ghost_position()
	placement_changed.emit(obj)


func _ready() -> void:
	_build_unit_ui()


func _process(_delta: float) -> void:
	update_hover(get_viewport().get_mouse_position())
	if not interaction_enabled and _menu.visible:
		_menu.hide()
	_update_hint()


## Mostra l'area d'effetto dell'unità sotto questa posizione dello schermo.
func update_hover(screen_position: Vector2) -> void:
	var unit: Node3D = null
	if interaction_enabled and camera:
		unit = _find_unit_at(screen_position)
	if unit == _hovered:
		return
	if is_instance_valid(_hovered) and _hovered.is_inside_tree() and _hovered.has_meta("range_indicator"):
		(_hovered.get_meta("range_indicator") as RangeIndicator).set_shown(false)
	_hovered = unit
	if unit and unit.has_meta("range_indicator"):
		(unit.get_meta("range_indicator") as RangeIndicator).set_shown(true)


# Unità piazzata più vicina al raggio del mouse, entro hover_radius.
# Il raggio si controlla a più altezze, così funziona anche puntando il corpo
# o la testa dell'unità e non solo i suoi piedi.
func _find_unit_at(screen_position: Vector2) -> Node3D:
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var best: Node3D = null
	var best_distance := hover_radius
	# Tutte le unità piazzate (anche quelle senza area d'effetto, es. striscioni e gazebo).
	for unit in get_tree().get_nodes_in_group("placeables"):
		if not is_instance_valid(unit) or not unit is Node3D:
			continue
		for height in [0.0, 0.8, 1.6]:
			var hit: Variant = Plane(Vector3.UP, unit.global_position.y - 0.5 + height).intersects_ray(origin, direction)
			if hit == null:
				continue
			var point: Vector3 = hit
			var distance := Vector2(unit.global_position.x - point.x, unit.global_position.z - point.z).length()
			if distance <= best_distance:
				best_distance = distance
				best = unit
	return best


# Consuma gli input durante il piazzamento, così non attivano il panning.
func _input(event: InputEvent) -> void:
	if not is_instance_valid(_ghost):
		_handle_unit_input(event)
		return

	# Sopra un pulsante dell'HUD (es. un'altra unità) l'input va alla GUI:
	# così si può cambiare selezione senza piazzare l'elemento corrente.
	if get_viewport().gui_get_hovered_control() is BaseButton:
		return

	if event is InputEventMouseMotion:
		_update_ghost_position()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_confirm_placement()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_rotate_ghost(PI / 12.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_rotate_ghost(-PI / 12.0)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_placement()
		get_viewport().set_input_as_handled()


# Applica un materiale semitrasparente a tutte le mesh del fantasma
# (anche quelle annidate sotto Skeleton3D, come in Strillone e Volantinatore).
func _set_ghost_material() -> void:
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.albedo_color = COLOR_VALID
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var pending: Array[Node] = [_ghost]
	while not pending.is_empty():
		var current: Node = pending.pop_back()
		if current is MeshInstance3D:
			(current as MeshInstance3D).material_override = _ghost_material
		for child in current.get_children():
			pending.append(child)


# Proietta il mouse sul piano del terreno e posiziona l'anteprima.
func _update_ghost_position() -> void:
	if not is_instance_valid(_ghost):
		return
	var mouse_position := get_viewport().get_mouse_position()
	var ray_origin := camera.project_ray_origin(mouse_position)
	var ray_direction := camera.project_ray_normal(mouse_position)
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(ray_origin, ray_direction)
	if hit != null:
		_ghost.global_position = hit
		_ghost.rotation.y = _yaw
		_refresh_placement_validity()


# Chiede al flow field se il piazzamento è valido e colora il fantasma.
func _refresh_placement_validity() -> void:
	_placement_is_valid = can_start_placement(_obj) \
		and flow_field_bounds.can_place_placeable(_ghost, OBJECTS[_obj]["blocking"])
	if _ghost_material:
		_ghost_material.albedo_color = COLOR_VALID if _placement_is_valid else COLOR_INVALID


# Ruota il fantasma a scatti di 15 gradi.
func _rotate_ghost(angle: float) -> void:
	_yaw = wrapf(_yaw + angle, 0.0, TAU)
	_ghost.rotation.y = _yaw
	_update_ghost_position()


# Crea l'elemento reale e lascia al mondo l'aggiornamento del flow field.
func _confirm_placement() -> void:
	# Ricontrolla al clic: il risultato è in cache, quindi non costa nulla.
	_refresh_placement_validity()
	if not _placement_is_valid:
		if flow_field_bounds.overlaps_unbuildable_area(_ghost):
			placement_rejected.emit(MSG_UNBUILDABLE)
		return
	# I fondi si scalano solo alla conferma, non alla selezione.
	if not GameController.spend_union_funds(get_cost(_obj)):
		return
	var placement_position := _ghost.global_position + Vector3(0, 0.5, 0)
	var placement_yaw := _yaw
	_ghost.queue_free()
	_ghost = null
	placement_changed.emit("")
	# Una sola chiamata: il fantasma è già stato liberato, un secondo clic non piazza nulla.
	var placed := add_block(placement_position, placement_yaw)
	if placed and placed.has_method("play_place_sfx"):
		placed.call("play_place_sfx")


# Annulla la modalità costruzione con il tasto destro.
## Annulla il piazzamento in corso, se c'è (es. quando parte un dialogo).
func cancel_placement() -> void:
	if is_instance_valid(_ghost):
		_cancel_placement()


func _cancel_placement() -> void:
	_ghost.queue_free()
	_ghost = null
	placement_changed.emit("")


func add_block(world_position: Vector3, yaw: float) -> Node3D:
	var blocking: bool = OBJECTS[_obj]["blocking"]
	var placed: Node3D = OBJECTS[_obj]["scene"].instantiate()
	placed.add_to_group("placeables")
	# Tipo dell'elemento, per salvarlo e ricrearlo nella giornata successiva.
	placed.set_meta("placeable_id", _obj)
	# Quote spese per questa unità (costo + upgrade): base del rimborso alla rimozione.
	placed.set_meta("invested", get_cost(_obj))
	add_child(placed)
	if blocking:
		placed.add_to_group("blocks")
	else:
		placed.remove_from_group("blocks")
	placed.global_position = world_position
	placed.rotation.y = yaw
	# Area d'effetto visibile al passaggio del mouse (solo per chi ne ha una).
	var indicator := RangeIndicator.attach_to(placed)
	if indicator:
		placed.set_meta("range_indicator", indicator)
	_placed_count[_obj] = get_placed_count(_obj) + 1
	# Se l'elemento viene rimosso, la sua unità torna disponibile.
	placed.tree_exited.connect(_on_placed_removed.bind(_obj))
	block_added.emit(blocking)
	inventory_changed.emit()
	return placed


# ----------------------------------------
# MENU CONTESTUALE: UPGRADE E RIMOZIONE (tasto destro sull'unità)
# ----------------------------------------

func _handle_unit_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT \
			and interaction_enabled and is_instance_valid(_hovered):
		_open_menu(_hovered, event.position)
		get_viewport().set_input_as_handled()


func _open_menu(unit: Node3D, screen_position: Vector2) -> void:
	_menu_unit = unit
	_menu.clear()
	var obj := _unit_id(unit)
	var label: String = OBJECTS[obj]["label"] if OBJECTS.has(obj) else "Unità"
	_menu.add_separator("%s · livello %d" % [label, get_upgrade_level(unit) + 1])
	if get_max_upgrade_level(unit) > 0:
		if get_upgrade_level(unit) >= get_max_upgrade_level(unit):
			_menu.add_item("Upgrade: livello massimo", MENU_UPGRADE)
			_menu.set_item_disabled(_menu.get_item_index(MENU_UPGRADE), true)
		else:
			var cost := get_upgrade_cost(obj)
			_menu.add_item("Upgrade (%d quote)" % cost, MENU_UPGRADE)
			if not GameController.can_afford(cost):
				_menu.set_item_disabled(_menu.get_item_index(MENU_UPGRADE), true)
				_menu.set_item_tooltip(_menu.get_item_index(MENU_UPGRADE), "Fondi insufficienti")
	if unit is AimingUnit:
		_menu.add_separator("Comportamento")
		for mode in AimingUnit.AIM_MODE_LABELS.size():
			_menu.add_radio_check_item(AimingUnit.AIM_MODE_LABELS[mode], MENU_AIM_BASE + mode)
			_menu.set_item_checked(_menu.get_item_index(MENU_AIM_BASE + mode), (unit as AimingUnit).aim_mode == mode)
		_menu.add_separator()
	_menu.add_item("Rimuovi (+%d quote)" % get_sell_refund(unit), MENU_REMOVE)
	_menu.reset_size()
	_menu.popup(Rect2i(Vector2i(screen_position), Vector2i.ZERO))


func _on_menu_id_pressed(id: int) -> void:
	var unit := _menu_unit
	_menu_unit = null
	if not is_instance_valid(unit) or not interaction_enabled:
		return
	match id:
		MENU_UPGRADE:
			upgrade_unit(unit)
		MENU_REMOVE:
			_sell(unit)
		_:
			if id >= MENU_AIM_BASE and unit is AimingUnit:
				(unit as AimingUnit).set_aim_mode(id - MENU_AIM_BASE)


func _unit_id(unit: Node3D) -> String:
	return String(unit.get_meta("placeable_id", ""))


func get_upgrade_level(unit: Node3D) -> int:
	var level: Variant = unit.get("upgrade_level")
	return int(level) if level != null else 0


func get_max_upgrade_level(unit: Node3D) -> int:
	return unit.get_max_upgrade_level() if unit.has_method("get_max_upgrade_level") else 0


func get_upgrade_cost(obj: String) -> int:
	return int(round(get_cost(obj) * upgrade_cost_ratio)) if OBJECTS.has(obj) else 0


## Porta l'unità al livello successivo pagando il costo. False se non è possibile.
func upgrade_unit(unit: Node3D) -> bool:
	var level := get_upgrade_level(unit)
	if level >= get_max_upgrade_level(unit):
		return false
	var cost := get_upgrade_cost(_unit_id(unit))
	if not GameController.spend_union_funds(cost):
		return false
	unit.apply_upgrade_level(level + 1)
	unit.set_meta("invested", int(unit.get_meta("invested", 0)) + cost)
	inventory_changed.emit()
	return true


## Quote restituite rimuovendo l'unità: parte di quanto speso, upgrade compresi.
func get_sell_refund(unit: Node3D) -> int:
	var invested := int(unit.get_meta("invested", get_cost(_unit_id(unit)) if OBJECTS.has(_unit_id(unit)) else 0))
	return int(round(invested * sell_refund_ratio))


func _sell(unit: Node3D) -> void:
	var blocking := unit.is_in_group("blocks")
	var refund := get_sell_refund(unit)
	if unit == _hovered:
		_hovered = null
	# Fuori dai gruppi e dall'albero subito, così il flow field ricostruito non lo vede più.
	# tree_exited -> _on_placed_removed: l'unità torna disponibile e l'HUD si aggiorna.
	unit.remove_from_group("blocks")
	unit.remove_from_group("placeables")
	unit.get_parent().remove_child(unit)
	unit.queue_free()
	GameController.add_union_funds(refund)
	block_added.emit(blocking)


func _build_unit_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UnitUILayer"
	layer.layer = 5
	add_child(layer)
	_hint_popup = PanelContainer.new()
	_hint_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_popup.visible = false
	layer.add_child(_hint_popup)
	_hint_label = Label.new()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 16)
	_hint_popup.add_child(_hint_label)
	_menu = PopupMenu.new()
	_menu.name = "UnitMenu"
	_menu.add_theme_font_size_override("font_size", 18)
	_menu.id_pressed.connect(_on_menu_id_pressed)
	layer.add_child(_menu)


# Suggerimento sopra l'unità puntata (nascosto mentre il menu è aperto).
func _update_hint() -> void:
	var unit := _hovered
	if not is_instance_valid(unit) or not interaction_enabled or is_instance_valid(_ghost) \
			or _menu.visible or camera == null:
		_hint_popup.visible = false
		return
	var anchor := unit.global_position + Vector3(0, 2.2, 0)
	if camera.is_position_behind(anchor):
		_hint_popup.visible = false
		return
	var obj := _unit_id(unit)
	var label: String = OBJECTS[obj]["label"] if OBJECTS.has(obj) else "Unità"
	var actions := "upgrade / rimuovi" if get_max_upgrade_level(unit) > 0 else "rimuovi"
	if unit is AimingUnit:
		actions += " / comportamento"
		label += " · " + AimingUnit.AIM_MODE_LABELS[(unit as AimingUnit).aim_mode]
	_hint_label.text = "%s · livello %d\nTasto destro: %s" % [label, get_upgrade_level(unit) + 1, actions]
	_hint_popup.visible = true
	_hint_popup.reset_size()
	_hint_popup.position = camera.unproject_position(anchor) - Vector2(_hint_popup.size.x * 0.5, _hint_popup.size.y)


# ----------------------------------------
# STRUTTURE TRA LE GIORNATE
# ----------------------------------------

## Strutture presenti ora: [{obj, position, yaw, level, aim_mode}, ...]. Si salva a fine giornata.
func snapshot_structures() -> Array:
	var saved := []
	for placed in get_children():
		if placed is Node3D and placed.is_in_group("placeables") and placed.has_meta("placeable_id") \
				and not placed.is_queued_for_deletion():
			saved.append({
				"obj": String(placed.get_meta("placeable_id")),
				"position": placed.global_position,
				"yaw": placed.rotation.y,
				"level": get_upgrade_level(placed),
				"aim_mode": (placed as AimingUnit).aim_mode if placed is AimingUnit else 0,
			})
	return saved


## Ricrea le strutture salvate, senza scalare fondi. Ognuna viene ricontrollata con le
## regole del piazzamento (la nuova Parte può aver aggiunto ostacoli o spawn):
## quelle non più valide non vengono ricreate. Restituisce le quote da rimborsare.
func restore_structures(saved: Array) -> int:
	var refund := 0
	for entry in saved:
		var obj: String = entry.get("obj", "")
		if not OBJECTS.has(obj):
			continue
		if get_remaining(obj) > 0 and _can_restore(obj, entry["position"], entry["yaw"]):
			_obj = obj
			var placed := add_block(entry["position"], entry["yaw"])
			var level: int = entry.get("level", 0)
			if level > 0 and placed.has_method("apply_upgrade_level"):
				placed.apply_upgrade_level(level)
				placed.set_meta("invested", get_cost(obj) + get_upgrade_cost(obj) * level)
			# Modalità di mira; la rotazione (anche per la posizione fissa) è già in yaw.
			if placed is AimingUnit:
				(placed as AimingUnit).set_aim_mode(int(entry.get("aim_mode", 0)))
		else:
			refund += get_cost(obj) + get_upgrade_cost(obj) * int(entry.get("level", 0))
			push_warning("BlockPlacing: %s in %s non è più piazzabile, quote rimborsate." % [obj, entry["position"]])
	_obj = ""
	return refund


# Prova l'elemento fuori dai gruppi, come il fantasma dell'anteprima.
func _can_restore(obj: String, world_position: Vector3, yaw: float) -> bool:
	var probe: Node3D = OBJECTS[obj]["scene"].instantiate()
	probe.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(probe)
	probe.remove_from_group("blocks")
	probe.remove_from_group("placeables")
	probe.global_position = world_position
	probe.rotation.y = yaw
	var valid := flow_field_bounds.can_place_placeable(probe, OBJECTS[obj]["blocking"])
	world.remove_child(probe)
	probe.free()
	return valid


func _on_placed_removed(obj: String) -> void:
	if not is_inside_tree():
		return
	_placed_count[obj] = maxi(0, get_placed_count(obj) - 1)
	inventory_changed.emit()
