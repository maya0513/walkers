shader_type spatial;
render_mode diffuse_burley;
uniform vec4 ground_color : source_color = vec4(0.12, 0.15, 0.19, 1.0);
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 cell = abs(fract(world_pos.xz - 0.5) - 0.5) / max(fwidth(world_pos.xz), vec2(0.0001));
	float line = 1.0 - min(min(cell.x, cell.y), 1.0);
	ALBEDO = mix(ground_color.rgb, vec3(0.24, 0.29, 0.35), line * 0.55);
	ROUGHNESS = 0.92;
}
