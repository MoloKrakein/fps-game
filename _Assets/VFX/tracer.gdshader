shader_type spatial;
// Bullet tracer: a glowing streak from the projectile (head) back along its path (tail).
// One camera-facing quad per tracer, driven every frame by projectile_tracer.gd through instance uniforms.
// Additive and HDR. Layers: a hot white core, a coloured glow, a wide soft halo, and a flare at the head.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

instance uniform vec3 tracer_axis = vec3(0.0);     // world vector from the head to the tail
instance uniform float tracer_alpha = 0.0;         // 0..1 (start fade, end fade)
instance uniform float tracer_width = 0.04;        // width of the bright core in metres
instance uniform vec4 tracer_color : source_color = vec4(1.0, 0.5, 0.12, 1.0);
instance uniform float tracer_intensity = 16.0;    // HDR. Tone mapping eats a lot of this, so go high
instance uniform float tracer_seed = 0.0;

uniform vec4 core_color : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform float halo_scale = 3.0;                    // the quad is this many times wider than the core
uniform float halo_strength = 0.35;
uniform float tail_power = 1.4;                    // higher = shorter visible tail
uniform float head_flare = 2.0;                    // extra brightness at the head
uniform float head_size : hint_range(0.01, 0.3) = 0.08;   // fraction of the streak length
uniform float flicker_amount : hint_range(0.0, 1.0) = 0.12;
uniform float min_pixel_width = 3.0;               // the core is never thinner than this on screen

varying float along;   // 0 at the head, 1 at the tail

void vertex() {
	vec3 head = MODEL_MATRIX[3].xyz;
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - head;
	float dist = length(to_cam);

	vec3 side = cross(tracer_axis, to_cam);
	float sl = length(side);
	side = sl > 0.00001 ? side / sl : vec3(1.0, 0.0, 0.0);

	// core width in metres, at least min_pixel_width pixels at this distance
	float pixel_world = dist * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float core_w = max(tracer_width, pixel_world * min_pixel_width);

	float t = VERTEX.y + 0.5;           // 0..1 along the streak
	along = t;
	vec3 world_pos = head + tracer_axis * t + side * VERTEX.x * core_w * halo_scale;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_pos, 1.0);
}

void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);                  // 0 in the middle, 1 at the edge of the quad
	float u = x * halo_scale;                          // 1 at the edge of the bright core

	float core = pow(clamp(1.0 - u, 0.0, 1.0), 2.0);
	float glow = exp(-u * u * 0.8);
	float halo = pow(1.0 - x, 2.5) * halo_strength;

	float tail = pow(1.0 - along, tail_power);
	float tip = smoothstep(0.0, 0.03, along);          // rounded, no hard edge at the very tip
	float flare = head_flare * exp(-pow((along - 0.05) / head_size, 2.0));
	float flicker = 1.0 - flicker_amount * (0.5 + 0.5 * sin(TIME * 60.0 + tracer_seed + along * 20.0));

	vec3 col = tracer_color.rgb * (glow * 0.8 + halo) + core_color.rgb * core * 1.6;
	ALBEDO = col * tracer_intensity * tail * tip * (1.0 + flare) * flicker * tracer_alpha;
}
