extends Control

signal strillone_selected
signal volantinatore_selected
signal stricioni_selected
signal gazebo_selected
signal transenna_selected
## Premuto il pulsante del pannello di fine giornata (vedi show_result).
signal result_confirmed
## Il giocatore ha scelto una nuova velocità con il pulsante avanti veloce.
signal speed_requested(speed: float)

## Velocità selezionabili con il pulsante avanti veloce (un clic passa alla successiva).
const PLAYER_SPEEDS: Array[float] = [1.0, 2.0, 3.0]

@onready var days_of_strike: Label = $TopPanel/daysOfStrike
@onready var union_funds: Label = $TopPanel/unionFunds
@onready var wave_info: Label = $TopPanel/waveInfo
@onready var market_widget: PanelContainer = $MarketWidget
@onready var loss_label: Label = $TopPanel/lossLabel
@onready var day_clock: Label = $TopPanel/dayClock
@onready var loss_bar: ProgressBar = $TopPanel/lossBar
@onready var panel_result: Panel = $TempPanel
@onready var day_result: Label = $TempPanel/dayResult
@onready var speed_button: Button = $TopPanel/SpeedButton

#SOUND 
@export var victory_sound: AudioStream
@export var defeat_sound: AudioStream
@export var sfx_bus_name: String = "SFX"
@onready var _sfx_player: AudioStreamPlayer = get_node_or_null("ResultSfxPlayer")
#-----

# Pulsante dell'HUD per ogni elemento piazzabile (chiavi = nomi in BlockPlacing.OBJECTS).
@onready var _build_buttons := {
	"STRILLONE": $BottomPanel2/Strillone,
	"VOLANTINATORE": $BottomPanel2/Volantinatore,
	"GAZEBO": $BottomPanel2/Gazebo,
	"STRISCIONE": $BottomPanel2/Striscioni,
	"TRANSENNA": $BottomPanel2/Transenna,
}

var _block_placing: Node
var _workday: Workday
# Moltiplicatore del tempo mostrato accanto all'orologio (1 = velocità normale).
var _time_speed := 1.0
# Posizione corrente in PLAYER_SPEEDS.
var _speed_index := 0
var _match_controller: Node
var _wave_number := 0
var _total_waves := -1


func _ready() -> void:
	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer.new()
		_sfx_player.name = "ResultSfxPlayer"
		add_child(_sfx_player)
	_sfx_player.bus = sfx_bus_name
	_sfx_player.process_mode = Node.PROCESS_MODE_ALWAYS
	GameController.union_funds_changed.connect(_on_union_funds_changed)
	_on_union_funds_changed(GameController.UnionFunds)


## Collega l'HUD al sistema di piazzamento per mostrare costi e disponibilità.
func bind_block_placing(block_placing: Node) -> void:
	_block_placing = block_placing
	_block_placing.inventory_changed.connect(refresh_build_buttons)
	refresh_build_buttons()


## Collega l'HUD alla giornata lavorativa: obiettivo, orologio e grafico dell'Index.
func bind_workday(workday: Workday) -> void:
	_workday = workday
	market_widget.setup(workday.company_capital, workday.loss_target, workday.get_sample_count())
	workday.loss_changed.connect(_on_loss_changed)
	workday.company_value_sampled.connect(market_widget.update_money)
	_on_loss_changed(workday.total_loss, workday.loss_target)


func _on_loss_changed(total_loss: float, loss_target: float) -> void:
	loss_label.text = "Perdite azienda: %s / %s €" % [_format_euro(total_loss), _format_euro(loss_target)]
	loss_bar.value = clampf(total_loss / maxf(loss_target, 1.0), 0.0, 1.0)
	day_clock.text = _workday.get_clock_text() if _workday else ""


## Velocità effettiva del tempo, mostrata sul pulsante avanti veloce.
## Lo chiama il livello (anche per la notte accelerata e a fine giornata).
func set_time_speed(speed: float) -> void:
	_time_speed = speed
	var index := PLAYER_SPEEDS.find(speed)
	if index >= 0:
		_speed_index = index
	var arrows := "▶" if speed <= 1.0 else ("▶▶" if speed <= 2.0 else "▶▶▶")
	speed_button.text = "%s ×%d" % [arrows, int(speed)]
	if _workday:
		_on_loss_changed(_workday.total_loss, _workday.loss_target)


## Attiva o disattiva il pulsante avanti veloce (spento durante intro, notte e fine giornata).
func set_speed_control_enabled(enabled: bool) -> void:
	speed_button.disabled = not enabled


func _on_speed_button_pressed() -> void:
	_speed_index = (_speed_index + 1) % PLAYER_SPEEDS.size()
	speed_requested.emit(PLAYER_SPEEDS[_speed_index])


## Mostra il pannello del risultato. Lo chiama il livello, dopo l'eventuale dialogo di fine.
func show_day_result(won: bool, total_loss: float) -> void:
	if won:
		day_result.text = "Sciopero riuscito! L'azienda ha perso %s €" % _format_euro(total_loss)
	else:
		day_result.text = "Fine turno: obiettivo mancato (%s €)" % _format_euro(total_loss)
	day_result.visible = true
	panel_result.visible = true

func _play_result_sound(stream: AudioStream) -> void:
	print("Result SFX: ", stream, " | bus: ", _sfx_player.bus)
	if stream == null or _sfx_player == null:
		return
	_sfx_player.stream = stream
	_sfx_player.pitch_scale = 1.0
	_sfx_player.play()

## Pannello di fine giornata con un pulsante (es. "Giorno successivo", "Riprova").
## Quando viene premuto emette result_confirmed.
func show_result(won: bool, message: String, button_text: String) -> void:
	if won:
		_play_result_sound(victory_sound)
	else:
		_play_result_sound(defeat_sound)

	day_result.text = message
	day_result.visible = true
	panel_result.visible = true
	var button := panel_result.get_node_or_null("ResultButton") as Button
	if button == null:
		button = Button.new()
		button.name = "ResultButton"
		button.custom_minimum_size = Vector2(220, 44)
		button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		button.position.y -= 56
		button.pressed.connect(func():
			button.disabled = true
			result_confirmed.emit())
		panel_result.add_child(button)
	button.text = button_text
	button.disabled = false
	button.visible = true
	button.grab_focus()


func format_euro(value: float) -> String:
	return _format_euro(value)


# 1234567.8 -> "1.234.568"
func _format_euro(value: float) -> String:
	var raw := str(int(round(value)))
	var result := ""
	var counter := 0
	for i in range(raw.length() - 1, -1, -1):
		result = raw[i] + result
		counter += 1
		if counter % 3 == 0 and i > 0:
			result = "." + result
	return result


## Collega l'HUD al MatchController per mostrare l'ondata corrente.
func bind_match_controller(match_controller: Node) -> void:
	_match_controller = match_controller
	_total_waves = match_controller.get_total_waves()
	match_controller.wave_started.connect(_on_wave_started)
	match_controller.all_waves_spawned.connect(_on_all_waves_spawned)


func _process(delta: float) -> void:
	updateHUD()


func updateHUD():
	days_of_strike.text = str(GameController.StrikeDays)
	_update_wave_info()


func _on_union_funds_changed(amount: int) -> void:
	union_funds.text = str(amount)
	refresh_build_buttons()


# Disattiva i pulsanti se mancano fondi o unità e mostra costo e disponibilità.
func refresh_build_buttons() -> void:
	if _block_placing == null:
		return
	for obj in _build_buttons:
		var button: Button = _build_buttons[obj]
		var cost: int = _block_placing.get_cost(obj)
		var remaining: int = _block_placing.get_remaining(obj)
		button.text = "%s\n%d quote · %d/%d" % [
			_block_placing.OBJECTS[obj]["label"], cost, remaining, _block_placing.get_max_count(obj)
		]
		button.disabled = not _block_placing.can_start_placement(obj)
		if remaining <= 0:
			button.tooltip_text = "Limite raggiunto"
		elif not GameController.can_afford(cost):
			button.tooltip_text = "Fondi insufficienti"
		else:
			button.tooltip_text = ""


func _on_wave_started(wave_number: int, total_waves: int) -> void:
	_wave_number = wave_number
	_total_waves = total_waves


func _on_all_waves_spawned() -> void:
	_wave_number = -1


func _update_wave_info() -> void:
	if _match_controller == null:
		wave_info.text = ""
		return
	if _wave_number < 0:
		wave_info.text = "Ultima ondata in campo"
		return
	var label := "Ondata %d" % maxi(_wave_number, 0)
	if _total_waves > 0:
		label += "/%d" % _total_waves
	var countdown: float = _match_controller.get_time_to_next_wave()
	if countdown > 0.0:
		label = "Prossima ondata tra %ds" % ceili(countdown)
	wave_info.text = label




#------ Buttons -----------
func _on_volantinatore_pressed() -> void:
	volantinatore_selected.emit()

func _on_striscioni_pressed() -> void:
	stricioni_selected.emit()

func _on_strillone_pressed() -> void:
	strillone_selected.emit()

func _on_index_button_pressed() -> void:
	market_widget.visible= true

func _on_market_widget_closed() -> void:
	market_widget.visible= false

func _on_gazebo_pressed() -> void:
	gazebo_selected.emit()

func _on_transenna_pressed() -> void:
	transenna_selected.emit()
