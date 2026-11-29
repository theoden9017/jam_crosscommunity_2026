class_name DialogueBox
extends CanvasLayer

## Dialogo a schermo, stile visual novel: sfondo del luogo, ritratti a sinistra/destra,
## box del testo in basso con effetto macchina da scrivere.
## Uso: await dialogue_box.play_file("res://Dialogue/stage01/intro.txt")
##   (oppure await dialogue_box.play(dialogue_data) con una DialogueData già pronta)
## Clic / Spazio / Invio: completa la battuta o passa alla successiva. "Salta" chiude tutto.
## Tra una scena e l'altra c'è una dissolvenza in nero; i ritratti ripartono da zero.
## Il nodo è PAUSABLE: con il menu di pausa (Esc) si ferma anche il dialogo.

signal finished

## Velocità dell'effetto macchina da scrivere.
@export_range(5.0, 200.0, 1.0, "suffix:car/s") var chars_per_second: float = 45.0
## Durata della dissolvenza in entrata e in uscita dal dialogo.
@export_range(0.0, 2.0, 0.05, "suffix:s") var fade_duration: float = 0.3
## Durata di ciascuna metà della dissolvenza in nero tra due scene.
@export_range(0.0, 2.0, 0.05, "suffix:s") var scene_fade_duration: float = 0.35
## Colore applicato al ritratto di chi NON sta parlando.
@export var inactive_tint: Color = Color(0.4, 0.4, 0.45, 1.0)
## Personaggi e luoghi usati per leggere i file di dialogo (assegnato nella scena: Dialogue/cast.tres).
@export var cast: DialogueCast

@onready var _root: Control = $Root
@onready var _background: TextureRect = $Root/Background
@onready var _portrait_left: TextureRect = $Root/PortraitLeft
@onready var _portrait_right: TextureRect = $Root/PortraitRight
@onready var _name_label: Label = $Root/Box/Margin/VBox/Name
@onready var _text: RichTextLabel = $Root/Box/Margin/VBox/Text
@onready var _hint: Label = $Root/Box/Margin/VBox/Hint
@onready var _caption_panel: Control = $Root/Caption
@onready var _caption_label: Label = $Root/Caption/Margin/Label
@onready var _skip_button: Button = $Root/Skip
@onready var _fade: ColorRect = $Root/Fade

var _scenes: Array[DialogueScene] = []
var _scene_index := -1
var _line_index := -1
var _typing: Tween
var _playing := false
# Vero durante il cambio di scena: gli input vengono ignorati.
var _changing_scene := false


func _ready() -> void:
	_root.visible = false
	_root.gui_input.connect(_on_root_gui_input)
	_skip_button.pressed.connect(_finish)


## Legge un file di dialogo (.txt) e lo mostra; ritorna quando è finito.
func play_file(path: String) -> void:
	if path.is_empty() or cast == null:
		return
	await play(cast.load_dialogue(path))


## Mostra il dialogo e ritorna quando è finito (o è stato saltato).
func play(data: DialogueData) -> void:
	if data == null or data.is_empty():
		return
	_scenes = data.scenes
	_scene_index = -1
	_line_index = -1
	_playing = true
	_changing_scene = false
	_fade.color.a = 0.0
	_root.visible = true
	_root.modulate.a = 0.0
	create_tween().tween_property(_root, "modulate:a", 1.0, fade_duration)
	_next_line()
	await finished


func is_playing() -> bool:
	return _playing


func _unhandled_input(event: InputEvent) -> void:
	if not _playing:
		return
	if event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_advance()


# I clic arrivano qui perché Root blocca il mouse (così non arrivano al livello sotto).
func _on_root_gui_input(event: InputEvent) -> void:
	if _playing and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_advance()


# Primo input: completa la battuta. Secondo input: passa alla prossima.
func _advance() -> void:
	if _changing_scene:
		return
	if _typing and _typing.is_running():
		_typing.kill()
		_text.visible_ratio = 1.0
		_hint.visible = true
	else:
		_next_line()


func _next_line() -> void:
	_line_index += 1
	# Finite le battute della scena (o all'inizio): passa alla prossima scena non vuota.
	while _scene_index < 0 or _line_index >= _scenes[_scene_index].lines.size():
		_scene_index += 1
		_line_index = 0
		if _scene_index >= _scenes.size():
			_finish()
			return
		if _scenes[_scene_index].lines.is_empty():
			continue
		if _scene_index == 0:
			_apply_scene(_scenes[_scene_index])
		else:
			await _change_scene(_scenes[_scene_index])
			if not _playing:
				return
	_show_line(_scenes[_scene_index].lines[_line_index])


# Dissolvenza in nero, cambio di sfondo e personaggi, dissolvenza in uscita.
func _change_scene(scene: DialogueScene) -> void:
	_changing_scene = true
	if _typing:
		_typing.kill()
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", 1.0, scene_fade_duration)
	await tween.finished
	_apply_scene(scene)
	tween = create_tween()
	tween.tween_property(_fade, "color:a", 0.0, scene_fade_duration)
	await tween.finished
	_changing_scene = false


func _apply_scene(scene: DialogueScene) -> void:
	var background: Texture2D = scene.location.background if scene.location else null
	_background.texture = background
	_background.visible = background != null
	_caption_label.text = scene.caption
	_caption_panel.visible = not scene.caption.is_empty()
	_portrait_left.texture = null
	_portrait_right.texture = null
	_name_label.text = ""
	_text.text = ""
	_hint.visible = false


func _show_line(line: DialogueLine) -> void:
	var active: TextureRect = _portrait_right if line.on_right else _portrait_left
	var other: TextureRect = _portrait_left if line.on_right else _portrait_right
	if line.portrait:
		active.texture = line.portrait
	active.modulate = Color.WHITE
	other.modulate = inactive_tint
	_name_label.text = line.speaker
	_name_label.add_theme_color_override("font_color", line.name_color)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if line.on_right \
			else HORIZONTAL_ALIGNMENT_LEFT
	_text.text = line.text
	_text.visible_characters = 0
	_hint.visible = false
	var total := _text.get_total_character_count()
	_typing = create_tween()
	_typing.tween_property(_text, "visible_characters", total, total / chars_per_second)
	_typing.tween_callback(func(): _hint.visible = true)


func _finish() -> void:
	if not _playing:
		return
	_playing = false
	_changing_scene = false
	if _typing:
		_typing.kill()
	var tween := create_tween()
	tween.tween_property(_root, "modulate:a", 0.0, fade_duration)
	await tween.finished
	_root.visible = false
	finished.emit()
