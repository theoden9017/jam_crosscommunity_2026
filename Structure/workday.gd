class_name Workday
extends Node

## Giornata lavorativa: tempo del livello, perdite dell'azienda e obiettivo dello sciopero.
##
## Ogni lavoratore ha un orario di arrivo previsto: il percorso normale del livello
## (senza strutture del giocatore) diviso per la sua velocità, più un margine.
## Solo quando è in ritardo rispetto a quell'orario costa all'azienda
## `productivity_per_second` euro al secondo, finché non arriva in sede.
## Chi viene convinto a scioperare non arriva più, quindi dal suo orario previsto
## costa fino a fine giornata. Se tutti arrivano in orario, la perdita è zero.
## Si vince appena le perdite raggiungono la soglia; si perde se la giornata finisce prima.
## I numeri (durata, capitale, soglia) stanno nella WaveTable del livello.

signal loss_changed(total_loss: float, loss_target: float)
## Valore dell'azienda campionato a intervalli regolari (per il grafico).
signal company_value_sampled(value: float)
signal day_won(total_loss: float)
signal day_lost(total_loss: float)

## Ogni quanti secondi aggiungere un punto al grafico.
@export_range(0.25, 10.0, 0.25, "suffix:s") var sample_interval: float = 2.0
## Margine sull'orario previsto: tempo teorico × tolleranza + secondi di grazia.
## Misurato: senza ostacoli un lavoratore impiega fino a ~1,5× il tempo teorico (folla, curve).
@export_range(1.0, 3.0, 0.05) var late_tolerance: float = 1.25
@export_range(0.0, 30.0, 0.5, "suffix:s") var late_grace: float = 4.0

var day_duration := 240.0
var day_start_hour := 9
var day_end_hour := 17
var company_capital := 5_000_000.0
var loss_target := 600_000.0

var elapsed := 0.0
var total_loss := 0.0
## Lavoratori in ritardo in questo momento (per strada oltre l'orario o convinti).
var late_workers := 0

var _flow_field: FlowField3D
# Lavoratori non ancora arrivati: instance_id -> [orario previsto, euro/s].
var _pending := {}
var _loss_rate := 0.0
var _sample_timer := 0.0
var _running := false
var _finished := false


## Legge durata, capitale e soglia dalla tabella del livello.
func setup(table: WaveTable, flow_field: FlowField3D = null) -> void:
	_flow_field = flow_field
	if table == null:
		push_warning("Workday: nessuna WaveTable, uso i valori di default.")
		return
	day_duration = table.day_duration
	day_start_hour = table.day_start_hour
	day_end_hour = table.day_end_hour
	company_capital = table.company_capital
	loss_target = table.loss_target


func start() -> void:
	elapsed = 0.0
	total_loss = 0.0
	late_workers = 0
	_pending.clear()
	_loss_rate = 0.0
	_sample_timer = 0.0
	_running = true
	_finished = false
	company_value_sampled.emit(company_capital)
	loss_changed.emit(total_loss, loss_target)


## Da collegare a MatchController.enemy_spawned (il nemico è già nella posizione di spawn).
func register_worker(enemy: Node) -> void:
	if _finished:
		return
	var due := elapsed + get_expected_travel_time(enemy)
	_pending[enemy.get_instance_id()] = [due, float(enemy.productivity_per_second)]
	enemy.arrived.connect(_on_worker_arrived, CONNECT_ONE_SHOT)


## Secondi concessi al lavoratore per arrivare in sede, margine compreso.
func get_expected_travel_time(enemy: Node) -> float:
	var speed: float = maxf(enemy.move_speed, 0.1)
	var length := INF
	if _flow_field:
		length = _flow_field.get_baseline_path_length(enemy.global_position)
	if is_inf(length):
		# Senza riferimento usa la distanza in linea d'aria dal target.
		length = enemy.global_position.distance_to(enemy._target_position)
	return length / speed * late_tolerance + late_grace


func _on_worker_arrived(enemy: Node, _stats: EnemyStats) -> void:
	_pending.erase(enemy.get_instance_id())


## Euro persi al secondo in questo momento.
func get_loss_rate() -> float:
	return _loss_rate


func get_company_value() -> float:
	return company_capital - total_loss


func get_progress() -> float:
	return clampf(elapsed / maxf(day_duration, 0.001), 0.0, 1.0)


## Ora del giorno simulata, es. "11:45".
func get_clock_text() -> String:
	var hours := lerpf(day_start_hour, day_end_hour, get_progress())
	var total_minutes := int(hours * 60.0)
	return "%02d:%02d" % [total_minutes / 60, total_minutes % 60]


## Numero di punti che il grafico avrà a fine giornata.
func get_sample_count() -> int:
	return int(ceil(day_duration / sample_interval)) + 1


func is_running() -> bool:
	return _running


func _process(delta: float) -> void:
	if not _running:
		return
	var step := minf(delta, day_duration - elapsed)
	elapsed += step
	_update_loss_rate()
	total_loss += _loss_rate * step
	_sample_timer += step
	if _sample_timer >= sample_interval:
		_sample_timer -= sample_interval
		company_value_sampled.emit(get_company_value())
	loss_changed.emit(total_loss, loss_target)

	if total_loss >= loss_target:
		_end(true)
	elif elapsed >= day_duration:
		_end(false)


# Somma il costo dei lavoratori che hanno superato il loro orario previsto.
func _update_loss_rate() -> void:
	_loss_rate = 0.0
	late_workers = 0
	for record in _pending.values():
		if elapsed >= record[0]:
			_loss_rate += record[1]
			late_workers += 1


func _end(won: bool) -> void:
	_running = false
	_finished = true
	company_value_sampled.emit(get_company_value())
	if won:
		day_won.emit(total_loss)
	else:
		day_lost.emit(total_loss)
