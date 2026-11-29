class_name DialogueData
extends Resource

## Un dialogo completo: una o più scene, ognuna con il suo luogo e le sue battute.

@export var scenes: Array[DialogueScene] = []


func is_empty() -> bool:
	for scene in scenes:
		if scene and not scene.lines.is_empty():
			return false
	return true
