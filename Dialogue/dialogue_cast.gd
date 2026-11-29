class_name DialogueCast
extends Resource

## Personaggi e luoghi dei dialoghi + lettura dei file di dialogo (.txt).
##
## Formato del file:
##   # commento (riga ignorata, come le righe vuote)
##   @ sede_sindacato                      -> nuova scena nel luogo "sede_sindacato"
##   @ sede_sindacato: Sede, ore 6:30      -> stessa cosa, con una didascalia diversa
##   giulia: Testo della battuta, con [b]BBCode[/b] se serve.
##   marco (sx): forza il lato sinistro solo per questa battuta (dx = destro)
##   giulia: per andare a capo dentro una battuta scrivi \n
## Le battute prima del primo "@" formano una scena senza sfondo (si vede il livello).
## Id di personaggi o luoghi sconosciuti generano un avviso con il numero di riga.

@export var characters: Array[DialogueCharacter] = []
@export var locations: Array[DialogueLocation] = []

static var _line_regex := RegEx.create_from_string("^([a-z0-9_]+)\\s*(?:\\((sx|dx)\\))?\\s*:\\s*(.*)$")
static var _scene_regex := RegEx.create_from_string("^@\\s*([a-z0-9_]+)\\s*(?::\\s*(.*))?$")


func find_character(id: String) -> DialogueCharacter:
	for character in characters:
		if character and character.id == id:
			return character
	return null


func find_location(id: String) -> DialogueLocation:
	for location in locations:
		if location and location.id == id:
			return location
	return null


func load_dialogue(path: String) -> DialogueData:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Dialogo: impossibile aprire %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return null
	var data := DialogueData.new()
	var scene: DialogueScene = null
	var row_number := 0
	while not file.eof_reached():
		var row := file.get_line().strip_edges()
		row_number += 1
		if row.is_empty() or row.begins_with("#"):
			continue
		if row.begins_with("@"):
			scene = _parse_scene(row, path, row_number)
			data.scenes.append(scene)
			continue
		var line := _parse_line(row, path, row_number)
		if line == null:
			continue
		if scene == null:
			scene = DialogueScene.new()
			data.scenes.append(scene)
		scene.lines.append(line)
	return data


func _parse_scene(row: String, path: String, row_number: int) -> DialogueScene:
	var scene := DialogueScene.new()
	var found := _scene_regex.search(row)
	if found == null:
		push_warning("Dialogo %s:%d: scena non valida, serve '@ id_luogo' -> %s" % [path, row_number, row])
		return scene
	scene.location = find_location(found.get_string(1))
	if scene.location == null:
		push_warning("Dialogo %s:%d: luogo '%s' non presente nel cast" % [path, row_number, found.get_string(1)])
	var caption := found.get_string(2).strip_edges()
	if caption.is_empty() and scene.location:
		caption = scene.location.display_name
	scene.caption = caption
	return scene


func _parse_line(row: String, path: String, row_number: int) -> DialogueLine:
	var found := _line_regex.search(row)
	if found == null:
		push_warning("Dialogo %s:%d: riga non valida, serve 'id: testo' -> %s" % [path, row_number, row])
		return null
	var id := found.get_string(1)
	var line := DialogueLine.new()
	line.text = found.get_string(3).replace("\\n", "\n")
	var character := find_character(id)
	if character:
		line.speaker = character.display_name
		line.portrait = character.portrait
		line.name_color = character.name_color
		line.on_right = character.on_right
	else:
		push_warning("Dialogo %s:%d: personaggio '%s' non presente nel cast" % [path, row_number, id])
		line.speaker = id
	match found.get_string(2):
		"sx": line.on_right = false
		"dx": line.on_right = true
	return line
