#version 410

uniform sampler2D u_scene;
uniform vec2 u_res;
uniform float u_time;
uniform float u_space;

in vec2 uv;
out vec4 o_color;

const vec3 DARK_BG = vec3(7.0, 7.0, 12.0) / 255.0;

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 filmic_tonemap(vec3 x) {
    vec3 a = max(vec3(0.0), x - 0.006);
    return (a * (6.2 * a + 0.45)) / (a * (6.2 * a + 1.65) + 0.055);
}

vec3 bright_sample(vec2 p, float lo, float hi) {
    vec3 s = texture(u_scene, clamp(p, vec2(0.0), vec2(1.0))).rgb;
    float lum = dot(s, vec3(0.2126, 0.7152, 0.0722));
    return s * smoothstep(lo, hi, lum);
}

void main() {
    vec2 texel = 1.0 / u_res;
    vec2 centered = uv - 0.5;
    float r2 = dot(centered, centered);

    vec2 ca = centered * r2 * (0.015 + u_space * 0.010);
    vec3 base = vec3(
        texture(u_scene, clamp(uv + ca, vec2(0.0), vec2(1.0))).r,
        texture(u_scene, uv).g,
        texture(u_scene, clamp(uv - ca, vec2(0.0), vec2(1.0))).b
    );

    vec3 bloom = vec3(0.0);
    float total = 0.0;
    const vec2 dirs[12] = vec2[12](
        vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0),
        vec2(0.866, 0.5), vec2(-0.866, 0.5), vec2(0.866, -0.5), vec2(-0.866, -0.5),
        vec2(0.5, 0.866), vec2(-0.5, 0.866), vec2(0.5, -0.866), vec2(-0.5, -0.866)
    );
    float radii[3] = float[3](3.0, 9.0, 20.0);
    float weights[3] = float[3](0.46, 0.34, 0.20);

    for (int r = 0; r < 3; r++) {
        for (int i = 0; i < 12; i++) {
            vec2 off = dirs[i] * radii[r] * texel;
            bloom += bright_sample(uv + off, 0.55, 1.65) * weights[r];
            total += weights[r];
        }
    }
    bloom /= max(total, 1.0);

    vec3 hdr = base + bloom * (0.48 + u_space * 0.40);

    float vig = 1.0 - r2 * 0.42;
    hdr *= clamp(vig, 0.40, 1.0);

    vec3 mapped = filmic_tonemap(hdr * 1.22);
    mapped = pow(max(mapped, vec3(0.0)), vec3(1.14));
    float luma = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
    mapped = mix(vec3(luma), mapped, 1.22);
    mapped = clamp(mapped, 0.0, 1.0);

    vec3 col = DARK_BG + (1.0 - DARK_BG) * mapped;

    float lit = smoothstep(0.015, 0.18, luma);
    float grain = (hash12(gl_FragCoord.xy + fract(u_time * 17.3) * 100.0) - 0.5) * 0.014 * lit;
    col = clamp(col + grain, 0.0, 1.0);

    o_color = vec4(col, 1.0);
}
