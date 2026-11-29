extends Control


@onready var master_volume: HSlider = $Panel/HBoxContainer/Settings/master_volume
@onready var music_volume: HSlider = $Panel/HBoxContainer/Settings/music_volume
@onready var effect_volume: HSlider = $Panel/HBoxContainer/Settings/effect_volume


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	master_volume.value = GameController._settings["master_volume"]
	music_volume.value = GameController._settings["music_volume"]
	effect_volume.value = GameController._settings["effects_volume"]

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _on_button_pressed() -> void:
	GameController.save_settings(GameController._settings)
	queue_free()


func _on_master_volume_drag_ended(value_changed: bool) -> void:
	GameController._settings["master_volume"] = master_volume.value
	GameController._update_volume("Master", master_volume.value)


func _on_music_volume_drag_ended(value_changed: bool) -> void:
	GameController._settings["music_volume"] = music_volume.value
	GameController._update_volume("Music", music_volume.value)


func _on_effect_volume_drag_ended(value_changed: bool) -> void:
	GameController._settings["effects_volume"] = effect_volume.value
	GameController._update_volume("SFX", effect_volume.value)

func _set_bus_volume(bus_name: String, linear_value: float) -> void:
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		return
	if linear_value <= 0.0001:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(linear_value))
