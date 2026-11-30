extends Control



var settings := preload("res://Menu/settings.tscn")
var credits := preload("res://Menu/credits.tscn")
var quit_confirm := preload("res://Menu/quit_confirm.tscn")

# Finestra di crediti o conferma uscita aperta (una alla volta).
var _dialog: Node

#SOUND
@export var menu_music_pool: Array[AudioStream] = []
@export var hover_swish_sound: AudioStream
@export var click_sfx_pool: Array[AudioStream] = []
@export var start_game_voice: AudioStream
@export var hover_pitch_jitter: float = 0.08
@export var click_pitch_jitter: float = 0.07
@export var sfx_bus_name: String = "SFX"
@onready var _ui_sfx: AudioStreamPlayer = $UISfxPlayer
@onready var _voice_player: AudioStreamPlayer = get_node_or_null("VoiceSfxPlayer")
var _starting_game: bool = false
var _last_click_index: int = -1
#-----

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	if _voice_player == null:
		_voice_player = AudioStreamPlayer.new()
		_voice_player.name = "VoiceSfxPlayer"
		add_child(_voice_player)
	_voice_player.bus = sfx_bus_name
	
	MusicManager.start_pool(menu_music_pool)
	_connect_button_sounds(self)
	GameController._settings = GameController.load_settings(GameController._defaults)
	GameController.load_settings(GameController._settings) #Duplicati? 
	GameController._inGame = GameController.load_inGame(GameController._defaults_inGame)
	GameController.load_inGame(GameController._inGame)
	GameController._apply_settings()

func _connect_button_sounds(root: Node) -> void:
	for child in root.get_children():
		if child is BaseButton:
			child.mouse_entered.connect(_on_button_hover)
			child.pressed.connect(_on_button_click)
		_connect_button_sounds(child)

func _on_button_hover() -> void:
	if hover_swish_sound == null or _ui_sfx == null:
		return
	_ui_sfx.stream = hover_swish_sound
	_ui_sfx.pitch_scale = randf_range(1.0 - hover_pitch_jitter, 1.0 + hover_pitch_jitter)
	_ui_sfx.play()

func _on_button_click() -> void:
	if click_sfx_pool.is_empty() or _ui_sfx == null:
		return

	var next_index := randi() % click_sfx_pool.size()
	if click_sfx_pool.size() > 1 and next_index == _last_click_index:
		next_index = (next_index + 1) % click_sfx_pool.size()

	_last_click_index = next_index
	_ui_sfx.stream = click_sfx_pool[next_index]
	_ui_sfx.pitch_scale = randf_range(1.0 - click_pitch_jitter, 1.0 + click_pitch_jitter)
	_ui_sfx.play()

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

func _on_new_game_btm_pressed() -> void:
	if _starting_game:
		return
	_starting_game = true

	# Evita doppi clic mentre parte il vocale.
	var start_btn := get_node_or_null("NewGameBtm") as BaseButton
	if start_btn:
		start_btn.disabled = true

	if start_game_voice != null and _voice_player != null:
		_voice_player.stream = start_game_voice
		_voice_player.pitch_scale = 1.0
		_voice_player.play()
		await get_tree().create_timer(2.9).timeout
		
	GameController.start_new_game()


func _on_settings_btm_pressed() -> void:
	var settings_instance = settings.instantiate()
	add_child(settings_instance)


# Chiede conferma: il salvataggio e l'uscita li gestisce quit_confirm.gd.
func _on_end_btm_pressed() -> void:
	_open_dialog(quit_confirm)


func _on_credits_btm_pressed() -> void:
	_open_dialog(credits)


func _open_dialog(scene: PackedScene) -> void:
	if is_instance_valid(_dialog):
		return
	_dialog = scene.instantiate()
	add_child(_dialog)
