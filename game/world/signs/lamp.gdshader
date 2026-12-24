shader_type spatial;
// Bóng đèn tín hiệu đang sáng, mũi tên và số đếm giây; mỗi bóng là một ô vuông của cùng một MultiMesh.
// INSTANCE_CUSTOM: x màu (0 đỏ, 1 vàng, 2 xanh), y hướng mũi tên (0 lên, 1 trái, 2 phải) hoặc số 0-99, z loại (0 tròn, 1 mũi tên, 2 số), w bật.
render_mode unshaded, cull_back, shadows_disabled;

const vec3 COLORS[3] = vec3[3](vec3(1.0, 0.03, 0.015), vec3(1.0, 0.42, 0.01), vec3(0.01, 0.9, 0.32));
// Các nét a b c d e f g của từng số.
const int SEGMENTS[10] = int[10](63, 6, 91, 79, 102, 109, 125, 7, 127, 111);

varying flat vec4 lamp;

void vertex() {
	lamp = INSTANCE_CUSTOM;
	if (lamp.w < 0.5) {
		VERTEX = vec3(0.0);
	}
}

float segment(vec2 p, vec2 a, vec2 b) {
	vec2 d = b - a;
	return distance(p, a + d * clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0));
}

float digit(vec2 p, int n) {
	// Ô chữ rộng 1, cao 2, gốc ở tâm.
	vec2 q[6] = vec2[6](vec2(-0.5, 1.0), vec2(0.5, 1.0), vec2(0.5, 0.0), vec2(0.5, -1.0), vec2(-0.5, -1.0), vec2(-0.5, 0.0));
	int ends[14] = int[14](0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 0, 5, 2);
	float d = 9.0;
	for (int i = 0; i < 7; i++) {
		if ((SEGMENTS[n] & (1 << i)) != 0) {
			d = min(d, segment(p, q[ends[i * 2]], q[ends[i * 2 + 1]]));
		}
	}
	return d;
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.0, -2.0);
	float d;
	if (lamp.z > 1.5) {
		int n = int(lamp.y + 0.5);
		vec2 q = p * vec2(2.0, 1.45);
		d = digit(q - vec2(0.82, 0.0), n % 10);
		if (n > 9) {
			d = min(d, digit(q + vec2(0.82, 0.0), n / 10));
		}
		d -= 0.17;
	} else if (lamp.z > 0.5) {
		vec2 q = lamp.y > 1.5 ? vec2(-p.y, p.x) : (lamp.y > 0.5 ? vec2(p.y, -p.x) : p);
		d = segment(q, vec2(0.0, -0.62), vec2(0.0, 0.6));
		d = min(d, min(segment(q, vec2(0.0, 0.62), vec2(-0.45, 0.12)), segment(q, vec2(0.0, 0.62), vec2(0.45, 0.12)))) - 0.13;
	} else {
		d = length(p) - 0.97;
	}
	float soft = max(fwidth(d), 0.001);
	if (d > soft * 0.5) {
		discard;
	}
	vec3 c = COLORS[int(lamp.x + 0.5)];
	// Giữa bóng gần như trắng, rìa đúng màu: mắt nhìn ra là đang sáng cả khi trời nắng.
	float core = lamp.z < 0.5 ? smoothstep(1.0, 0.0, length(p)) : 0.25;
	ALBEDO = (c * 2.6 + vec3(0.35) * core * core) * 1.4;
}
