// PROTOTYPE (hunterdurbin/godzilla-sim-issue-tracker#156): dims the whole
// screen except up to 8 spotlight rects (screen pixels, x/y/w/h).
shader_type canvas_item;

uniform vec4 holes[8];
uniform int hole_count = 0;
uniform float dim_alpha = 0.62;
uniform float feather = 10.0;
uniform vec2 screen_size = vec2(1280.0, 720.0);

void fragment() {
	vec2 p = UV * screen_size;
	float a = dim_alpha;
	for (int i = 0; i < 8; i++) {
		if (i >= hole_count) {
			break;
		}
		vec4 r = holes[i];
		vec2 c = r.xy + r.zw * 0.5;
		vec2 d = abs(p - c) - r.zw * 0.5;
		float dist = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
		a = min(a, dim_alpha * clamp(dist / feather, 0.0, 1.0));
	}
	COLOR = vec4(0.0, 0.0, 0.0, a);
}
