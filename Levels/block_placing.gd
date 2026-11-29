extends Node

# Un elemento è stato piazzato o venduto: blocking = true se cambia il flow field.
signal block_added(blocking: bool)
# Cambia il numero di elementi piazzati: l'HUD aggiorna i pulsanti.
signal inventory_changed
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

@export_group("Vendita")
## Secondi (reali) di tasto destro tenuto premuto per rimuovere un'unità.
@export_range(0.5, 15.0, 0.5, "suffix:s") var sell_hold_time: float = 5.0
## Parte del costo restituita alla vendita (0 = niente, 1 = tutto).
@export_range(0.0, 1.0, 0.05) var sell_refund_ratio: float = 0.5
@export_group("")

## Falso durante i dialoghi e a giornata finita: niente selezione né vendita.
var interaction_enabled := true

# Unità che si sta vendendo (tasto destro premuto) e da quanto.
var _selling: Node3D
var _sell_elapsed := 0.0
var _sell_popup: PanelContainer
var _sell_label: Label
var _sell_bar: ProgressBar


const OBJECTS = {
	"STRILLONE": {
		"label": "Strillone",
		"scene": preload("res://placeable/strillone.tscn"),
		"ghostname": "StrilGhost",
		"blocking": false,
		# Costo in quote sindacali e numero massimo piazzabile nel livello.
		"cost": 40,
		"max": 6
	},
	"VOLANTINATORE": {
		"label": "Volantinatore",
		"scene": preload("res://placeable/volantinatore.tscn"),
		"ghostname": "VolantGhost",
		"blocking": false,
		"cost": 60,
		"max": 3
	},
	"STRISCIONE": {
		"label": "Striscione",
		"scene": preload("res://placeable/stricione.tscn"),
		"ghostname": "StriscGhost",
		"blocking": true,
		"cost": 40,
		"max": 4
	},
	"GAZEBO": {
		"label": "Gazebo",
		"scene": preload("res://placeable/gazebo.tscn"),
		"ghostname": "GazebGhost",
		"blocking": true,
		"cost": 120,
		"max": 2
	},
	"TRANSENNA": {
		"label": "Transenna",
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


func get_max_count(obj: String) -> int:
	return OBJECTS[obj]["max"]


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


func _ready() -> void:
	_build_sell_popup()


func _process(delta: float) -> void:
	update_hover(get_viewport().get_mouse_position())
	_update_selling(delta)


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
		_handle_sell_input(event)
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
		return
	# I fondi si scalano solo alla conferma, non alla selezione.
	if not GameController.spend_union_funds(get_cost(_obj)):
		return
	var placement_position := _ghost.global_position + Vector3(0, 0.5, 0)
	var placement_yaw := _yaw
	_ghost.queue_free()
	_ghost = null
	add_block(placement_position, placement_yaw)


# Annulla la modalità costruzione con il tasto destro.
## Annulla il piazzamento in corso, se c'è (es. quando parte un dialogo).
func cancel_placement() -> void:
	if is_instance_valid(_ghost):
		_cancel_placement()


func _cancel_placement() -> void:
	_ghost.queue_free()
	_ghost = null


func add_block(world_position: Vector3, yaw: float) -> Node3D:
	var blocking: bool = OBJECTS[_obj]["blocking"]
	var placed: Node3D = OBJECTS[_obj]["scene"].instantiate()
	placed.add_to_group("placeables")
	# Tipo dell'elemento, per salvarlo e ricrearlo nella giornata successiva.
	placed.set_meta("placeable_id", _obj)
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
# VENDITA (tasto destro tenuto premuto sull'unità)
# ----------------------------------------

func _handle_sell_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT):
		return
	if event.pressed and interaction_enabled and is_instance_valid(_hovered):
		_selling = _hovered
		_sell_elapsed = 0.0
		get_viewport().set_input_as_handled()
	elif not event.pressed and is_instance_valid(_selling):
		_stop_selling()
		get_viewport().set_input_as_handled()


func _update_selling(delta: float) -> void:
	if not is_instance_valid(_selling):
		_stop_selling()
	elif _selling != _hovered or not interaction_enabled \
			or not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_stop_selling()
	if is_instance_valid(_selling):
		# Tempo reale: la notte accelerata (Engine.time_scale) non accorcia la vendita.
		_sell_elapsed += delta / Engine.time_scale if Engine.time_scale > 0.0 else delta
		if _sell_elapsed >= sell_hold_time:
			_sell(_selling)
			_stop_selling()
	_update_sell_popup()


func _stop_selling() -> void:
	_selling = null
	_sell_elapsed = 0.0


func get_sell_refund(obj: String) -> int:
	if not OBJECTS.has(obj):
		return 0
	return int(round(get_cost(obj) * sell_refund_ratio))


func _sell(unit: Node3D) -> void:
	var obj := String(unit.get_meta("placeable_id", ""))
	var blocking := unit.is_in_group("blocks")
	if unit == _hovered:
		_hovered = null
	# Fuori dai gruppi e dall'albero subito, così il flow field ricostruito non lo vede più.
	# tree_exited -> _on_placed_removed: l'unità torna disponibile e l'HUD si aggiorna.
	unit.remove_from_group("blocks")
	unit.remove_from_group("placeables")
	unit.get_parent().remove_child(unit)
	unit.queue_free()
	GameController.add_union_funds(get_sell_refund(obj))
	block_added.emit(blocking)


func _build_sell_popup() -> void:
	var layer := CanvasLayer.new()
	layer.name = "SellPopupLayer"
	layer.layer = 5
	add_child(layer)
	_sell_popup = PanelContainer.new()
	_sell_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sell_popup.visible = false
	layer.add_child(_sell_popup)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sell_popup.add_child(box)
	_sell_label = Label.new()
	_sell_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sell_label.add_theme_font_size_override("font_size", 16)
	box.add_child(_sell_label)
	_sell_bar = ProgressBar.new()
	_sell_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sell_bar.max_value = 1.0
	_sell_bar.step = 0.001
	_sell_bar.show_percentage = false
	_sell_bar.custom_minimum_size = Vector2(0, 10)
	box.add_child(_sell_bar)


# Popup sopra l'unità puntata: istruzioni, quote restituite e avanzamento.
func _update_sell_popup() -> void:
	var unit: Node3D = _selling if is_instance_valid(_selling) else _hovered
	if not is_instance_valid(unit) or not interaction_enabled or is_instance_valid(_ghost) or camera == null:
		_sell_popup.visible = false
		return
	var anchor := unit.global_position + Vector3(0, 2.2, 0)
	if camera.is_position_behind(anchor):
		_sell_popup.visible = false
		return
	_sell_label.text = "Tieni premuto il tasto destro per rimuovere l'unità (+%d quote)" \
			% get_sell_refund(String(unit.get_meta("placeable_id", "")))
	_sell_bar.value = clampf(_sell_elapsed / sell_hold_time, 0.0, 1.0) if is_instance_valid(_selling) else 0.0
	_sell_popup.visible = true
	_sell_popup.reset_size()
	_sell_popup.position = camera.unproject_position(anchor) - Vector2(_sell_popup.size.x * 0.5, _sell_popup.size.y)


# ----------------------------------------
# STRUTTURE TRA LE GIORNATE
# ----------------------------------------

## Strutture presenti ora: [{obj, position, yaw}, ...]. Si salva a fine giornata.
func snapshot_structures() -> Array:
	var saved := []
	for placed in get_children():
		if placed is Node3D and placed.is_in_group("placeables") and placed.has_meta("placeable_id") \
				and not placed.is_queued_for_deletion():
			saved.append({
				"obj": String(placed.get_meta("placeable_id")),
				"position": placed.global_position,
				"yaw": placed.rotation.y,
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
			add_block(entry["position"], entry["yaw"])
		else:
			refund += get_cost(obj)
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
