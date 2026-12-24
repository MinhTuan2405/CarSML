shader_type spatial;
render_mode cull_disabled, alpha_to_coverage;
// Lá cây và cây cảnh. COLOR.rgb: màu nhuộm; COLOR.a: lá nằm sâu trong tán thì nhỏ.
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

varying flat vec3 own_color;

void vertex() {
	own_color = INSTANCE_CUSTOM.a > 0.0 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	// Gió nhẹ: lá càng xa gốc càng đung đưa.
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * 1.3 + at.x * 0.7 + at.z * 0.5) + 0.5 * sin(TIME * 2.9 + at.x * 2.1 + at.y * 1.7);
	VERTEX.xz += sway * 0.012 * clamp(VERTEX.y * 0.25, 0.0, 1.6);
}

void fragment() {
	vec4 leaf = texture(leaves, UV);
	float inside = COLOR.a;
	ALBEDO = leaf.rgb * pow(COLOR.rgb, vec3(2.2)) * own_color * mix(0.5, 1.0, inside);
	// Ảnh thu nhỏ làm lá mỏng đi, bù lại để tán ở xa không trơ cành.
	ALPHA = clamp(leaf.a * (1.0 + max(0.0, textureQueryLod(leaves, UV).x) * 0.28), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(leaves, 0));
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ROUGHNESS = 0.8;
	// Phiến lá nhìn sượt mà phản chiếu mạnh thì trắng bệch từng mảng trên ngọn cây.
	SPECULAR = 0.06;
	BACKLIGHT = ALBEDO * 0.6;
	AO = mix(0.25, 1.0, inside);
	AO_LIGHT_AFFECT = 0.3;
}
