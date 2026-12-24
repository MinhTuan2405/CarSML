shader_type spatial;
// Mặt đường của cảnh mẫu. UV: mét. UV2.x: 0 nhựa, 1 sơn vạch, 2 miếng vá. UV2.y: bề rộng nửa đường tại đó, 0 là không có vệt bánh.
uniform sampler2D colors : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normals : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughs : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 at = world.xz * 0.3;
	vec3 base = texture(colors, at).rgb;
	// Chia cho độ sáng trung bình của ảnh, nên hai số này quanh 1.
	float broad = texture(colors, world.xz * 0.021).g / 0.058;
	float spots = texture(colors, world.zx * 0.09 + 0.37).g / 0.058;
	vec3 albedo = base * vec3(0.80, 0.81, 0.83) * mix(0.62, 1.38, clamp(broad * 0.6 + spots * 0.6 - 0.7, 0.0, 1.0));
	float rough = texture(roughs, at).r;
	if (UV2.y > 0.0) {
		// Vệt bánh xe miết bóng, sẫm hơn; bụi đất dồn về mép đường.
		float x = abs(UV.x);
		float track = exp(-pow((x - 1.05) * 2.4, 2.0)) + exp(-pow((x - 2.75) * 2.4, 2.0));
		float edge = smoothstep(UV2.y - 1.5, UV2.y - 0.1, x);
		albedo *= 1.0 - 0.14 * track;
		rough -= 0.12 * track;
		albedo = mix(albedo, vec3(0.105, 0.093, 0.078), edge * 0.5 * clamp(spots, 0.3, 1.0));
	}
	if (UV2.x > 1.5) {
		albedo *= 0.62;
	} else if (UV2.x > 0.5) {
		// Sơn mòn theo hạt nhựa: chỗ nhô lên thì trơ nhựa.
		float grain = texture(colors, at * 2.3).g / 0.058;
		float wear = smoothstep(0.74, 1.12, grain * 0.6 + spots * 0.32 + broad * 0.12);
		albedo = mix(albedo, vec3(0.56, 0.55, 0.52) * (0.75 + 0.25 * broad), 0.1 + 0.8 * wear);
		rough = mix(rough, 0.6, wear);
	}
	ALBEDO = albedo;
	ROUGHNESS = clamp(rough, 0.35, 1.0);
	NORMAL_MAP = texture(normals, at).rgb;
	NORMAL_MAP_DEPTH = 0.8;
	SPECULAR = 0.4;
	AO = 0.9;
}
