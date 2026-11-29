class_name DialogueLine
extends Resource

## Una battuta della scenetta: chi parla, da che lato dello schermo e cosa dice.

## Nome mostrato sopra il testo.
@export var speaker: String = ""
## Ritratto del personaggio. Se vuoto, resta quello già mostrato su quel lato.
@export var portrait: Texture2D
## Se vero il personaggio compare a destra, altrimenti a sinistra.
@export var on_right: bool = false
## Colore del nome (utile per distinguere i personaggi a colpo d'occhio).
@export var name_color: Color = Color(1, 0.85, 0.4)
## Testo della battuta. Supporta i tag BBCode ([b], [color=...], [wave]...).
@export_multiline var text: String = ""
