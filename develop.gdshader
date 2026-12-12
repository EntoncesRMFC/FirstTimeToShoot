shader_type canvas_item;
render_mode unshaded;

#include "res://sensor_response.gdshaderinc"

uniform sampler2DArray frames : filter_nearest, repeat_disable;
uniform sampler2D single_frame : filter_nearest, repeat_disable;
uniform bool use_single_frame = false;
uniform int frame_count = 1;
uniform uint noise_seed = 0u;

const float PRE_GAIN_READ_NOISE = 2.4;
const float POST_GAIN_READ_NOISE = 3.6;

float uniform_random(uint value) {
	value = (value ^ (value >> 16u)) * 2146121005u;
	value = (value ^ (value >> 15u)) * 2221713035u;
	return (float((value ^ (value >> 16u)) & 65535u) + 0.5) / 65536.0;
}

float normal_random(uint seed) {
	float radius = sqrt(-2.0 * log(uniform_random(seed)));
	return radius * cos(TAU * uniform_random(seed + 345781u));
}

float count_photoelectrons(float mean, uint seed) {
	if (mean >= 20.0) {
		return max(0.0, mean + sqrt(mean) * normal_random(seed));
	}

	// Sample the Poisson distribution directly when few photons reach a pixel.
	float target = uniform_random(seed);
	float probability = exp(-mean);
	float cumulative = probability;
	for (int count = 0; count < 48; count++) {
		if (target <= cumulative) {
			return float(count);
		}
		probability *= mean / float(count + 1);
		cumulative += probability;
	}
	return 48.0;
}

float read_pixel(float mean, float read_noise, uint seed) {
	float charge = min(FULL_WELL_ELECTRONS, count_photoelectrons(mean, seed));
	return charge + read_noise * normal_random(seed + 961321u);
}

void fragment() {
	vec3 light;
	if (use_single_frame) {
		light = linear_light(texture(single_frame, UV).rgb);
	} else {
		vec3 total = vec3(0.0);
		for (int i = 0; i < frame_count; i++) {
			total += linear_light(texture(frames, vec3(UV, float(i))).rgb);
		}
		light = total / float(frame_count);
	}
	// Integrate scene light over the shutter interval, then read the sensor once.
	vec3 mean = expected_electrons(light);
	// Refer both readout stages to the sensor before applying the ISO gain.
	float downstream = POST_GAIN_READ_NOISE / iso_gain;
	float read_noise = sqrt(PRE_GAIN_READ_NOISE * PRE_GAIN_READ_NOISE + downstream * downstream);

	uvec2 cell = uvec2(FRAGCOORD.xy);
	uint pixel = cell.x + cell.y * 32749u + noise_seed * 2654435769u;
	vec3 charge = vec3(
		read_pixel(mean.r, read_noise, pixel),
		read_pixel(mean.g, read_noise, pixel + 19349663u),
		read_pixel(mean.b, read_noise, pixel + 83492791u)
	);
	COLOR = vec4(display_rgb(charge), 1.0);
}
