shader_type spatial;
// Quầng sáng của đèn xe do máy lái lúc trời tối, luôn quay về người xem. Bốn ô vuông trong một lưới; đỉnh nào cũng nằm ở tâm đèn, UV là góc
// của ô, NORMAL là hướng đèn chiếu, UV2.x là mã đèn. `lit` như trong car_lamps.gdshader.
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled, fog_disabled;

instance uniform vec4 lit = vec4(0.0);

// Bề rộng quầng ở gần, m; ở xa thì không nhỏ hơn phần này của khoảng cách, để đèn còn thấy được như một điểm sáng.
const float SIZE = 0.9;
const float FAR_SIZE = 0.011;
// Quầng mờ dần theo sương, 1/m.
const float HAZE = 0.0022;

varying flat vec3 color;

void vertex() {
	vec3 center = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 to_eye = CAMERA_POSITION_WORLD - center;
	float distance_to_eye = length(to_eye);
	vec3 toward = to_eye / distance_to_eye;
	float facing = dot(normalize(mat3(MODEL_MATRIX) * NORMAL), toward);
	bool front = UV2.x < 1.5;
	// Đèn chiếu gần chúc xuống nên chỉ gắt khi nhìn thẳng vào; đèn hậu tỏa rộng.
	float seen = front ? smoothstep(0.2, 1.0, facing) : smoothstep(0.0, 0.5, facing);
	float power = front ? 0.55 * lit.x : (lit.y > 1.5 ? 0.42 : 0.10 * lit.y);
	color = (front ? vec3(1.0, 0.95, 0.85) : vec3(1.0, 0.05, 0.02)) * power * seen * exp(-distance_to_eye * HAZE);
	float size = max(SIZE, distance_to_eye * FAR_SIZE) * (front ? 1.0 : 0.7);
	// Nhích về người xem để không chìm vào kính đèn. Camera nằm sát đèn thì thôi vẽ.
	vec2 corner = (UV - 0.5) * size * step(0.02, seen * power) * step(1.0, distance_to_eye);
	vec3 world = center + toward * min(0.25, distance_to_eye * 0.5) + INV_VIEW_MATRIX[0].xyz * corner.x + INV_VIEW_MATRIX[1].xyz * corner.y;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	float r = clamp(1.0 - length(UV - 0.5) * 2.0, 0.0, 1.0);
	// Lõi nhỏ sáng, quầng rộng mờ.
	ALBEDO = color * (pow(r, 3.0) + 2.0 * smoothstep(0.80, 1.0, r));
}
