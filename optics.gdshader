shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_disabled;

uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float focus_distance = 3.0;
uniform float lens_m = 0.035;
uniform float aperture = 4.0;

const vec2 DISK[12] = vec2[](
	vec2(0.23, 0.20), vec2(-0.34, 0.04), vec2(0.12, -0.43),
	vec2(0.53, -0.25), vec2(0.31, 0.59), vec2(-0.29, 0.56),
	vec2(-0.66, -0.27), vec2(-0.24, -0.80), vec2(0.62, -0.68),
	vec2(0.92, 0.11), vec2(0.33, 0.89), vec2(-0.90, 0.31)
);

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float distance_at(sampler2D depth_texture, vec2 uv, mat4 inverse_projection) {
	float raw = texture(depth_texture, uv).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 ndc = vec3(uv, raw) * 2.0 - 1.0;
	#else
		vec3 ndc = vec3(uv * 2.0 - 1.0, raw);
	#endif
	vec4 view = inverse_projection * vec4(ndc, 1.0);
	return clamp(-view.z / view.w, 0.10, 400.0);
}

// In GLES the screen sampler is declared after helper functions.
vec3 linear_scene_color(vec3 rgb) {
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		return pow(rgb, vec3(2.2));
	#else
		return rgb;
	#endif
}

void fragment() {
	float depth = distance_at(scene_depth, SCREEN_UV, INV_PROJECTION_MATRIX);
	float lens_scale = lens_m * lens_m * VIEWPORT_SIZE.y / (2.0 * 0.024 * aperture);
	// Close focus increases the image distance behind the lens.
	float image_distance_factor = focus_distance / max(focus_distance - lens_m, 0.001);
	float max_radius = VIEWPORT_SIZE.y * (17.0 / 768.0);
	float radius = min(max_radius, lens_scale * image_distance_factor * abs(1.0 / depth - 1.0 / focus_distance));
	vec3 color = linear_scene_color(texture(scene_color, SCREEN_UV).rgb);
	if (radius > 0.65) {
		vec3 sum = color;
		float total = 1.0;
		for (int i = 0; i < 12; i++) {
			vec2 sample_uv = SCREEN_UV + DISK[i] * radius / VIEWPORT_SIZE;
			float sample_depth = distance_at(scene_depth, sample_uv, INV_PROJECTION_MATRIX);
			float weight = smoothstep(0.48, 0.90, sample_depth / depth);
			sum += linear_scene_color(texture(scene_color, sample_uv).rgb) * weight;
			total += weight;
		}
		color = sum / total;
	}
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		ALBEDO = pow(max(color, vec3(0.0)), vec3(1.0 / 2.2));
	#else
		ALBEDO = color;
	#endif
	// Run after the opaque scene has been copied to the screen texture.
	ALPHA = 1.0;
}
