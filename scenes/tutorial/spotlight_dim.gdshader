// Lesson spotlight (hunterdurbin/godzilla-sim-issue-tracker#190): dims the
// screen except up to MAX_HOLES feathered rects (screen pixels: x, y, w, h).
// Fed by LessonLayer every frame from BoardTargets rects.
shader_type canvas_item;

const int MAX_HOLES = 16;

uniform vec4 holes[MAX_HOLES];
uniform int hole_count = 0;
uniform float dim_alpha = 0.6;
uniform float feather = 10.0;
uniform vec2 screen_size = vec2(1280.0, 720.0);

void fragment() {
	vec2 p = UV * screen_size;
	float a = dim_alpha;
	for (int i = 0; i < MAX_HOLES; i++) {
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
