shader_type spatial;
// Kính đèn của một loại xe do máy lái. Mọi đèn nằm trong một mặt lưới; UV2.x là mã đèn (thứ tự LAMPS trong car_lamps.gd), `lit` là đèn nào
// đang sáng ở riêng xe này, nên cả dòng xe dùng chung một vật liệu.
render_mode cull_disabled;

uniform sampler2D glass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// x: đèn chiếu gần, y: kính đỏ phía sau (0 tắt, 1 đèn hậu, 2 đèn phanh), z: xi nhan trái, w: xi nhan phải.
instance uniform vec4 lit = vec4(0.0);

const vec3 WARM = vec3(1.0, 0.96, 0.88);
const vec3 RED = vec3(1.0, 0.03, 0.015);
const vec3 AMBER = vec3(1.0, 0.40, 0.02);

varying flat vec3 glow;

void vertex() {
	int lamp = int(UV2.x + 0.5);
	glow = vec3(0.0);
	if (lamp == 1) {
		glow = WARM * 9.0 * lit.x;
	} else if (lamp == 2) {
		glow = RED * (lit.y > 1.5 ? 4.5 : 0.9 * lit.y);
	} else if (lamp == 3) {
		glow = AMBER * 5.0 * lit.z;
	} else if (lamp == 4) {
		glow = AMBER * 5.0 * lit.w;
	} else if (lamp == 5) {
		glow = AMBER * 1.2 * lit.x;
	}
}

void fragment() {
	vec3 c = texture(glass, UV).rgb;
	ALBEDO = c;
	ROUGHNESS = 0.05;
	// Vân kính còn thấy khi đèn sáng, nhưng chỗ tối nhất vẫn sáng một phần.
	EMISSION = glow * mix(0.35, 1.0, clamp(max(c.r, max(c.g, c.b)) * 1.6, 0.0, 1.0));
}
