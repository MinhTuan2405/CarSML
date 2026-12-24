shader_type spatial;
// Quầng sáng quanh bóng đèn tín hiệu, luôn quay về người xem. INSTANCE_CUSTOM như lamp.gdshader.
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

const vec3 COLORS[3] = vec3[3](vec3(1.0, 0.05, 0.02), vec3(1.0, 0.45, 0.03), vec3(0.03, 1.0, 0.4));

uniform float strength = 0.30;

varying flat vec4 lamp;

void vertex() {
	lamp = INSTANCE_CUSTOM;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 toward = normalize(CAMERA_POSITION_WORLD - center);
	// Chỉ thấy từ phía mặt đèn; nhích về người xem để không chìm vào vỏ đèn.
	float seen = smoothstep(0.05, 0.4, dot(normalize(MODEL_MATRIX[2].xyz), toward));
	float size = lamp.w > 0.5 && lamp.z < 1.5 ? seen : 0.0;
	vec3 world = center + toward * 0.25 + (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float glow = pow(clamp(1.0 - r, 0.0, 1.0), 2.5);
	ALBEDO = COLORS[int(lamp.x + 0.5)] * strength * glow;
}
