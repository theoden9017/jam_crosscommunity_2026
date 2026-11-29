extends Node

const map1 := "res://Levels/level1.tscn"
const map2 := "res://Levels/level2.tscn"
const map3 := "res://Levels/level3.tscn"
const PATH_SETTINGS := "user://ccjam_settings.cfg"
const PATH_GAME := "user://ccjam_game.cfg"

var actual_level = 1
var StrikeDays = 1
var CurrentWorkers = 0

# ----------------------------------------
# PROGRESSIONE: livelli (mappe) e giornate di sciopero (nodi ParteN del livello)
# ----------------------------------------
## Mappe in ordine di gioco.
const LEVELS: Array[String] = [map1, map2, map3]
## Dove andare dopo l'ultimo livello.
const END_SCENE := "res://Menu/main.tscn"
## Dopo una giornata persa: false = si ripete la stessa giornata, true = si riparte dal giorno 1.
const RETRY_FROM_FIRST_DAY := false

## Indice del livello corrente in LEVELS (0 = primo).
var level_index := 0
## Indice della giornata corrente (0 = Parte1).
var day_index := 0
## Numero di giornate del livello corrente: lo imposta LevelCore contando le ParteN.
var days_in_level := 1
## Strutture del giocatore all'inizio della giornata corrente (restano tra le Parti
## dello stesso livello, si azzerano al cambio di livello). Vedi BlockPlacing.snapshot_structures.
var saved_structures: Array = []


func start_new_game() -> void:
	level_index = 0
	day_index = 0
	saved_structures.clear()
	_load_current_day()


func is_last_day() -> bool:
	return day_index >= days_in_level - 1


## Giornata vinta: passa al giorno dopo o, finite le Parti, al livello successivo.
## structures: le strutture da portare nella giornata successiva (stesso livello).
func complete_day(structures: Array = []) -> void:
	if is_last_day():
		level_index += 1
		day_index = 0
		saved_structures.clear()
	else:
		day_index += 1
		saved_structures = structures.duplicate(true)
	if level_index >= LEVELS.size():
		level_index = 0
		day_index = 0
		_save_progress()
		SceneTransition.change_scene(END_SCENE)
		return
	_load_current_day()


## Giornata persa: si ricarica la stessa giornata (o il giorno 1, vedi RETRY_FROM_FIRST_DAY).
## Le strutture tornano com'erano all'inizio della giornata persa.
func retry_day() -> void:
	if RETRY_FROM_FIRST_DAY:
		day_index = 0
		saved_structures.clear()
	_load_current_day()


## Ricomincia il livello corrente dal giorno 1, senza strutture (menu di pausa).
## Le scene fuori da LEVELS (es. stage01) vengono semplicemente ricaricate.
func restart_level(current_scene_path: String) -> void:
	saved_structures.clear()
	if LEVELS.find(current_scene_path) < 0:
		SceneTransition.change_scene(current_scene_path)
		return
	level_index = LEVELS.find(current_scene_path)
	day_index = 0
	_load_current_day()


## Se il livello è stato avviato direttamente dall'editor (F6), allinea gli indici alla scena.
func sync_with_scene(scene_path: String) -> void:
	var index := LEVELS.find(scene_path)
	if index >= 0 and index != level_index:
		level_index = index
		day_index = 0
		saved_structures.clear()
	_update_counters()


func _load_current_day() -> void:
	_update_counters()
	_save_progress()
	SceneTransition.change_scene(LEVELS[level_index])


func _update_counters() -> void:
	actual_level = level_index + 1
	StrikeDays = day_index + 1


func _save_progress() -> void:
	_inGame["actual_level"] = actual_level
	_inGame["strike_days"] = StrikeDays
	save_inGame(_inGame)

# Casse sindacali: si riempiono con le quote dei lavoratori convinti
# e si svuotano costruendo strutture.
signal union_funds_changed(new_amount: int)
const STARTING_UNION_FUNDS := 100
var UnionFunds: int = STARTING_UNION_FUNDS

var _settings: Dictionary
var _awaiting_action := StringName()
var _defaults := {
	"master_volume": 1.0, "music_volume": 1.0, "effects_volume": 1.0
}

var _inGame: Dictionary
var _defaults_inGame := {
	"actual_level": 1, "strike_days": 1
}


# Da chiamare all'inizio di ogni giornata.
func reset_union_funds() -> void:
	UnionFunds = STARTING_UNION_FUNDS
	union_funds_changed.emit(UnionFunds)

func add_union_funds(amount: int) -> void:
	if amount <= 0:
		return
	UnionFunds += amount
	union_funds_changed.emit(UnionFunds)

func can_afford(cost: int) -> bool:
	return UnionFunds >= cost

# Restituisce false (e non scala nulla) se i fondi non bastano.
func spend_union_funds(cost: int) -> bool:
	if not can_afford(cost):
		return false
	UnionFunds -= cost
	union_funds_changed.emit(UnionFunds)
	return true


static func load_settings(defaults: Dictionary) -> Dictionary:
	var values := defaults.duplicate(true)
	var config := ConfigFile.new()
	if config.load(PATH_SETTINGS) != OK:
		return values
	for key in defaults:
		values[key] = config.get_value("settings", key, defaults[key])
	return values

static func load_inGame(defaults: Dictionary) -> Dictionary:
	var values := defaults.duplicate(true)
	var config := ConfigFile.new()
	if config.load(PATH_GAME) != OK:
		return values
	for key in defaults:
		values[key] = config.get_value("game", key, defaults[key])
	return values

static func save_settings(values: Dictionary) -> void:
	var config := ConfigFile.new()
	for key in values:
		config.set_value("settings", key, values[key])
	config.save(PATH_SETTINGS)
	
static func save_inGame(values: Dictionary) -> void:
	var config := ConfigFile.new()
	for key in values:
		config.set_value("game", key, values[key])
	config.save(PATH_GAME)

func _apply_settings() -> void:
	if _settings.is_empty():
		return
		
	_update_volume("Master", _settings["master_volume"])
	_update_volume("Music", _settings["music_volume"])
	_update_volume("Effect", _settings["effects_volume"])

func _update_volume(bus_name: String,  linear_value: float):
	var bus := AudioServer.get_bus_index(bus_name) 
	if bus <0:
		return
	else:
		AudioServer.set_bus_mute(bus, linear_value <= 0.0)
		if linear_value > 0.0:
			AudioServer.set_bus_volume_db(bus, linear_to_db(linear_value))
