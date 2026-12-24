shader_type spatial;
// Vật liệu chung của mọi thứ dựng bằng kit.gd: một lưới cho cả đoạn phố, một lệnh vẽ.
// COLOR: màu nhuộm sRGB, a là độ thoáng. UV: mét; ở tường đứng của nhà thì -UV.y là độ cao so với nền.
// UV2.x: ô trong mảng ảnh; UV2.y: kiểu hoàn thiện, xem `Finish` trong kit.gd.

uniform sampler2DArray colors : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray details : filter_linear_mipmap_anisotropic, repeat_enable;

// Mỗi ô ảnh phủ chừng này mét.
const float METERS[16] = {2.6, 3.4, 2.6, 1.27, 1.0, 1.5, 3.2, 1.7, 1.0, 1.4, 2.0, 2.4, 1.6, 2.2, 1.6, 2.2};

varying vec3 world;
varying flat vec3 own_color;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	own_color = INSTANCE_CUSTOM.rgb;
}

void fragment() {
	int layer = int(UV2.x + 0.5);
	int finish = int(UV2.y + 0.5);
	vec3 at = vec3(UV / METERS[layer], float(layer));
	vec3 base = texture(colors, at).rgb;
	vec3 detail = texture(details, at).rgb;
	vec3 tint = pow(finish == 5 ? own_color * COLOR.rgb : COLOR.rgb, vec3(2.2));
	if (layer <= 1) {
		// Sơn ngoài trời bạc màu: nhạt bớt sắc, và mốc chỉ lộ một phần.
		tint = mix(vec3(dot(tint, vec3(0.3, 0.6, 0.1))), tint, 0.72);
		base = layer == 1 ? mix(vec3(0.62), base, 0.62) : base;
	}
	if (layer == 7) {
		// Gạch vỉa hè lâu năm: đỏ phai về xám nâu, chỗ hay có người đi thì sẫm.
		base = mix(vec3(dot(base, vec3(0.3, 0.6, 0.1))) * vec3(1.06, 1.0, 0.93), base, 0.55) * 0.8;
	} else if (layer == 13) {
		// Bạt bạc nắng, bám bụi.
		tint = mix(vec3(dot(tint, vec3(0.3, 0.6, 0.1))), tint, 0.74) * vec3(0.88, 0.85, 0.8);
	}
	// Mảng sáng tối lớn, để tường dài không đều một màu.
	float broad = texture(colors, vec3(world.xz * 0.043 + world.y * vec2(0.031, 0.017), 0.0)).g;
	vec3 albedo = base * tint * mix(0.78, 1.16, clamp(broad * 1.9 - 0.75, 0.0, 1.0));
	float rough = detail.b;
	float metal = 0.0;
	float strength = 1.0;
	if (layer <= 3) {
		// Chân tường ố bẩn vì nước mưa bắn.
		float low = smoothstep(1.1, 0.0, -UV.y + (base.g - 0.6) * 1.3);
		albedo *= mix(vec3(1.0), vec3(0.62, 0.55, 0.46), low * 0.8);
	}
	if (finish == 1) {
		metal = 0.85;
		rough = 0.28 + 0.25 * detail.b;
	} else if (finish == 2 || finish == 5) {
		rough = finish == 5 ? 0.22 : 0.42;
		strength = 0.5;
	} else if (finish == 3) {
		rough = 0.06;
		SPECULAR = 0.85;
		strength = 0.0;
	} else if (finish == 4) {
		EMISSION = tint * 3.0;
	}
	vec2 bump = (detail.rg * 2.0 - 1.0) * strength;
	// Hệ trục của ảnh tính từ đạo hàm, khỏi lưu tiếp tuyến trong lưới. Nhân dấu của `det` để không phụ thuộc chiều trục y của màn hình.
	vec3 px = dFdx(VERTEX);
	vec3 py = dFdy(VERTEX);
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	float det = sign(ux.x * uy.y - ux.y * uy.x);
	vec3 along = (px * uy.y - py * ux.y) * det;
	vec3 down = (py * ux.x - px * uy.x) * det;
	float size = dot(along, along) * dot(down, down);
	if (size > 0.0) {
		NORMAL = normalize(NORMAL * sqrt(max(0.05, 1.0 - dot(bump, bump))) + normalize(along) * bump.x - normalize(down) * bump.y);
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 0.25;
}
