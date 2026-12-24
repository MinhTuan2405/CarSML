shader_type spatial;
render_mode cull_disabled;
// Dây điện: NORMAL là hướng tỏa ra từ lõi dây, UV2.x là bán kính. Ở xa dây được nở ra cho vừa một điểm ảnh, nếu không thì đứt nét.
varying float share;

void vertex() {
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	float pixel = distance(eye, VERTEX) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	pixel = abs(pixel) * 0.85;
	float radius = max(UV2.x, pixel);
	share = UV2.x / radius;
	VERTEX += NORMAL * radius;
}

void fragment() {
	// Dây mảnh hơn điểm ảnh thì nhạt theo tỉ lệ, để không thành nét đen đậm ở cuối phố.
	ALBEDO = mix(vec3(0.07, 0.075, 0.08), pow(COLOR.rgb, vec3(2.2)), clamp(share * 1.6, 0.0, 1.0));
	ROUGHNESS = 1.0;
	// Dây mảnh nhìn sượt: phản chiếu làm nó trắng xóa khi ngược nắng.
	SPECULAR = 0.0;
}
