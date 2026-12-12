// A generic teaching sensor. Linear signal 1.0 at base ISO equals 16,000 electrons.
const float REFERENCE_ELECTRONS = 16000.0;
const float FULL_WELL_ELECTRONS = 24000.0;

uniform float photon_exposure = 1.0;
uniform float iso_gain = 1.0;
uniform bool linear_capture = false;

vec3 linear_light(vec3 rgb) {
	if (linear_capture) {
		return max(rgb, vec3(0.0));
	}
	return mix(rgb / 12.92, pow((rgb + vec3(0.055)) / 1.055, vec3(2.4)),
		greaterThan(rgb, vec3(0.04045)));
}

vec3 expected_electrons(vec3 light) {
	return light * (photon_exposure * REFERENCE_ELECTRONS);
}

vec3 display_linear_signal(vec3 signal) {
	// Compress highlights by their brightest channel to preserve their hue.
	const float knee = 0.63;
	float peak = max(signal.r, max(signal.g, signal.b));
	float shoulder = 1.0 - (1.0 - knee) * exp(-max(0.0, peak - knee) / (1.0 - knee));
	vec3 mapped = signal * (min(peak, shoulder) / max(peak, 0.000001));
	return mix(mapped * 12.92, 1.055 * pow(mapped, vec3(1.0 / 2.4)) - vec3(0.055),
		greaterThan(mapped, vec3(0.0031308)));
}

vec3 display_rgb(vec3 electrons) {
	return display_linear_signal(max(vec3(0.0), electrons * (iso_gain / REFERENCE_ELECTRONS)));
}
