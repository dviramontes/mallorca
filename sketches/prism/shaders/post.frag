#version 410

uniform sampler2D u_scene;
uniform vec2 u_res;
uniform float u_time;
uniform float u_space;

in vec2 uv;
out vec4 o_color;

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 filmic_tonemap(vec3 x) {
    vec3 a = max(vec3(0.0), x - 0.004);
    return (a * (6.2 * a + 0.5)) / (a * (6.2 * a + 1.7) + 0.06);
}

void main() {
    vec2 texel = 1.0 / u_res;
    vec3 base = texture(u_scene, uv).rgb;

    vec3 bloom = vec3(0.0);
    float total = 0.0;
    const vec2 dirs[8] = vec2[8](
        vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0),
        vec2(0.707, 0.707), vec2(-0.707, 0.707), vec2(0.707, -0.707), vec2(-0.707, -0.707)
    );
    float radii[3] = float[3](4.0, 12.0, 26.0);
    float weights[3] = float[3](0.45, 0.35, 0.20);

    for (int r = 0; r < 3; r++) {
        for (int i = 0; i < 8; i++) {
            vec2 off = dirs[i] * radii[r] * texel;
            vec3 s = texture(u_scene, clamp(uv + off, vec2(0.0), vec2(1.0))).rgb;
            float lum = dot(s, vec3(0.2126, 0.7152, 0.0722));
            vec3 hi = s * smoothstep(0.68, 1.75, lum);
            bloom += hi * weights[r];
            total += weights[r];
        }
    }
    bloom /= max(total, 1.0);

    vec3 col = base + bloom * (0.36 + u_space * 0.34);

    vec2 centered = uv - 0.5;
    float vig = 1.0 - dot(centered, centered) * 0.55;
    col *= clamp(vig, 0.38, 1.0);

    col = filmic_tonemap(col * 1.12);

    float grain = (hash12(gl_FragCoord.xy + fract(u_time * 17.3) * 100.0) - 0.5) * 0.016;
    col = clamp(col + grain, 0.0, 1.0);

    o_color = vec4(col, 1.0);
}
