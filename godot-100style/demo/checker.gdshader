shader_type spatial;
render_mode diffuse_lambert;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = floor(world_pos.xz * 2.0);
	float checker = mod(cell.x + cell.y, 2.0);
	ALBEDO = mix(vec3(0.62, 0.65, 0.68), vec3(0.42, 0.45, 0.49), checker);
	ROUGHNESS = 1.0;
}
