
extends Control

var values: Array[float] = []

@export var line_color := Color("#FF5555")
@export var threshold_color := Color("#FFD166")

## Valore (in %) della soglia da raggiungere; < 0 = nessuna linea.
var threshold := -1.0
## Fondo della scala verticale (in %): il grafico va da qui a 100.
var floor_value := 0.0
## Punti totali previsti (asse X fisso sulla giornata); 0 = si allarga coi punti.
var capacity := 0

func _draw() -> void:

	var chart_size = size

	# Griglia
	for i in range(1, 4):
		var y = chart_size.y * i / 4.0

		draw_line(
			Vector2(0, y),
			Vector2(chart_size.x, y),
			Color("#344653"),
			1.0
		)

	# Soglia da raggiungere (linea tratteggiata).
	if threshold >= 0.0:
		var t_floor: float = minf(floor_value, threshold)
		var t_range: float = maxf(100.0 - t_floor, 1.0)
		var t_y: float = chart_size.y * (1.0 - (threshold - t_floor) / t_range)
		draw_dashed_line(Vector2(0, t_y), Vector2(chart_size.x, t_y), threshold_color, 1.5, 6.0)

	if values.size() < 2:
		return

	var points := PackedVector2Array()

	var min_value = minf(floor_value, threshold) if threshold >= 0.0 else floor_value
	var max_value = 100.0

	for value in values:
		min_value = minf(min_value, value)
		max_value = maxf(max_value, value)

	var value_range = maxf(max_value - min_value, 1.0)

	for i in range(values.size()):

		var slots: int = maxi(capacity, values.size())
		var x = float(i) / (slots - 1) * chart_size.x

		var normalized = (
			values[i] - min_value
		) / value_range

		var y = chart_size.y * (1.0 - normalized)

		points.append(Vector2(x, y))

	# Area sotto il grafico
	var polygon := PackedVector2Array()

	polygon.append(Vector2(0, chart_size.y))

	for point in points:
		polygon.append(point)

	polygon.append(Vector2(points[-1].x, chart_size.y))

	draw_colored_polygon(
		polygon,
		Color(line_color, 0.12)
	)

	# Linea
	draw_polyline(
		points,
		line_color,
		2.0,
		true
	)

	# Punto finale
	draw_circle(
		points[-1],
		3.5,
		line_color
	)


## Imposta soglia, fondo scala e numero di punti previsti.
func configure(new_threshold: float, new_floor: float, new_capacity: int) -> void:
	threshold = new_threshold
	floor_value = new_floor
	capacity = new_capacity
	queue_redraw()


func update_chart(new_values: Array[float]) -> void:

	values = new_values
	queue_redraw()
