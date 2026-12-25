shader_type canvas_item;
// Bản phẳng, không ánh sáng của world/signs/sign.gdshader, cho ui/sign_picture.gd. COLOR: màu hình, chữ; CUSTOM0.rgb: màu nền;
// CUSTOM0.a: 1 là lấy ảnh làm độ phủ giữa hai màu, 0 là lấy thẳng màu trong ảnh.

uniform sampler2D atlas : filter_linear_mipmap_anisotropic, repeat_disable;

varying flat vec3 ground;
varying flat float masked;

void vertex() {
	ground = CUSTOM0.rgb;
	masked = CUSTOM0.a;
}

void fragment() {
	vec3 c = texture(atlas, UV, -0.6).rgb;
	float shown = 1.0;
	if (masked > 0.5) {
		// Ô chữ chờm lên nhau ở rìa: phần trống không được che chữ bên cạnh.
		shown = step(0.012, c.r);
		c = mix(ground, COLOR.rgb, c.r);
	}
	COLOR = vec4(c, COLOR.a * shown);
}
