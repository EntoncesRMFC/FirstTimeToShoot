shader_type canvas_item;
render_mode unshaded;

#include "res://sensor_response.gdshaderinc"

uniform bool zebras_enabled = false;
uniform float zebra_threshold = 0.95;
uniform bool taking_photos = true;

void fragment() {
	vec3 light = linear_light(texture(TEXTURE, UV).rgb);
	vec3 electrons = min(expected_electrons(light), vec3(FULL_WELL_ELECTRONS));
	vec3 preview = taking_photos ? display_rgb(electrons) : display_linear_signal(light);
	if (taking_photos && zebras_enabled && max(preview.r, max(preview.g, preview.b)) >= zebra_threshold) {
		float stripe = step(0.5, fract((FRAGCOORD.x + FRAGCOORD.y) / 11.0));
		preview = mix(preview, vec3(0.19, 0.08, 0.02), stripe * 0.62);
	}
	COLOR = vec4(preview, 1.0);
}
