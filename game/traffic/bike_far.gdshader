shader_type spatial;
// Bản xa của xe máy có người lái: xe, một hoặc hai người, đèn đều nằm trong một mặt lưới, nên mỗi xe chỉ một lệnh vẽ. UV2.x là phần nào
// (thứ tự PARTS trong bike_model.gd); màu sơn, màu áo và đèn đang sáng là của riêng từng xe.

uniform sampler2D parts : source_color, filter_linear_mipmap;
uniform sampler2D parts_orm : hint_default_white, filter_linear_mipmap;
uniform sampler2D driver : source_color, filter_linear_mipmap;
uniform sampler2D passenger : source_color, filter_linear_mipmap;

instance uniform vec3 paint : source_color = vec3(0.6);
instance uniform vec3 shirt : source_color = vec3(0.5);
instance uniform vec3 shirt_behind : source_color = vec3(0.5);
// Như trong car_lamps.gdshader.
instance uniform vec4 lit = vec4(0.0);

const vec3 WARM = vec3(1.0, 0.96, 0.88);
const vec3 RED = vec3(1.0, 0.03, 0.015);
const vec3 AMBER = vec3(1.0, 0.40, 0.02);

varying flat int part;

void vertex() {
	part = int(UV2.x + 0.5);
}

void fragment() {
	ROUGHNESS = 0.82;
	if (part == 0) {
		vec3 orm = texture(parts_orm, UV).rgb;
		ALBEDO = texture(parts, UV).rgb;
		ROUGHNESS = orm.g;
		METALLIC = orm.b;
	} else if (part == 1) {
		ALBEDO = paint;
		ROUGHNESS = 0.28;
	} else if (part <= 3) {
		vec4 c = texture(driver, UV);
		ALBEDO = part == 3 ? c.rgb * shirt : c.rgb;
		// Mép tóc.
		if (part == 2 && c.a < 0.5) {
			discard;
		}
	} else if (part <= 5) {
		vec4 c = texture(passenger, UV);
		ALBEDO = part == 5 ? c.rgb * shirt_behind : c.rgb;
		if (part == 4 && c.a < 0.5) {
			discard;
		}
	} else {
		ROUGHNESS = 0.12;
		if (part == 6) {
			// UV là chỗ trên mặt đèn, dài 1 là mép: tim đèn sáng chói, choá bạc quanh nó sáng vừa, ngoài cùng là viền.
			float from_middle = length(UV);
			float rim = smoothstep(0.80, 0.90, from_middle);
			ALBEDO = mix(vec3(0.42, 0.44, 0.46), vec3(0.16), rim);
			EMISSION = WARM * lit.x * (9.0 * (1.0 - smoothstep(0.22, 0.55, from_middle)) + 0.22 * (1.0 - rim));
		} else if (part == 10) {
			// Vỏ và cần gương chiếu hậu: xám vừa, để không thành mảng đen khi nhìn trong gương của người chơi.
			ALBEDO = vec3(0.20, 0.21, 0.22);
			ROUGHNESS = 0.4;
		} else if (part == 11) {
			// Mặt kính của gương: màu trời.
			ALBEDO = vec3(0.52, 0.60, 0.68);
		} else if (part == 7) {
			ALBEDO = vec3(0.19, 0.005, 0.004);
			EMISSION = RED * (lit.y > 1.5 ? 4.5 : 0.9 * lit.y);
		} else {
			ALBEDO = vec3(0.48, 0.13, 0.01);
			EMISSION = AMBER * 5.0 * (part == 8 ? lit.z : lit.w);
		}
	}
}
