class_name DialogueLocation
extends Resource

## Un luogo dei dialoghi. Nei file .txt si apre una scena in questo luogo con "@ id".

## Id usato nei file di dialogo (minuscolo, senza spazi: lettere, numeri, _).
@export var id: String = ""
## Didascalia mostrata in alto a sinistra (es. "Sede del sindacato"). Vuota = nessuna.
@export var display_name: String = ""
## Immagine a tutto schermo dietro i personaggi. Vuota = si vede il livello oscurato.
@export var background: Texture2D
