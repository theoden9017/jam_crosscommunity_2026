class_name DialogueScene
extends Resource

## Una scena del dialogo: un luogo (sfondo + didascalia) e le battute che vi avvengono.

## Luogo della scena. Vuoto = nessuno sfondo, si vede il livello oscurato.
@export var location: DialogueLocation
## Didascalia mostrata durante la scena (di solito il nome del luogo, a volte con l'ora).
@export var caption: String = ""
@export var lines: Array[DialogueLine] = []
