shader_type spatial;
// Biển báo và cột. COLOR.rgb: màu hình, chữ; CUSTOM0.rgb: màu nền (đều là sRGB); CUSTOM0.a: có màng phản quang.
// COLOR.a: 1 là lấy ảnh làm độ phủ giữa hai màu, 0 là lấy thẳng màu trong ảnh.
render_mode cull_back;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

// Ánh sáng tán xạ của đèn xe ban đêm (signs.gd); 0 là ban ngày hoặc đèn tắt.
uniform float stray = 0.0;
uniform vec3 lamp_at;
uniform vec3 lamp_forward = vec3(0.0, 0.0, -1.0);

varying vec3 place;
varying vec3 facing_out;
varying flat vec3 ink;
varying flat vec3 ground;
varying flat float film;
varying flat float masked;

vec3 linear(vec3 c) {
	return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void vertex() {
	ink = linear(COLOR.rgb);
	ground = linear(CUSTOM0.rgb);
	film = CUSTOM0.a;
	masked = COLOR.a;
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing_out = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	// Lấy mức ảnh nét hơn một chút: chữ của biển ở 30 m chỉ cao chừng 8 điểm màn hình.
	vec3 c = texture(atlas, UV, -0.6).rgb;
	if (masked > 0.5) {
		// Ảnh là sRGB nên độ phủ đã bị đổi sang tuyến tính; đổi lại để nét chữ không gầy đi.
		float cover = pow(c.r, 1.0 / 2.2);
		// Nhìn sát thì một điểm ảnh của tấm ảnh trải ra nhiều điểm màn hình: kéo gắt lại cho nét khỏi nhòe.
		vec2 step_x = dFdx(UV) * vec2(textureSize(atlas, 0));
		vec2 step_y = dFdy(UV) * vec2(textureSize(atlas, 0));
		float texels = sqrt(max(dot(step_x, step_x), dot(step_y, step_y)));
		cover = clamp((cover - 0.5) * clamp(1.0 / max(texels, 0.01), 1.0, 6.0) + 0.5, 0.0, 1.0);
		// Ô chữ chờm lên nhau ở rìa: phần trống không được che chữ bên cạnh.
		if (cover < 0.012) {
			discard;
		}
		c = mix(ground, ink, cover);
	}
	ALBEDO = c;
	ROUGHNESS = film > 0.5 ? 0.55 : 0.45;
	SPECULAR = 0.35;
	if (stray > 0.0 && film > 0.5) {
		vec3 toward = lamp_at - place;
		float far = length(toward);
		toward /= far;
		float lit = smoothstep(0.75, 0.95, dot(-toward, lamp_forward)) * smoothstep(0.0, 0.5, dot(facing_out, toward));
		EMISSION = c * stray * lit * 0.45 * min(1.0, pow(35.0 / far, 1.5));
	}
}

void light() {
	float facing = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += facing * ATTENUATION * LIGHT_COLOR / PI;
	if (LIGHT_IS_DIRECTIONAL) {
		vec3 h = normalize(VIEW + LIGHT);
		float shine = pow(clamp(dot(NORMAL, h), 0.0, 1.0), 40.0) * 0.10;
		SPECULAR_LIGHT += shine * facing * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT;
	} else if (film > 0.5 && facing > 0.0) {
		// Màng phản quang trả ánh sáng về đúng nguồn: chỉ sáng với người ngồi gần ngọn đèn. Trời nắng không đi qua nhánh này.
		float back = exp(-(1.0 - clamp(dot(VIEW, LIGHT), 0.0, 1.0)) * 500.0);
		DIFFUSE_LIGHT += 5.0 * back * smoothstep(0.0, 0.5, facing) * ATTENUATION * LIGHT_COLOR / PI;
	}
}
