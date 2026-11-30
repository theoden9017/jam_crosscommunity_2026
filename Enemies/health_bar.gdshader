shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// Barra della vita dei lavoratori: un rettangolo sempre rivolto alla camera.
// La parte verde va da sinistra fino a "health" (0..1), impostato per ogni lavoratore.

uniform float health : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.25, 0.85, 0.3, 1.0);
// Traccia della vita persa (alpha 0 = solo barra verde).
uniform vec4 back_color : source_color = vec4(0.0, 0.0, 0.0, 0.35);

void vertex() {
	// Billboard: orientato come la camera, alla posizione del nodo, senza la sua scala.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	bool filled = UV.x <= health;
	vec4 color = filled ? fill_color : back_color;
	if (color.a <= 0.0) {
		discard;
	}
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
