class_name WaveTable
extends Resource

## Progressione delle ondate di un livello: una WaveData per ondata, in ordine.
## Si modifica dall'Inspector aprendo il .tres; per un nuovo livello basta duplicarlo.

@export var waves: Array[WaveData] = []

@export_group("Giornata lavorativa")
## Durata reale della giornata (livello), in secondi.
@export_range(30.0, 1800.0, 5.0, "suffix:s") var day_duration: float = 240.0
## Orari mostrati nell'HUD: la giornata va da day_start_hour a day_end_hour.
@export_range(0, 23, 1) var day_start_hour: int = 9
@export_range(1, 24, 1) var day_end_hour: int = 17

@export_group("Obiettivo sciopero")
## Valore iniziale dell'azienda (punto di partenza del grafico).
@export var company_capital: float = 5_000_000.0
## Perdita da far subire all'azienda entro la fine della giornata per vincere.
@export var loss_target: float = 1_000_000.0


func size() -> int:
	return waves.size()


func get_wave(index: int) -> WaveData:
	if index < 0 or index >= waves.size():
		return null
	return waves[index]
