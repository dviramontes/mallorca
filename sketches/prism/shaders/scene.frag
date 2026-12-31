#version 410

uniform vec2 u_res;
uniform float u_time;
uniform float u_lamp;
uniform vec2 u_aim;
uniform float u_space;
uniform vec3 u_cam;
uniform float u_prism_rot[9];
uniform float u_band[5];
uniform float u_ripple[5];
uniform float u_top_band[7];
uniform float u_top_ripple[7];
uniform vec4 u_audio;

in vec2 uv;
out vec4 o_color;

const int NUM_PRISMS = 9;
const float PRISM_X = 0.06;
const float PRISM_Z = 0.86;

const float P_YM[9]  = float[9]( 1.22,  1.00,  0.78,  0.56,  0.34,  0.12, -0.10, -0.32, -0.54);
const float P_HH[9]  = float[9](0.010, 0.011, 0.012, 0.013, 0.014, 0.015, 0.016, 0.017, 0.018);
const float P_HW[9]  = float[9]( 0.14,  0.20,  0.26,  0.33,  0.40,  0.48,  0.56,  0.64,  0.72);
const float P_HD[9]  = float[9]( 0.09,  0.11,  0.13,  0.15,  0.17,  0.19,  0.22,  0.24,  0.27);
const float P_RIM[9] = float[9](0.009, 0.010, 0.011, 0.012, 0.013, 0.014, 0.015, 0.016, 0.017);

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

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
    if (idx == 0) return vec3(1.90, 1.46, 0.44);
    if (idx == 1) return vec3(0.03, 0.72, 1.38);
    if (idx == 2) return vec3(0.02, 0.20, 1.36);
    if (idx == 3) return vec3(0.28, 0.03, 1.02);
    return vec3(1.10, 0.05, 0.52);
}

vec3 top_band_tint(int idx) {
    if (idx == 0) return vec3(1.85, 0.76, 0.24);
    if (idx == 1) return vec3(1.84, 1.36, 0.16);
    if (idx == 2) return vec3(0.78, 1.54, 0.18);
    if (idx == 3) return vec3(0.08, 1.34, 0.70);
    if (idx == 4) return vec3(0.04, 0.92, 1.30);
    if (idx == 5) return vec3(1.68, 0.24, 0.44);
    return vec3(1.46, 0.48, 1.08);
}

void band_edges(out float e[6]) {
    e[0] = 0.00;
    e[1] = 0.26;
    e[2] = 0.46;
    e[3] = 0.65;
    e[4] = 0.82;
    e[5] = 1.00;
}

float caustic_filaments(float u, float v, float count, float shift) {
    float f1 = sin(u * count * 6.28318 + sin(v * 6.5 + shift) * 0.65);
    float f2 = sin(u * count * 12.56636 - v * 4.5 + shift * 1.3);
    float ridge = pow(max(0.0, 0.5 + 0.5 * f1), 4.0) * 0.75 + pow(max(0.0, 0.5 + 0.5 * f2), 6.0) * 0.65;
    float cell = fract(u * count);
    float edge_seam = exp(-pow(min(cell, 1.0 - cell) * 16.0, 2.0));
    return ridge * 0.55 + edge_seam * 0.80;
}

vec3 sample_lower_raw(float u, float v, float blur, out float ripple_mod) {
    float e[6];
    band_edges(e);

    float w = max(blur, 0.004);
    vec3 col = vec3(0.0);
    float total_w = 0.0;
    ripple_mod = 0.0;

    for (int i = 0; i < 5; i++) {
        float left_edge = smoothstep(e[i] - w, e[i] + w, u);
        float right_edge = 1.0 - smoothstep(e[i + 1] - w, e[i + 1] + w, u);
        float mask = clamp(left_edge * right_edge, 0.0, 1.0);
        float energy = u_band[i];
        float phase = u_ripple[i];
        float wave = sin(v * 26.0 - phase * 14.0 + float(i) * 1.1) * exp(-v * 1.2) * energy;
        float gain = 1.0 + energy * 1.25 + u_audio.x * 0.26 + wave * 0.24;
        col += band_tint(i) * mask * gain;
        total_w += mask;
        ripple_mod += mask * wave;
    }

    if (total_w > 0.0001) {
        col /= max(total_w, 1.0);
    }

    float white_left = exp(-pow(u * 5.2, 2.0)) * (0.78 + 0.48 * u_band[0]);
    col += vec3(0.95, 0.86, 0.56) * white_left * smoothstep(-0.02, 0.05, u);
    return col;
}

vec3 sample_upper_raw(float u, float v, float blur, out float ripple_mod) {
    float w = max(blur, 0.004);
    vec3 col = vec3(0.0);
    float total_w = 0.0;
    ripple_mod = 0.0;

    for (int i = 0; i < 7; i++) {
        float e0 = float(i) / 7.0;
        float e1 = float(i + 1) / 7.0;
        float left_edge = smoothstep(e0 - w, e0 + w, u);
        float right_edge = 1.0 - smoothstep(e1 - w, e1 + w, u);
        float mask = clamp(left_edge * right_edge, 0.0, 1.0);
        float energy = u_top_band[i];
        float phase = u_top_ripple[i];
        float wave = sin(v * 20.0 - phase * 9.0 + float(i) * 0.9) * exp(-v * 0.95) * energy;
        float gain = 0.95 + energy * 1.45 + u_audio.w * 0.32 + wave * 0.26;
        col += top_band_tint(i) * mask * gain;
        total_w += mask;
        ripple_mod += mask * wave;
    }

    if (total_w > 0.0001) {
        col /= max(total_w, 1.0);
    }

    float white_left = exp(-pow(u * 6.0, 2.0)) * (0.46 + 0.42 * u_top_band[0]);
    col += vec3(1.00, 0.92, 0.70) * white_left * smoothstep(-0.02, 0.05, u);
    return col;
}

vec3 sample_raw_by_idx(int idx, float u, float v, float blur, out float ripple_mod) {
    if (idx % 2 == 0) {
        return sample_upper_raw(u, v, blur, ripple_mod);
    }
    return sample_lower_raw(u, v, blur, ripple_mod);
}

vec3 sample_prism_spectrum(int idx, float u, float v, float blur, float disp, out float ripple_mod) {
    float r_mod;
    vec3 c0 = sample_raw_by_idx(idx, u - disp * 1.00, v, blur, r_mod);
    vec3 c1 = sample_raw_by_idx(idx, u - disp * 0.45, v, blur, r_mod);
    vec3 c2 = sample_raw_by_idx(idx, u,               v, blur, ripple_mod);
    vec3 c3 = sample_raw_by_idx(idx, u + disp * 0.45, v, blur, r_mod);
    vec3 c4 = sample_raw_by_idx(idx, u + disp * 1.00, v, blur, r_mod);

    vec3 col = vec3(
        c0.r * 0.62 + c1.r * 0.38,
        c1.g * 0.25 + c2.g * 0.50 + c3.g * 0.25,
        c3.b * 0.38 + c4.b * 0.62
    );

    bool is_seven = (idx % 2 == 0);
    float count = is_seven ? 7.0 : 5.0;
    float shift = (is_seven ? -0.55 : 0.65) * u_time + u_aim.x * 2.4 + float(idx) * 0.7;
    float fil = caustic_filaments(u, v, count, shift);
    col *= 0.84 + fil * (0.54 + 0.40 * u_space + 0.30 * u_audio.w);
    return col;
}

void light_rig(out vec3 bulb_pos, out vec3 lamp_dir) {
    vec3 prism_center = vec3(PRISM_X, 0.34, PRISM_Z);
    float side_ang = clamp(u_aim.x, -1.0, 1.0) * 1.42;
    float vert_shift = clamp(u_aim.y, -1.0, 1.0);
    float arc_r = 1.44;
    float x = prism_center.x + sin(side_ang) * arc_r;
    float base_y = prism_center.y + cos(side_ang) * arc_r;
    float y = mix(base_y, prism_center.y - 1.42, clamp(-vert_shift, 0.0, 1.0));
    y += max(vert_shift, 0.0) * 0.26;
    float z = PRISM_Z + 0.10 + abs(sin(side_ang)) * 0.12 + vert_shift * 0.06;
    bulb_pos = vec3(x, y, max(z, 0.24));
    lamp_dir = normalize(prism_center - bulb_pos);
}

float sd_box(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sd_prism_frame(vec3 p, int idx) {
    vec3 q = p - vec3(PRISM_X, P_YM[idx], PRISM_Z);
    q.xz = rot2(-u_prism_rot[idx]) * q.xz;
    float hw = P_HW[idx];
    float hh = P_HH[idx];
    float hd = P_HD[idx];
    float rim = P_RIM[idx];
    float outer = sd_box(q, vec3(hw, hh, hd)) - 0.0014;
    float cutout = sd_box(q, vec3(hw - rim, hh + 0.02, hd - rim));
    return max(outer, -cutout);
}

vec2 map_prism_frames(vec3 p) {
    vec2 best = vec2(1e5, 0.0);
    for (int i = 0; i < NUM_PRISMS; i++) {
        float dy = abs(p.y - P_YM[i]) - P_HH[i] - 0.002;
        if (dy >= best.x) continue;
        float d = sd_prism_frame(p, i);
        if (d < best.x) {
            best = vec2(d, float(i));
        }
    }
    return best;
}

vec3 calc_frame_normal(vec3 p) {
    vec2 e = vec2(0.0007, -0.0007);
    return normalize(
        e.xyy * map_prism_frames(p + e.xyy).x +
        e.yyx * map_prism_frames(p + e.yyx).x +
        e.yxy * map_prism_frames(p + e.yxy).x +
        e.xxx * map_prism_frames(p + e.xxx).x
    );
}

void eval_panel_filter(
    vec3 p,
    vec3 bulb_pos,
    int idx,
    out float outer_shadow,
    out float glass_hit,
    out float caustic_focus,
    out float u,
    out float v,
    out float blur
) {
    outer_shadow = 0.0;
    glass_hit = 0.0;
    caustic_focus = 0.0;
    u = 0.0;
    v = 0.0;
    blur = 0.01;

    float ym = P_YM[idx];
    float dy = bulb_pos.y - p.y;
    if (abs(dy) < 1e-4) {
        return;
    }
    if ((bulb_pos.y - ym) * (p.y - ym) >= 0.0) {
        return;
    }
    float tm = (ym - p.y) / dy;
    if (tm <= 0.0 || tm >= 1.0) {
        return;
    }

    vec2 qm = p.xz + tm * (bulb_pos.xz - p.xz);
    vec2 local = rot2(-u_prism_rot[idx]) * (qm - vec2(PRISM_X, PRISM_Z));

    float hw = P_HW[idx];
    float hd = P_HD[idx];
    float rim = P_RIM[idx];
    float ghw = hw - rim;
    float ghd = hd - rim;

    float drop = abs(ym - p.y);
    vec2 nl = local / vec2(ghw, ghd);
    float r2 = dot(nl, nl);
    float lens_k = (0.13 + 0.11 * u_space) * smoothstep(0.0, 2.2, drop);
    vec2 bent = local * (1.0 - lens_k * (clamp(r2, 0.0, 2.5) - 0.50));

    float pen = clamp((0.008 + u_space * 0.013) * (tm / max(1.0 - tm, 0.16)), 0.004, 0.11);

    float pad = 0.026 + pen * 0.65;
    float in_shadow_x = 1.0 - smoothstep(hw - pen * 0.45, hw + pad, abs(bent.x));
    float in_shadow_z = 1.0 - smoothstep(hd - pen * 0.45, hd + pad, abs(bent.y));
    outer_shadow = clamp(in_shadow_x * in_shadow_z, 0.0, 1.0);

    float in_glass_x = 1.0 - smoothstep(ghw - pen, ghw + pen, abs(bent.x));
    float in_glass_z = 1.0 - smoothstep(ghd - pen, ghd + pen, abs(bent.y));
    glass_hit = clamp(in_glass_x * in_glass_z, 0.0, 1.0);

    float edge_x = exp(-pow((abs(bent.x) - ghw) / max(pen * 1.5, 0.014), 2.0)) * in_glass_z;
    float edge_z = exp(-pow((abs(bent.y) - ghd) / max(pen * 1.5, 0.014), 2.0)) * in_glass_x;
    float bow_ring = exp(-pow((r2 - 0.84) * 3.2, 2.0)) * glass_hit * smoothstep(0.15, 1.6, drop);
    caustic_focus = clamp(edge_x + edge_z * 0.75 + bow_ring * 0.85, 0.0, 1.6);

    u = clamp((bent.x + ghw) / (2.0 * ghw), 0.0, 1.0);
    v = clamp((bent.y + ghd) / (2.0 * ghd), 0.0, 1.0);
    blur = clamp(pen / (2.0 * ghw) * 1.10 + 0.004, 0.004, 0.11);
}

vec3 shade_back_wall(vec3 p, vec3 bulb_pos, vec3 lamp_dir, float lamp_gain) {
    vec3 n = vec3(0.0, 0.0, 1.0);
    vec3 pn = plaster_normal(p.xy, n, vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), 0.10);
    float grain = plaster(p.xy * 1.5);
    vec3 base_albedo = vec3(0.42, 0.44, 0.47) * (1.0 + grain * 0.08);

    vec3 to_l = bulb_pos - p;
    float dist = length(to_l);
    vec3 ldir = to_l / dist;
    float ndl = max(dot(pn, ldir), 0.0);

    float spot_cos = dot(-ldir, lamp_dir);
    float spot_wide = pow(clamp((spot_cos + 0.18) / 1.18, 0.0, 1.0), 1.5);
    float spot_core = pow(clamp((spot_cos - 0.42) / 0.58, 0.0, 1.0), 1.6);
    float atten_wall = 1.0 / (0.55 + dist * dist * 0.42);
    float atten_beam = 1.0 / (0.50 + dist * 0.22 + dist * dist * 0.032);
    float wall_spot = (0.36 * spot_wide + 1.38 * spot_core) * atten_wall;
    float beam_spot = (0.58 * spot_wide + 1.25 * spot_core) * atten_beam;

    float sh[9];
    float gl[9];
    float cf[9];
    float bh[9];
    vec3 sp[9];

    float total_occ = 0.0;
    for (int i = 0; i < NUM_PRISMS; i++) {
        float uu, vv, bl;
        eval_panel_filter(p, bulb_pos, i, sh[i], gl[i], cf[i], uu, vv, bl);
        float sgn = sign(bulb_pos.y - P_YM[i]);
        bh[i] = smoothstep(0.015, -0.015, (p.y - P_YM[i]) * sgn);
        total_occ = max(total_occ, max(sh[i], gl[i]) * bh[i]);
        if (gl[i] * bh[i] > 0.002) {
            float drop = abs(P_YM[i] - p.y);
            float disp = clamp(0.022 + drop * (0.034 + u_space * 0.032), 0.018, 0.155);
            float rip = 0.0;
            sp[i] = sample_prism_spectrum(i, uu, vv, bl, disp, rip);
        } else {
            sp[i] = vec3(0.0);
        }
    }

    float wall_occlusion = 1.0 - 0.96 * total_occ;
    vec3 warm_bulb = vec3(1.16, 1.08, 0.94);
    vec3 col = base_albedo * warm_bulb * wall_spot * ndl * wall_occlusion * 0.92 * lamp_gain;

    bool light_above = bulb_pos.y >= 0.34;
    vec3 beams = vec3(0.0);
    vec3 carry_tint = vec3(1.0);
    float transmit = 1.0;

    for (int step_i = 0; step_i < NUM_PRISMS; step_i++) {
        int i = light_above ? step_i : (NUM_PRISMS - 1 - step_i);
        float hit = gl[i] * bh[i];
        float focus = cf[i] * bh[i];
        if (hit <= 0.002 && focus <= 0.002) {
            transmit *= 1.0 - 0.14 * max(sh[i] - gl[i], 0.0) * bh[i];
            continue;
        }
        float drop = abs(P_YM[i] - p.y);
        float fade = 1.0 / (1.0 + drop * (0.20 - u_space * 0.07));
        float caustic = 1.0 + 0.58 * exp(-drop * 2.8) + focus * 0.55;

        float blocked_after = 1.0;
        for (int later_s = step_i + 1; later_s < NUM_PRISMS; later_s++) {
            int j = light_above ? later_s : (NUM_PRISMS - 1 - later_s);
            blocked_after *= 1.0 - 0.24 * max(sh[j], gl[j]) * bh[j];
        }

        vec3 layer_col = sp[i] * carry_tint * hit * beam_spot * fade * caustic * blocked_after * (0.78 + float(i) * 0.06);
        vec3 edge_tint = (i % 2 == 0) ? vec3(1.45, 0.92, 0.44) : vec3(0.70, 1.22, 1.58);
        vec3 edge_glint = edge_tint * focus * fade * blocked_after * beam_spot * 0.42;

        beams += (layer_col + edge_glint) * transmit;
        carry_tint = mix(carry_tint, carry_tint * (0.74 + 0.52 * sp[i]), hit * 0.18);
        transmit *= 1.0 - 0.10 * max(sh[i] - gl[i], 0.0) * bh[i];
    }

    beams = beams / (1.0 + beams * 0.24);
    col += base_albedo * beams * (0.88 + 0.42 * ndl) * lamp_gain;
    return col;
}

vec3 refracted_air_glow(vec3 ro, vec3 rd, vec3 rt, vec3 up, float max_t, vec3 bulb_pos, float lamp_gain) {
    vec3 to_l = bulb_pos - ro;
    float t_bulb = clamp(dot(to_l, rd), 0.0, max_t);
    vec3 closest_bulb = ro + rd * t_bulb;
    vec3 offset = closest_bulb - bulb_pos;
    float d_bulb = length(offset);

    float core = exp(-d_bulb * d_bulb * 145.0) * 4.8;
    float inner = exp(-d_bulb * 5.8) * 1.55;
    float halo = exp(-d_bulb * 2.3) * 0.38;
    float outer = exp(-d_bulb * 1.05) * 0.12;

    float ang = atan(dot(offset, up), dot(offset, rt));
    float rays = pow(abs(cos(ang * 3.0 + u_time * 0.15)), 12.0) * 0.58
               + pow(abs(sin(ang * 4.0 - u_time * 0.10)), 16.0) * 0.42;
    float starburst = rays * exp(-d_bulb * 3.9) * smoothstep(0.01, 0.06, d_bulb);

    bool from_above = bulb_pos.y >= 0.34;
    vec3 a = bulb_pos;
    vec3 b = from_above
        ? vec3(PRISM_X, P_YM[0] + 0.02, PRISM_Z)
        : vec3(PRISM_X, P_YM[8] - 0.02, PRISM_Z);
    vec3 ab = b - a;
    float ab_len = max(length(ab), 0.05);
    vec3 ab_dir = ab / ab_len;

    vec3 w0 = ro - a;
    float bd = dot(rd, ab_dir);
    float denom = max(1.0 - bd * bd, 1e-4);
    float s = clamp((bd * dot(w0, rd) - dot(w0, ab_dir)) / denom, 0.0, ab_len);
    float t_seg = clamp(dot(a + ab_dir * s - ro, rd), 0.0, max_t);
    vec3 p_ray = ro + rd * t_seg;
    vec3 p_seg = a + ab_dir * s;
    float d_seg = length(p_ray - p_seg);

    float frac = s / ab_len;
    float beam_r = mix(0.06, 0.48, frac);
    float beam = exp(-pow(d_seg / beam_r, 2.0) * 1.8) * smoothstep(0.0, 0.12, frac) * (1.0 - smoothstep(0.84, 1.0, frac));
    float side_mask = from_above
        ? smoothstep(P_YM[0] - 0.03, P_YM[0] + 0.10, p_ray.y)
        : smoothstep(P_YM[8] + 0.03, P_YM[8] - 0.10, p_ray.y);

    vec3 warm = vec3(1.16, 1.09, 0.94);
    vec3 out_col = warm * ((core + inner + halo + outer + starburst) + beam * side_mask * (0.48 + u_space * 0.42));

    if (rd.z < -1e-4) {
        float t_mid = clamp((PRISM_Z * 0.55 - ro.z) / rd.z, 0.0, max_t);
        vec3 air_p = ro + rd * t_mid;
        for (int i = 0; i < NUM_PRISMS; i++) {
            float ym = P_YM[i];
            if ((bulb_pos.y - ym) * (air_p.y - ym) < 0.0 && abs(air_p.y - ym) < 1.8) {
                float dy = bulb_pos.y - air_p.y;
                float tm = clamp((ym - air_p.y) / dy, 0.0, 0.99);
                vec2 q = air_p.xz + tm * (bulb_pos.xz - air_p.xz);
                vec2 loc = rot2(-u_prism_rot[i]) * (q - vec2(PRISM_X, PRISM_Z));
                float ghw = P_HW[i] - P_RIM[i];
                float u = (loc.x + ghw) / (2.0 * ghw);
                if (u < -0.05 || u > 1.05 || abs(loc.y) > P_HD[i] + 0.07) continue;
                float in_p = smoothstep(-0.04, 0.06, u) * (1.0 - smoothstep(0.94, 1.04, u)) *
                             (1.0 - smoothstep(P_HD[i] - 0.04, P_HD[i] + 0.06, abs(loc.y)));
                float drop = abs(ym - air_p.y);
                float r_tmp;
                vec3 mist = sample_raw_by_idx(i, clamp(u, 0.0, 1.0), 0.5, 0.04, r_tmp);
                out_col += mist * in_p * exp(-drop * 2.1) * (0.045 + u_space * 0.060);
            }
        }
    }

    return out_col * lamp_gain;
}

bool intersect_pane(
    vec3 ro,
    vec3 rd,
    float max_t,
    int idx,
    out float t_hit,
    out vec3 hit_p,
    out vec2 hit_uv
) {
    if (abs(rd.y) < 1e-5) return false;
    float t = (P_YM[idx] - ro.y) / rd.y;
    if (t <= 0.001 || t >= max_t) return false;
    vec3 p = ro + rd * t;
    vec2 local = rot2(-u_prism_rot[idx]) * (p.xz - vec2(PRISM_X, PRISM_Z));
    float ghw = P_HW[idx] - P_RIM[idx];
    float ghd = P_HD[idx] - P_RIM[idx];
    if (abs(local.x) <= ghw && abs(local.y) <= ghd) {
        t_hit = t;
        hit_p = p;
        hit_uv = vec2((local.x + ghw) / (2.0 * ghw), (local.y + ghd) / (2.0 * ghd));
        return true;
    }
    return false;
}

vec3 shade_glass_pane(
    vec3 bg_col,
    vec3 rd,
    vec3 glass_p,
    vec2 g_uv,
    vec3 bulb_pos,
    int idx,
    float lamp_gain
) {
    float u = clamp(g_uv.x, 0.0, 1.0);
    float v = clamp(g_uv.y, 0.0, 1.0);
    bool is_seven = (idx % 2 == 0);

    float ripple_mod = 0.0;
    vec3 glass_col = sample_prism_spectrum(idx, u, v, 0.005, 0.016, ripple_mod);
    float seam = 0.0;

    if (is_seven) {
        for (int i = 1; i < 7; i++) {
            float edge = float(i) / 7.0;
            seam += exp(-pow((u - edge) * 145.0, 2.0));
        }
    } else {
        float e[6];
        band_edges(e);
        for (int i = 1; i < 5; i++) {
            seam += exp(-pow((u - e[i]) * 125.0, 2.0));
        }
    }

    vec3 to_light = normalize(bulb_pos - glass_p);
    float backlit = pow(max(dot(rd, to_light), 0.0), 7.0);
    float fresnel = pow(1.0 - abs(rd.y), 2.6);
    float edge_v = exp(-min(v, 1.0 - v) * 26.0) * 0.58;
    float internal_glint = pow(max(0.0, sin((u * 9.0 + v * 5.0 + u_aim.x * 1.8 + float(idx)) * 3.14159)), 8.0) * 0.42;

    vec3 transmitted = bg_col * mix(vec3(0.14), glass_col, 0.86);
    vec3 lit_glass = glass_col * (1.12 + internal_glint + backlit * 1.95 + u_audio.w * 0.32) * lamp_gain;
    lit_glass += vec3(0.70, 0.78, 0.90) * seam * 0.42 * lamp_gain;
    lit_glass += vec3(0.76, 0.80, 0.86) * (fresnel * 0.36 + edge_v) * lamp_gain;

    return mix(transmitted, lit_glass, 0.78);
}

vec3 cinema_lens_flare(vec2 p, vec3 ro, vec3 fw, vec3 rt, vec3 up, float focal, vec3 bulb_pos, float lamp_gain) {
    vec3 rel = bulb_pos - ro;
    float depth = dot(rel, fw);
    if (depth <= 0.05) return vec3(0.0);

    vec2 lp = vec2(dot(rel, rt), dot(rel, up)) * (focal / depth);
    float vis = smoothstep(1.35, 0.75, length(lp));
    if (vis <= 0.001) return vec3(0.0);

    vec2 d = p - lp;
    float streak_y = exp(-abs(d.y) * 58.0);
    float streak_x = exp(-abs(d.x) * 3.2);
    float streak_wide = exp(-abs(d.y) * 20.0) * exp(-abs(d.x) * 1.45);
    vec3 anamorphic = vec3(0.45, 0.76, 1.35) * (streak_y * streak_x * 0.95 + streak_wide * 0.24);

    vec3 ghosts = vec3(0.0);
    float pos_t[5] = float[5](-0.35, -0.78, -1.25, -1.75, 0.45);
    float rads[5]  = float[5](0.045, 0.075, 0.115, 0.055, 0.032);
    vec3 tints[5]  = vec3[5](
        vec3(0.30, 0.75, 1.25),
        vec3(1.10, 0.60, 0.32),
        vec3(0.70, 0.35, 1.20),
        vec3(0.35, 1.05, 0.85),
        vec3(1.15, 0.88, 0.45)
    );

    vec2 axis = lp;
    float axis_len = length(axis);
    vec2 axis_dir = axis_len > 1e-4 ? (axis / axis_len) : vec2(0.0, 1.0);

    for (int i = 0; i < 5; i++) {
        vec2 gp = axis * pos_t[i];
        float r = rads[i];
        float dr = length(p - (gp + axis_dir * 0.006));
        float dg = length(p - gp);
        float db = length(p - (gp - axis_dir * 0.006));

        float disc_r = smoothstep(r * 1.15, r * 0.25, dr) * 0.45 + exp(-pow((dr - r * 0.85) / (r * 0.22), 2.0)) * 0.55;
        float disc_g = smoothstep(r * 1.15, r * 0.25, dg) * 0.45 + exp(-pow((dg - r * 0.85) / (r * 0.22), 2.0)) * 0.55;
        float disc_b = smoothstep(r * 1.15, r * 0.25, db) * 0.45 + exp(-pow((db - r * 0.85) / (r * 0.22), 2.0)) * 0.55;

        ghosts += vec3(disc_r, disc_g, disc_b) * tints[i] * 0.14;
    }

    float ring_r = length(p + axis * 0.30);
    float ring_rad = 0.36 + 0.08 * axis_len;
    float halo_r = exp(-pow((ring_r - ring_rad * 1.02) * 16.0, 2.0));
    float halo_g = exp(-pow((ring_r - ring_rad) * 16.0, 2.0));
    float halo_b = exp(-pow((ring_r - ring_rad * 0.98) * 16.0, 2.0));
    vec3 ring_halo = vec3(halo_r * 1.05, halo_g * 0.90, halo_b * 1.25) * 0.11;

    return (anamorphic + (ghosts + ring_halo) * (0.75 + u_space * 0.65)) * vis * lamp_gain;
}

void main() {
    vec2 p = (gl_FragCoord.xy - 0.5 * u_res) / u_res.y;

    float yaw = u_cam.x;
    float pitch = u_cam.y;
    float zoom = clamp(u_cam.z, 0.08, 6.00);

    vec3 target = vec3(PRISM_X, 0.38, PRISM_Z);
    float az = clamp(-0.18 + yaw, -1.52, 1.52);
    float el = clamp(-0.28 + pitch, -1.46, 0.96);

    float radius;
    float focal;
    if (zoom >= 1.0) {
        float dolly = clamp((zoom - 1.0) / 5.0, 0.0, 1.0);
        radius = mix(4.15, 1.18, pow(dolly, 0.72));
        focal = 1.02 * (1.0 + (zoom - 1.0) * 0.42);
    } else {
        float pull = clamp((1.0 - zoom) / 0.92, 0.0, 1.0);
        radius = mix(4.15, 12.50, pow(pull, 1.15));
        focal = mix(1.02, 0.76, pull);
    }

    vec3 ro = target + radius * vec3(cos(el) * sin(az), sin(el), cos(el) * cos(az));
    ro.z = max(ro.z, 0.08);

    vec3 fw = normalize(target - ro);
    vec3 rt = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(rt, fw);
    vec3 rd = normalize(fw * focal + rt * p.x + up * p.y);

    vec3 bulb_pos, lamp_dir;
    light_rig(bulb_pos, lamp_dir);

    float breathe = 1.0 + 0.014 * sin(u_time * 1.15) + u_audio.x * 0.16;
    float lamp_gain = pow(clamp(u_lamp, 0.0, 1.6), 1.35) * breathe;

    vec3 col = vec3(0.0);
    float t_wall = 1e5;
    if (rd.z < -1e-5) {
        float t = (0.0 - ro.z) / rd.z;
        if (t > 0.0) {
            t_wall = t;
            vec3 wall_p = ro + rd * t_wall;
            col = shade_back_wall(wall_p, bulb_pos, lamp_dir, lamp_gain);
        }
    }

    float t_obj = 0.0;
    int hit_idx = 0;
    bool hit_obj = false;
    float max_march = min(t_wall, radius + 4.5);
    for (int i = 0; i < 96; i++) {
        vec3 pos = ro + rd * t_obj;
        vec2 d = map_prism_frames(pos);
        if (d.x < 0.0007) {
            hit_obj = true;
            hit_idx = int(d.y + 0.5);
            break;
        }
        t_obj += d.x;
        if (t_obj > max_march) break;
    }

    float limit_t = hit_obj ? t_obj : t_wall;

    if (hit_obj) {
        vec3 pos = ro + rd * t_obj;
        vec3 n = calc_frame_normal(pos);
        vec3 to_l = normalize(bulb_pos - pos);
        float ndl = max(dot(n, to_l), 0.0);
        vec3 view_d = -rd;
        vec3 half_v = normalize(to_l + view_d);
        float spec = pow(max(dot(n, half_v), 0.0), 48.0);

        vec3 metal = vec3(0.84, 0.85, 0.87);
        float rim_glow = pow(1.0 - max(dot(n, view_d), 0.0), 2.2) * 0.52;
        col = metal * (0.14 + 0.72 * ndl + rim_glow) * lamp_gain;
        col += vec3(0.82, 0.78, 0.68) * spec * lamp_gain;
        float y_top = P_YM[hit_idx] + P_HH[hit_idx];
        float top_edge = smoothstep(y_top - 0.005, y_top, pos.y);
        col += vec3(1.18, 1.12, 0.98) * top_edge * lamp_gain;
    }

    float hit_t[9];
    vec3 hit_p[9];
    vec2 hit_uv[9];
    int hit_id[9];
    int hit_n = 0;

    for (int i = 0; i < NUM_PRISMS; i++) {
        float th;
        vec3 hp;
        vec2 huv;
        if (intersect_pane(ro, rd, limit_t, i, th, hp, huv)) {
            hit_t[hit_n] = th;
            hit_p[hit_n] = hp;
            hit_uv[hit_n] = huv;
            hit_id[hit_n] = i;
            hit_n += 1;
        }
    }

    for (int a = 0; a < 9; a++) {
        if (a >= hit_n) break;
        for (int b = a + 1; b < 9; b++) {
            if (b >= hit_n) break;
            if (hit_t[b] > hit_t[a]) {
                float tt = hit_t[a]; hit_t[a] = hit_t[b]; hit_t[b] = tt;
                vec3 tp = hit_p[a]; hit_p[a] = hit_p[b]; hit_p[b] = tp;
                vec2 tu = hit_uv[a]; hit_uv[a] = hit_uv[b]; hit_uv[b] = tu;
                int ti = hit_id[a]; hit_id[a] = hit_id[b]; hit_id[b] = ti;
            }
        }
    }

    float nearest_t = limit_t;
    for (int k = 0; k < 9; k++) {
        if (k >= hit_n) break;
        col = shade_glass_pane(col, rd, hit_p[k], hit_uv[k], bulb_pos, hit_id[k], lamp_gain);
        nearest_t = min(nearest_t, hit_t[k]);
    }

    col += refracted_air_glow(ro, rd, rt, up, nearest_t, bulb_pos, lamp_gain);
    col += cinema_lens_flare(p, ro, fw, rt, up, focal, bulb_pos, lamp_gain);

    o_color = vec4(max(col, vec3(0.0)), 1.0);
}
