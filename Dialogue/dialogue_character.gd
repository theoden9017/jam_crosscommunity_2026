class_name DialogueCharacter
extends Resource

## Un personaggio dei dialoghi. Si definisce una volta sola e si usa in tutti i file .txt
## scrivendo il suo id all'inizio della riga (es. "giulia: Ciao!").

## Id usato nei file di dialogo (minuscolo, senza spazi: lettere, numeri, _).
@export var id: String = ""
## Nome mostrato sopra il testo.
@export var display_name: String = ""
@export var portrait: Texture2D
@export var name_color: Color = Color(1, 0.85, 0.4)
## Se vero compare di solito a destra. Nel file si può forzare con "id (sx):" o "id (dx):".
@export var on_right: bool = false
