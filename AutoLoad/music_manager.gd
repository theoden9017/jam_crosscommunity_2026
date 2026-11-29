extends Node

@export var tracks: Array[AudioStream] = []
@export var bus_name: String = "Music"
@export var fade_in_duration: float = 0.6

var _player: AudioStreamPlayer
var _last_index: int = -1
var _tween: Tween


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.bus = bus_name
	add_child(_player)
	_player.finished.connect(_on_track_finished)


func start_pool(new_tracks: Array[AudioStream] = []) -> void:
	if not new_tracks.is_empty():
		tracks = new_tracks
	if tracks.is_empty():
		return
	if _player.playing:
		return
	_play_random_track()


func _play_random_track() -> void:
	if tracks.is_empty():
		return

	var next_index := randi() % tracks.size()
	if tracks.size() > 1 and next_index == _last_index:
		next_index = (next_index + 1) % tracks.size()
	
	_player.bus = "Music"
	_player.pitch_scale = 1.0
	_last_index = next_index
	_player.stream = tracks[next_index]
	_player.volume_db = -24.0 if fade_in_duration > 0.0 else 0.0
	_player.play()

	if fade_in_duration > 0.0:
		if _tween:
			_tween.kill()
		_tween = create_tween()
		_tween.tween_property(_player, "volume_db", 0.0, fade_in_duration)


func _on_track_finished() -> void:
	_play_random_track()
	
