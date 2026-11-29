class_name EnemyStats
extends Resource

## Statistiche di un tipo di lavoratore. Crea un nuovo .tres per ogni tipo.

## Nomi dei nodi MeshInstance3D sotto enemy.tscn/Skeleton3D, nello stesso ordine di `models`.
const MODEL_NODES: Array[String] = ["general", "operaio", "incamiciato", "dirigente"]

@export var display_name: String = "Lavoratore"

@export_group("Vita")
## Quanta "persuasione" serve per convincerlo a scioperare.
@export var max_health: float = 100.0

@export_group("Movimento")
@export var move_speed: float = 3.0
@export var acceleration: float = 12.0
@export var turn_speed_degrees: float = 240.0

@export_group("Ricompensa")
## Quota sindacale versata nelle casse quando viene convinto.
@export var union_dues: int = 10

@export_group("Economia azienda")
## Euro di produzione che l'azienda perde ogni secondo in cui questo lavoratore
## non è al lavoro: mentre è per strada e, se convinto a scioperare, per il resto della giornata.
@export var productivity_per_second: float = 100.0

@export_group("Aspetto")
## Modelli possibili per questo tipo: se ne selezioni più di uno, ogni lavoratore
## ne riceve uno a caso tra quelli selezionati. Nessuno = Generale.
@export_flags("Generale", "Operaio", "Incamiciato", "Dirigente") var models: int = 1
## Moltiplica il colore del materiale, per distinguere i tipi a colpo d'occhio.
@export var tint: Color = Color.WHITE
## Moltiplica la scala del modello (solo grafica, non la collisione).
@export var model_scale: float = 1.0

## Nome del nodo mesh da mostrare, scelto a caso tra i modelli selezionati.
func pick_model_node() -> String:
	var choices: Array[String] = []
	for i in MODEL_NODES.size():
		if models & (1 << i):
			choices.append(MODEL_NODES[i])
	return choices.pick_random() if not choices.is_empty() else MODEL_NODES[0]


@export_group("Endless")
## Probabilità relativa di comparire nella modalità endless (0 = mai).
@export var endless_weight: float = 1.0
