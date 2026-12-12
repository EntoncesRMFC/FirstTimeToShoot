shader_type spatial;
render_mode cull_disabled;

uniform bool water = false;
uniform vec3 water_dark : source_color = vec3(0.16, 0.39, 0.43);
uniform vec3 water_light : source_color = vec3(0.52, 0.66, 0.62);
uniform float scene_time = 0.0;
uniform sampler2D soil_color : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D trail_color : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D trail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 world;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(37.1, 91.7))) * 43758.5);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (water) {
		vec2 p = world.xz;
		float ripple = noise(p * vec2(0.7, 8.5) + vec2(-0.4, 0.7) * scene_time);
		float glint = pow(0.5 + 0.5 * sin(p.y * 16.0 + ripple * 4.0 - scene_time * 2.1), 11.0);
		float bands = noise(p * vec2(0.082, 0.31)) * 0.34 + ripple * 0.16 + glint * 0.18;
		vec3 color = mix(water_dark, water_light, clamp(bands + 0.22, 0.0, 1.0));
		ALBEDO = color * 0.3;
		EMISSION = color * 0.74;
		ROUGHNESS = 0.7;
	} else {
		vec2 uv = world.xz / 2.8;
		float path = smoothstep(-0.008, 0.038, COLOR.r - COLOR.g);
		float grain = mix(texture(soil_color, uv).r, texture(trail_color, uv).r, path);
		vec2 slope = mix(texture(soil_normal, uv).rg, texture(trail_normal, uv).rg, path) * 2.0 - 1.0;
		vec3 relief = mat3(VIEW_MATRIX) * vec3(slope.x, 0.0, -slope.y);
		NORMAL = normalize(NORMAL + relief * 0.56);
		ALBEDO = COLOR.rgb * (grain / 0.86) * (0.91 + noise(world.xz * 1.7) * 0.21);
		ROUGHNESS = 0.96;
	}
}
