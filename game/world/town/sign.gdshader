shader_type spatial;
// Biển hiệu, biển tên phố, số nhà, tờ rơi: một ảnh chung signs.webp.
uniform sampler2D sheet : source_color, filter_linear_mipmap_anisotropic;

void fragment() {
	ALBEDO = texture(sheet, UV).rgb * pow(COLOR.rgb, vec3(2.2)) * 0.86;
	ROUGHNESS = 0.5;
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 0.2;
}
