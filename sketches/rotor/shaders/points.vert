#version 410
uniform sampler2D samples;
uniform int now, seed;
uniform float have, beat, period, turn, zoom, light, line;
out vec2 density;

float random(uint x) {
    x ^= x >> 16; x *= 0x7feb352dU; x ^= x >> 15; x *= 0x846ca68bU; x ^= x >> 16;
    return float(x >> 8) / 16777216.0;
}
vec2 at(int age) {
    int i = (now - age) & 65535;
    return texelFetch(samples, ivec2(i & 255, i >> 8), 0).xy;
}
vec2 read(float age) {
    int i = int(age);
    return mix(at(i), at(i + 1), fract(age));
}
void main() {
    uint id = uint(gl_VertexID) * 4u + uint(seed);
    float age = random(id) * have, between = 0.0;
    if (line > 0.0) {
        age = min(period, have) * float(gl_VertexID) / line;
    } else if (random(id + 1u) > 0.12) {
        between = random(id + 2u);
    }
    float before = min(age + period, have);
    vec2 z = mix(read(age), read(before), between);
    float w = clamp(mix(age, before, between) / beat, 0.0, 1.0);

    float a = radians(turn), tilt = 0.3 * sin(a), depth = (w - 0.4) * 2.3;
    float x = z.x * cos(a) + depth * sin(a);
    float d = depth * cos(a) - z.x * sin(a);
    float y = z.y * cos(tilt) - d * sin(tilt);
    d = d * cos(tilt) + z.y * sin(tilt);
    float s = zoom * 3.4 / max(3.4 + d, 0.2);
    vec2 screen = vec2(540.0, 640.0) + vec2(x, -y) * s;

    float room = clamp((1165.0 - screen.y) / 90.0, 0.0, 1.0);
    float old = pow(w, 0.7), fade = pow(1.0 - w, 0.8) * have / beat + 0.1;
    density = line > 0.0 ? vec2(1.0, 0.8) * light * room : vec2(1.0 - old, old) * fade * light * room;
    gl_Position = vec4(screen / vec2(1080.0, 1920.0) * 2.0 - 1.0, 0.0, 1.0);
    gl_PointSize = line > 0.0 ? 2.0 : 1.0;
}
