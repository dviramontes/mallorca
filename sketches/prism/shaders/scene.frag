#version 410

uniform vec2 u_res;
uniform float u_time;
uniform float u_lamp;
uniform vec2 u_aim;
uniform float u_space;
uniform vec3 u_cam;
uniform float u_band[5];
uniform float u_ripple[5];
uniform vec4 u_audio;

in vec2 uv;
out vec4 o_color;

const float CEIL_Y = 1.46;
const float RIGHT_X = 1.18;
const float SHELF_Y0 = 0.515;
const float SHELF_Y1 = 0.550;
const float SHELF_YM = 0.532;
const float SHELF_X0 = -0.16;
const float SHELF_X1 = 0.42;
const float SHELF_Z0 = 0.0;
const float SHELF_Z1 = 0.36;
const float RIM = 0.018;

const vec3 CANOPY_POS = vec3(0.15, CEIL_Y, 0.48);

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float plaster(vec2 p) {
    float n = 0.0;
    n += 0.45 * vnoise(p * 26.0);
    n += 0.35 * vnoise(p * 68.0 + 13.7);
    n += 0.20 * vnoise(p * 160.0 + 31.1);
    return n - 0.5;
}

vec3 plaster_normal(vec2 p, vec3 base_n, vec3 t1, vec3 t2, float amp) {
    float e = 0.003;
    float c = plaster(p);
    float dx = plaster(p + vec2(e, 0.0)) - c;
    float dy = plaster(p + vec2(0.0, e)) - c;
    return normalize(base_n - (t1 * dx + t2 * dy) * amp);
}

vec3 band_tint(int idx) {
    if (idx == 0) return vec3(1.65, 1.32, 0.44);
    if (idx == 1) return vec3(0.05, 0.58, 1.15);
    if (idx == 2) return vec3(0.02, 0.16, 1.05);
    if (idx == 3) return vec3(0.15, 0.02, 0.72);
    return vec3(0.80, 0.04, 0.42);
}

void band_edges(out float e[6]) {
    e[0] = 0.00;
    e[1] = 0.27;
    e[2] = 0.47;
    e[3] = 0.66;
    e[4] = 0.82;
    e[5] = 1.00;
}

vec3 sample_prism_spectrum(float u, float v, float blur, out float ripple_mod) {
    float e[6];
    band_edges(e);

    float w = max(blur, 0.005);
    vec3 col = vec3(0.0);
    float total_w = 0.0;
    ripple_mod = 0.0;

    for (int i = 0; i < 5; i++) {
        float left_edge = smoothstep(e[i] - w, e[i] + w, u);
        float right_edge = 1.0 - smoothstep(e[i + 1] - w, e[i + 1] + w, u);
        float mask = clamp(left_edge * right_edge, 0.0, 1.0);
        float energy = u_band[i];
        float phase = u_ripple[i];
        float wave = sin(v * 24.0 - phase * 14.0 + float(i) * 1.1) * exp(-v * 1.5) * energy;
        float gain = 1.0 + energy * 1.05 + u_audio.x * 0.25 + wave * 0.20;
        col += band_tint(i) * mask * gain;
        total_w += mask;
        ripple_mod += mask * wave;
    }

    if (total_w > 0.0001) {
        col /= max(total_w, 1.0);
    }

    float white_left = exp(-pow(u * 4.8, 2.0)) * (0.75 + 0.45 * u_band[0]);
    col += vec3(0.85, 0.78, 0.50) * white_left * smoothstep(-0.02, 0.06, u);
    return col;
}

void lamp_rig(out vec3 stem_joint, out vec3 head_base, out vec3 head_tip, out vec3 bulb_pos, out vec3 lamp_dir) {
    vec3 aim_pt = vec3(0.08 + u_aim.x * 0.42, SHELF_YM, 0.14 + u_aim.y * 0.22);
    stem_joint = CANOPY_POS + vec3(-0.014, -0.092, -0.010);
    lamp_dir = normalize(aim_pt - stem_joint);
    head_base = stem_joint + lamp_dir * 0.030;
    head_tip = head_base + lamp_dir * 0.092;
    bulb_pos = head_base + lamp_dir * 0.086;
}

float sd_capsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sd_round_cone(vec3 p, vec3 a, vec3 b, float r1, float r2) {
    vec3 ba = b - a;
    float l2 = dot(ba, ba);
    float rr = r1 - r2;
    float a2 = l2 - rr * rr;
    float il2 = 1.0 / l2;
    vec3 pa = p - a;
    float y = dot(pa, ba);
    float z = y - l2;
    vec3 d = pa * l2 - ba * y;
    float x2 = dot(d, d);
    float y2 = y * y * l2;
    float z2 = z * z * l2;
    float k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(x2 + z2) * il2 - r2;
    if (sign(y) * a2 * y2 < k) return sqrt(x2 + y2) * il2 - r1;
    return (sqrt(x2 * a2 * il2) + y * rr) * il2 - r1;
}

float sd_cylinder_y(vec3 p, vec3 c, float r, float h) {
    vec2 d = abs(vec2(length(p.xz - c.xz), p.y - c.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sd_box(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

vec2 map_objects(vec3 p, vec3 stem_joint, vec3 head_base, vec3 head_tip, vec3 lamp_dir) {
    vec2 res = vec2(1e5, 0.0);

    float collar = sd_cylinder_y(p, CANOPY_POS + vec3(0.0, -0.006, 0.0), 0.074, 0.006);
    if (collar < res.x) res = vec2(collar, 4.0);

    float canopy = sd_cylinder_y(p, CANOPY_POS + vec3(0.0, -0.022, 0.0), 0.068, 0.014) - 0.003;
    if (canopy < res.x) res = vec2(canopy, 1.0);

    vec3 stem_top = CANOPY_POS + vec3(0.0, -0.032, 0.0);
    float stem = sd_capsule(p, stem_top, stem_joint, 0.0085);
    float knuckle = length(p - stem_joint) - 0.014;
    float neck = sd_capsule(p, stem_joint, head_base, 0.011);
    float hardware = min(min(stem, knuckle), neck);
    if (hardware < res.x) res = vec2(hardware, 1.0);

    float back_cap = sd_capsule(p, head_base - lamp_dir * 0.010, head_base + lamp_dir * 0.022, 0.022);
    float shade_outer = sd_round_cone(p, head_base + lamp_dir * 0.015, head_tip, 0.024, 0.056);
    float shade_inner = sd_round_cone(p, head_base + lamp_dir * 0.045, head_tip + lamp_dir * 0.015, 0.018, 0.050);
    float shade = min(back_cap, max(shade_outer, -shade_inner));
    if (shade < res.x) res = vec2(shade, 1.0);

    float bulb = length(p - (head_base + lamp_dir * 0.072)) - 0.034;
    bulb = max(bulb, dot(p - (head_tip - lamp_dir * 0.003), lamp_dir));
    if (bulb < res.x) res = vec2(bulb, 2.0);

    vec3 shelf_c = vec3(0.5 * (SHELF_X0 + SHELF_X1), SHELF_YM, 0.5 * (SHELF_Z0 + SHELF_Z1));
    vec3 shelf_h = vec3(0.5 * (SHELF_X1 - SHELF_X0), 0.5 * (SHELF_Y1 - SHELF_Y0), 0.5 * (SHELF_Z1 - SHELF_Z0));
    float outer_frame = sd_box(p - shelf_c, shelf_h) - 0.0018;
    vec3 inner_h = vec3(shelf_h.x - RIM, shelf_h.y + 0.02, shelf_h.z - RIM * 0.85);
    vec3 inner_c = shelf_c + vec3(0.0, 0.0, -RIM * 0.15);
    float cutout = sd_box(p - inner_c, inner_h);
    float frame = max(outer_frame, -cutout);
    if (frame < res.x) res = vec2(frame, 3.0);

    return res;
}

vec3 calc_normal(vec3 p, vec3 stem_joint, vec3 head_base, vec3 head_tip, vec3 lamp_dir) {
    vec2 e = vec2(0.0007, -0.0007);
    return normalize(
        e.xyy * map_objects(p + e.xyy, stem_joint, head_base, head_tip, lamp_dir).x +
        e.yyx * map_objects(p + e.yyx, stem_joint, head_base, head_tip, lamp_dir).x +
        e.yxy * map_objects(p + e.yxy, stem_joint, head_base, head_tip, lamp_dir).x +
        e.xxx * map_objects(p + e.xxx, stem_joint, head_base, head_tip, lamp_dir).x
    );
}

void eval_prism_projection(
    vec3 p,
    vec3 bulb_pos,
    vec3 lamp_dir,
    out vec3 beam_light,
    out float frame_shadow,
    out float wing_shadow,
    out float direct_spot
) {
    vec3 to_l = bulb_pos - p;
    float dist = length(to_l);
    vec3 ldir = to_l / dist;

    float spot_cos = dot(-ldir, lamp_dir);
    float spot_wide = smoothstep(0.36, 0.88, spot_cos);
    float spot_core = smoothstep(0.68, 0.96, spot_cos);
    float atten = 1.0 / (0.45 + dist * dist * 1.15);
    direct_spot = (0.28 * spot_wide + 0.95 * spot_core) * atten;

    beam_light = vec3(0.0);
    frame_shadow = 1.0;
    wing_shadow = 0.0;

    if (p.y >= SHELF_Y1 || bulb_pos.y <= SHELF_Y0) {
        return;
    }

    float dy = bulb_pos.y - p.y;
    float t0 = (SHELF_Y0 - p.y) / dy;
    float t1 = (SHELF_Y1 - p.y) / dy;
    float tm = (SHELF_YM - p.y) / dy;

    if (t1 <= 0.0 || t0 >= 1.0) {
        return;
    }

    vec2 q0 = p.xz + t0 * (bulb_pos.xz - p.xz);
    vec2 q1 = p.xz + t1 * (bulb_pos.xz - p.xz);
    vec2 qm = p.xz + tm * (bulb_pos.xz - p.xz);

    float penumbra_scale = (0.012 + u_space * 0.018) * (tm / max(1.0 - tm, 0.10));
    float pen = clamp(penumbra_scale, 0.004, 0.14);

    float gx0 = SHELF_X0 + RIM;
    float gx1 = SHELF_X1 - RIM;
    float gz0 = SHELF_Z0;
    float gz1 = SHELF_Z1 - RIM;

    float in_outer_x = smoothstep(SHELF_X0 - pen, SHELF_X0 + pen, max(q0.x, q1.x)) *
                       (1.0 - smoothstep(SHELF_X1 - pen, SHELF_X1 + pen, min(q0.x, q1.x)));
    float in_outer_z = smoothstep(SHELF_Z0 - pen, SHELF_Z0 + pen, max(q0.y, q1.y)) *
                       (1.0 - smoothstep(SHELF_Z1 - pen, SHELF_Z1 + pen, min(q0.y, q1.y)));
    float outer_hit = clamp(in_outer_x * in_outer_z, 0.0, 1.0);

    float in_glass_x = smoothstep(gx0 - pen, gx0 + pen, min(q0.x, q1.x)) *
                       (1.0 - smoothstep(gx1 - pen, gx1 + pen, max(q0.x, q1.x)));
    float in_glass_z = smoothstep(gz0 - pen * 0.5, gz0 + pen * 0.5, min(q0.y, q1.y)) *
                       (1.0 - smoothstep(gz1 - pen, gz1 + pen, max(q0.y, q1.y)));
    float glass_hit = clamp(in_glass_x * in_glass_z, 0.0, 1.0);

    float rim_block = clamp(outer_hit - glass_hit * 0.94, 0.0, 1.0);

    float wing_w = max(pen * 1.9, 0.022);
    float wing_left = exp(-pow((qm.x - (SHELF_X0 - 0.022)) / wing_w, 2.0));
    float wing_right = exp(-pow((qm.x - (SHELF_X1 + 0.026)) / (wing_w * 1.35), 2.0));
    float wing_z = smoothstep(SHELF_Z0 - 0.015, SHELF_Z0 + 0.025, qm.y) *
                   (1.0 - smoothstep(SHELF_Z1 - 0.02, SHELF_Z1 + pen * 2.0, qm.y));
    float dark_wings = clamp((wing_left * 0.85 + wing_right * 0.95) * wing_z, 0.0, 1.0);

    wing_shadow = clamp(rim_block + dark_wings, 0.0, 1.0) * (1.0 - glass_hit * 0.85);
    frame_shadow = 1.0 - 0.94 * clamp(rim_block + dark_wings * 0.85, 0.0, 1.0);

    float u = (qm.x - gx0) / (gx1 - gx0);
    float v = clamp((qm.y - gz0) / (gz1 - gz0), 0.0, 1.0);
    float blur = clamp(pen / (gx1 - gx0) * 1.25 + 0.006, 0.006, 0.14);
    float ripple_mod = 0.0;
    vec3 spec = sample_prism_spectrum(u, v, blur, ripple_mod);

    float drop = max(SHELF_Y0 - p.y, 0.0);
    float depth_fade = exp(-drop * (0.78 - u_space * 0.14));
    float right_dark = mix(1.0, 0.46, smoothstep(0.38, 0.96, u) * smoothstep(0.12, 1.05, drop));
    float caustic = 1.0 + 0.34 * exp(-drop * 5.2) + ripple_mod * 0.14;

    beam_light = spec * glass_hit * direct_spot * depth_fade * right_dark * caustic * 2.55;
    frame_shadow *= (1.0 - glass_hit * 0.92);
}

vec3 shade_room(vec3 p, vec3 n, int surface_id, vec3 bulb_pos, vec3 lamp_dir, float lamp_gain) {
    vec2 uv_p;
    vec3 t1, t2;
    if (surface_id == 0) {
        uv_p = p.xy;
        t1 = vec3(1.0, 0.0, 0.0);
        t2 = vec3(0.0, 1.0, 0.0);
    } else if (surface_id == 1) {
        uv_p = p.xz;
        t1 = vec3(1.0, 0.0, 0.0);
        t2 = vec3(0.0, 0.0, 1.0);
    } else {
        uv_p = p.zy;
        t1 = vec3(0.0, 0.0, 1.0);
        t2 = vec3(0.0, 1.0, 0.0);
    }

    vec3 pn = plaster_normal(uv_p, n, t1, t2, surface_id == 0 ? 0.085 : 0.045);
    float grain = plaster(uv_p * 1.5);

    vec3 base_albedo = vec3(0.46, 0.49, 0.50);
    if (surface_id == 1) {
        base_albedo = vec3(0.50, 0.49, 0.47);
    } else if (surface_id == 2) {
        base_albedo = vec3(0.47, 0.48, 0.47);
    }
    base_albedo *= 1.0 + grain * 0.055;

    float ao_ceil = smoothstep(0.0, 0.46, CEIL_Y - p.y);
    float ao_corner_x = smoothstep(0.0, 0.40, RIGHT_X - p.x);
    float ao_corner_z = smoothstep(0.0, 0.40, p.z);
    float ao = 1.0;
    if (surface_id == 0) {
        ao = mix(0.48, 1.0, ao_ceil) * mix(0.56, 1.0, ao_corner_x);
    } else if (surface_id == 1) {
        ao = mix(0.54, 1.0, ao_corner_z) * mix(0.62, 1.0, ao_corner_x);
    } else {
        ao = mix(0.54, 1.0, ao_ceil) * mix(0.50, 1.0, ao_corner_z);
    }

    float room_falloff = smoothstep(-1.9, 1.1, p.y) * 0.68 + 0.32;
    vec3 ambient = base_albedo * vec3(0.20, 0.22, 0.24) * ao * room_falloff * (0.24 + 0.76 * lamp_gain);

    vec3 to_l = bulb_pos - p;
    float dist = length(to_l);
    vec3 ldir = to_l / dist;
    float ndl = max(dot(pn, ldir), 0.0);

    vec3 beam_light;
    float frame_shadow;
    float wing_shadow;
    float direct_spot;
    eval_prism_projection(p, bulb_pos, lamp_dir, beam_light, frame_shadow, wing_shadow, direct_spot);

    vec3 warm_bulb = vec3(1.06, 1.00, 0.90);
    vec3 col = ambient;

    if (surface_id == 0) {
        float under_shelf = smoothstep(SHELF_Y1 + 0.02, SHELF_Y0 - 0.02, p.y);
        float wall_spot = direct_spot * ndl * mix(1.0, frame_shadow, under_shelf);
        col *= 1.0 - 0.62 * wing_shadow * under_shelf;
        col += base_albedo * warm_bulb * wall_spot * 1.15 * lamp_gain;

        col += base_albedo * beam_light * (0.76 + 0.42 * ndl) * lamp_gain;

        vec2 shelf_bounce_d = vec2((p.x - (SHELF_X0 + 0.02)) * 1.5, (p.y - (SHELF_Y1 + 0.05)) * 1.8);
        float top_bloom = exp(-dot(shelf_bounce_d, shelf_bounce_d) * 5.8);
        vec2 left_bounce_d = vec2((p.x - (SHELF_X0 - 0.02)) * 2.5, (p.y - (SHELF_Y0 + 0.02)) * 2.4);
        float left_bloom = exp(-dot(left_bounce_d, left_bounce_d) * 7.2);
        float shelf_top_spill = (top_bloom * 0.72 + left_bloom * 0.58) * smoothstep(SHELF_Y0 - 0.08, SHELF_Y1 + 0.03, p.y);
        col += base_albedo * vec3(1.18, 1.12, 0.96) * shelf_top_spill * (1.05 + 0.30 * u_band[0]) * lamp_gain;

        float under_ao_x = smoothstep(SHELF_X0 - 0.04, SHELF_X0 + 0.015, p.x) *
                           (1.0 - smoothstep(SHELF_X1 - 0.015, SHELF_X1 + 0.04, p.x));
        float under_ao_y = exp(-abs(p.y - SHELF_YM) * 32.0);
        col *= 1.0 - 0.42 * under_ao_x * under_ao_y;
    } else if (surface_id == 1) {
        float canopy_r = length(p.xz - CANOPY_POS.xz);
        float canopy_ao = smoothstep(0.065, 0.16, canopy_r);
        float ceil_spill = exp(-canopy_r * 1.35) * 0.48;
        float wall_bounce = exp(-p.z * 1.20) * exp(-pow(p.x - 0.14, 2.0) * 0.55) * 0.28;
        col *= mix(0.45, 1.0, canopy_ao);
        col += base_albedo * warm_bulb * (ceil_spill + wall_bounce) * lamp_gain;
    } else {
        float side_grad = smoothstep(-1.4, 1.0, p.y) * 0.65 + 0.35;
        float side_bounce = exp(-p.z * 0.85) * side_grad * 0.36;
        float side_spot = direct_spot * ndl * 0.28;
        col = ambient * 1.12 + base_albedo * warm_bulb * (side_spot + side_bounce) * lamp_gain;
        col += base_albedo * beam_light * 0.45 * lamp_gain;
    }

    return col;
}

bool intersect_glass_pane(vec3 ro, vec3 rd, float max_t, out float t_hit, out vec3 hit_p) {
    if (abs(rd.y) < 1e-5) return false;
    float t = (SHELF_YM - ro.y) / rd.y;
    if (t <= 0.001 || t >= max_t) return false;
    vec3 p = ro + rd * t;
    float gx0 = SHELF_X0 + RIM;
    float gx1 = SHELF_X1 - RIM;
    float gz0 = SHELF_Z0;
    float gz1 = SHELF_Z1 - RIM;
    if (p.x >= gx0 && p.x <= gx1 && p.z >= gz0 && p.z <= gz1) {
        t_hit = t;
        hit_p = p;
        return true;
    }
    return false;
}

void main() {
    vec2 p = (gl_FragCoord.xy - 0.5 * u_res) / u_res.y;

    float yaw = u_cam.x;
    float pitch = u_cam.y;
    float zoom = max(u_cam.z, 0.4);

    vec3 target = vec3(0.16, 0.46, 0.0);
    vec3 base_off = vec3(-0.48, -0.52, 2.75) - target;
    float cy = cos(yaw), sy = sin(yaw);
    vec3 off1 = vec3(base_off.x * cy + base_off.z * sy, base_off.y, -base_off.x * sy + base_off.z * cy);
    float cp = cos(pitch), sp = sin(pitch);
    vec3 off2 = vec3(off1.x, off1.y * cp - off1.z * sp, off1.y * sp + off1.z * cp);
    vec3 ro = target + off2;

    vec3 fw = normalize(target - ro);
    vec3 rt = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(rt, fw);
    float focal = 1.08 * zoom;
    vec3 rd = normalize(fw * focal + rt * p.x + up * p.y);

    vec3 stem_joint, head_base, head_tip, bulb_pos, lamp_dir;
    lamp_rig(stem_joint, head_base, head_tip, bulb_pos, lamp_dir);

    float breathe = 1.0 + 0.012 * sin(u_time * 1.15) + u_audio.x * 0.14;
    float lamp_gain = clamp(u_lamp, 0.02, 1.6) * breathe;

    float t_room = 1e5;
    int surf_id = 0;
    vec3 room_n = vec3(0.0, 0.0, 1.0);

    if (rd.z < -1e-5) {
        float t = (0.0 - ro.z) / rd.z;
        if (t > 0.0 && t < t_room) {
            t_room = t;
            surf_id = 0;
            room_n = vec3(0.0, 0.0, 1.0);
        }
    }
    if (rd.y > 1e-5) {
        float t = (CEIL_Y - ro.y) / rd.y;
        if (t > 0.0 && t < t_room) {
            t_room = t;
            surf_id = 1;
            room_n = vec3(0.0, -1.0, 0.0);
        }
    }
    if (rd.x > 1e-5) {
        float t = (RIGHT_X - ro.x) / rd.x;
        if (t > 0.0 && t < t_room) {
            t_room = t;
            surf_id = 2;
            room_n = vec3(-1.0, 0.0, 0.0);
        }
    }

    vec3 room_p = ro + rd * t_room;
    vec3 col = shade_room(room_p, room_n, surf_id, bulb_pos, lamp_dir, lamp_gain);

    float t_obj = 0.0;
    float hit_mat = 0.0;
    bool hit_obj = false;
    float max_march = min(t_room, 6.0);
    for (int i = 0; i < 96; i++) {
        vec3 pos = ro + rd * t_obj;
        vec2 d = map_objects(pos, stem_joint, head_base, head_tip, lamp_dir);
        if (d.x < 0.0007) {
            hit_obj = true;
            hit_mat = d.y;
            break;
        }
        t_obj += d.x;
        if (t_obj > max_march) break;
    }

    float glass_limit = hit_obj ? t_obj : t_room;
    float t_glass;
    vec3 glass_p;
    bool hit_glass = intersect_glass_pane(ro, rd, glass_limit, t_glass, glass_p);

    if (hit_obj) {
        vec3 pos = ro + rd * t_obj;
        vec3 n = calc_normal(pos, stem_joint, head_base, head_tip, lamp_dir);
        vec3 to_l = normalize(bulb_pos - pos);
        float ndl = max(dot(n, to_l), 0.0);
        vec3 view_d = -rd;
        vec3 half_v = normalize(to_l + view_d);
        float spec = pow(max(dot(n, half_v), 0.0), 36.0);

        if (hit_mat < 1.5) {
            vec3 paint = vec3(0.68, 0.69, 0.68);
            float down_fill = 0.5 + 0.5 * (-n.y);
            float side_lit = 0.5 + 0.5 * dot(n, normalize(vec3(-0.3, -0.5, 0.8)));
            col = paint * (0.18 + 0.34 * side_lit + 0.22 * down_fill + 0.38 * ndl) * lamp_gain;
            col += vec3(0.24) * spec * lamp_gain;
        } else if (hit_mat < 2.5) {
            float glow_f = 0.65 + 0.35 * max(dot(n, view_d), 0.0);
            col = vec3(2.8, 2.65, 2.35) * glow_f * lamp_gain;
        } else if (hit_mat < 3.5) {
            vec3 metal = vec3(0.80, 0.80, 0.78);
            float left_glow = smoothstep(0.3, 0.9, -n.x) * (0.85 + 0.35 * u_band[0]);
            float front_face = smoothstep(0.5, 0.95, n.z);
            float bottom_face = smoothstep(0.5, 0.95, -n.y);
            col = metal * (0.30 + 0.55 * ndl + 0.75 * left_glow) * lamp_gain;
            col = mix(col, vec3(0.28, 0.28, 0.27) * lamp_gain, front_face * 0.62);
            col = mix(col, vec3(0.74, 0.74, 0.72) * lamp_gain, bottom_face * 0.30);
            col += vec3(0.45, 0.43, 0.38) * spec * lamp_gain;
            float top_edge = smoothstep(SHELF_Y1 - 0.006, SHELF_Y1, pos.y);
            col += vec3(0.65, 0.64, 0.58) * top_edge * lamp_gain;
        } else {
            col = vec3(0.04, 0.045, 0.05) * lamp_gain;
        }
    }

    if (hit_glass) {
        float gx0 = SHELF_X0 + RIM;
        float gx1 = SHELF_X1 - RIM;
        float gz0 = SHELF_Z0;
        float gz1 = SHELF_Z1 - RIM;
        float u = clamp((glass_p.x - gx0) / (gx1 - gx0), 0.0, 1.0);
        float v = clamp((glass_p.z - gz0) / (gz1 - gz0), 0.0, 1.0);

        float ripple_mod = 0.0;
        vec3 glass_col = sample_prism_spectrum(u, v, 0.008, ripple_mod);

        float seam = 0.0;
        float e[6];
        band_edges(e);
        for (int i = 1; i < 5; i++) {
            seam += exp(-pow((u - e[i]) * 120.0, 2.0));
        }

        float fresnel = pow(1.0 - abs(rd.y), 3.0);
        float back_edge = exp(-v * 6.5) * 0.38;
        float front_edge = exp(-(1.0 - v) * 32.0) * 0.40;
        vec3 transmitted = col * mix(vec3(0.14), glass_col, 0.88);
        vec3 lit_glass = glass_col * (0.86 + back_edge + u_audio.w * 0.25) * lamp_gain;
        lit_glass += vec3(0.28, 0.30, 0.34) * seam * 0.22 * lamp_gain;
        lit_glass += vec3(0.50, 0.52, 0.54) * (fresnel * 0.22 + front_edge) * lamp_gain;

        col = mix(transmitted, lit_glass, 0.82);
    }

    o_color = vec4(max(col, vec3(0.0)), 1.0);
}
