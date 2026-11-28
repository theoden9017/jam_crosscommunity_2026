shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Disco dell'area d'effetto: riempimento leggero + anello luminoso sul bordo.
uniform vec4 glow_color : source_color = vec4(1.0, 0.12, 0.08, 1.0);
// 0 = invisibile, 1 = pieno (animato dallo script per la dissolvenza).
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
// Spessore dell'anello, in frazione del raggio.
uniform float ring_width : hint_range(0.01, 0.5) = 0.07;
uniform float fill_alpha : hint_range(0.0, 1.0) = 0.16;
uniform float pulse_speed = 3.0;
// Ampiezza dello spicchio in radianti, centrato su -Z locale (TAU = cerchio intero).
uniform float sector_angle = 6.2831853;

varying vec2 local_xz;

void vertex() {
	local_xz = VERTEX.xz;
}

void fragment() {
	float d = length(UV * 2.0 - 1.0);
	if (d > 1.0) {
		discard;
	}
	// Spicchio: angolo rispetto al "davanti" (-Z locale) dell'unità.
	float half_sector = sector_angle * 0.5;
	float edge = 0.0;
	if (half_sector < 3.14159) {
		float angle = abs(atan(local_xz.x, -local_xz.y));
		if (angle > half_sector) {
			discard;
		}
		// Bordi dritti dello spicchio luminosi come l'arco (distanza dal bordo in frazione di raggio).
		float edge_distance = sin(half_sector - angle) * d;
		edge = 1.0 - smoothstep(ring_width * 0.3, ring_width * 1.5, edge_distance);
	}
	// Anello: sale verso il bordo, con un alone morbido verso l'interno.
	float ring = smoothstep(1.0 - ring_width * 3.0, 1.0 - ring_width * 0.4, d) * (1.0 - smoothstep(1.0 - ring_width * 0.4, 1.0, d));
	ring = max(ring, edge);
	// Riempimento più forte verso il bordo, quasi trasparente al centro.
	float fill = fill_alpha * smoothstep(0.0, 1.0, d);
	float pulse = 0.82 + 0.18 * sin(TIME * pulse_speed);
	// Il bordo è più chiaro del riempimento: con il glow dell'ambiente fa da bagliore.
	ALBEDO = glow_color.rgb * mix(1.0, 2.2, ring);
	ALPHA = clamp((ring * pulse + fill) * intensity, 0.0, 1.0);
}
