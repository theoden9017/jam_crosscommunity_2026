extends Node

@export var tracks: Array[AudioStream] = []
@export var bus_name: String = "Music"
@export var fade_in_duration: float = 0.6

@export var ambience_pool: Array[AudioStream] = []
@export var ambience_bus_name: String = "SFX"
@export var ambience_min_interval: float = 50.0
@export var ambience_max_interval: float = 80.0
@export var ambience_volume_db: float = -8.0
@export var ambience_fade_in: float = 1.0

var _player: AudioStreamPlayer
var _ambience_player: AudioStreamPlayer
var _last_index: int = -1
var _tween: Tween
var _ambience_tween: Tween
var _ambience_queue: Array[AudioStream] = []
var _ambience_timer: float = 0.0
var _ambience_active: bool = false


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.bus = bus_name
	add_child(_player)
	_player.finished.connect(_on_track_finished)
	
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.bus = ambience_bus_name
	add_child(_ambience_player)

	_reset_ambience_timer()

func _process(delta: float) -> void:
	if not _ambience_active or ambience_pool.is_empty():
		return
	if _ambience_player.playing:
		return

	_ambience_timer -= delta
	if _ambience_timer <= 0.0:
		_play_next_ambience()
		_reset_ambience_timer()

func start_pool(new_tracks: Array[AudioStream] = []) -> void:
	if not new_tracks.is_empty():
		tracks = new_tracks
	if not ambience_pool.is_empty():
		_ambience_active = true
	if tracks.is_empty():
		return
	if _player.playing:
		return
	_play_random_track()

func set_ambience_pool(new_ambience: Array[AudioStream]) -> void:
	ambience_pool = new_ambience
	_ambience_queue.clear()
	_ambience_active = not ambience_pool.is_empty()
	_reset_ambience_timer()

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
	

func _reset_ambience_timer() -> void:
	var min_t := minf(ambience_min_interval, ambience_max_interval)
	var max_t := maxf(ambience_min_interval, ambience_max_interval)
	_ambience_timer = randf_range(maxf(0.1, min_t), maxf(0.1, max_t))


func _play_next_ambience() -> void:
	if ambience_pool.is_empty() or _ambience_player == null:
		return

	if _ambience_queue.is_empty():
		_refill_ambience_queue()

	var next_stream: AudioStream = _ambience_queue.pop_front()
	if next_stream == null:
		return

	_ambience_player.bus = ambience_bus_name
	_ambience_player.pitch_scale = 1.0
	_ambience_player.stream = next_stream
	_ambience_player.volume_db = -24.0 if ambience_fade_in > 0.0 else ambience_volume_db
	_ambience_player.play()

	if ambience_fade_in > 0.0:
		if _ambience_tween:
			_ambience_tween.kill()
		_ambience_tween = create_tween()
		_ambience_tween.tween_property(_ambience_player, "volume_db", ambience_volume_db, ambience_fade_in)


func _refill_ambience_queue() -> void:
	var last_played: AudioStream = _ambience_player.stream
	_ambience_queue.clear()
	for stream in ambience_pool:
		if stream != null:
			_ambience_queue.append(stream)
	_ambience_queue.shuffle()

	if _ambience_queue.size() > 1 and _ambience_queue[0] == last_played:
		var first: AudioStream = _ambience_queue.pop_front()
		_ambience_queue.append(first)
