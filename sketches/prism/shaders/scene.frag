#version 410

uniform vec2 u_res;
uniform float u_time;
uniform float u_lamp;
uniform vec2 u_aim;
uniform float u_space;
uniform vec3 u_cam;
uniform float u_band[5];
uniform float u_ripple[5];
uniform float u_top_band[7];
uniform float u_top_ripple[7];
uniform vec4 u_audio;

in vec2 uv;
out vec4 o_color;

const float SHELF_Y0 = 0.195;
const float SHELF_Y1 = 0.230;
const float SHELF_YM = 0.212;
const float SHELF_X0 = -0.24;
const float SHELF_X1 = 0.38;
const float SHELF_Z0 = 0.0;
const float SHELF_Z1 = 0.38;
const float RIM = 0.018;

const float TOP_Y0 = 0.640;
const float TOP_Y1 = 0.671;
const float TOP_YM = 0.655;
const float TOP_X0 = -0.44;
const float TOP_X1 = 0.58;
const float TOP_Z0 = 0.0;
const float TOP_Z1 = 0.37;
const float TOP_RIM = 0.015;

const vec3 LIGHT_ORIGIN = vec3(0.08, 1.38, 0.46);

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
    if (idx == 0) return vec3(1.85, 1.42, 0.42);
    if (idx == 1) return vec3(0.03, 0.68, 1.32);
    if (idx == 2) return vec3(0.02, 0.18, 1.30);
    if (idx == 3) return vec3(0.26, 0.02, 0.96);
    return vec3(1.05, 0.04, 0.50);
}

vec3 top_band_tint(int idx) {
    if (idx == 0) return vec3(1.75, 0.72, 0.24);
    if (idx == 1) return vec3(1.78, 1.32, 0.16);
    if (idx == 2) return vec3(0.76, 1.48, 0.18);
    if (idx == 3) return vec3(0.08, 1.28, 0.68);
    if (idx == 4) return vec3(0.04, 0.88, 1.24);
    if (idx == 5) return vec3(1.62, 0.22, 0.42);
    return vec3(1.40, 0.46, 1.02);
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
    float f1 = sin(u * count * 6.28318 + sin(v * 7.0 + shift) * 0.45);
    float f2 = sin(u * count * 12.56636 - v * 4.5 + shift * 1.3);
    float ridge = pow(max(0.0, 0.5 + 0.5 * f1), 4.0) * 0.65 + pow(max(0.0, 0.5 + 0.5 * f2), 6.0) * 0.55;
    float edge_seam = 0.0;
    float cell = fract(u * count);
    edge_seam = exp(-pow(min(cell, 1.0 - cell) * 18.0, 2.0));
    return ridge * 0.48 + edge_seam * 0.72;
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
        float wave = sin(v * 26.0 - phase * 14.0 + float(i) * 1.1) * exp(-v * 1.3) * energy;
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

vec3 sample_lower_spectrum(float u, float v, float blur, float disp, out float ripple_mod) {
    float r_mod, g_mod, b_mod;
    vec3 cr = sample_lower_raw(u - disp, v, blur, r_mod);
    vec3 cg = sample_lower_raw(u, v, blur, g_mod);
    vec3 cb = sample_lower_raw(u + disp, v, blur, b_mod);
    ripple_mod = g_mod;
    vec3 col = vec3(cr.r, cg.g, cb.b);
    float fil = caustic_filaments(u, v, 5.0, u_time * 0.65 + u_aim.x * 2.2);
    col *= 0.86 + fil * (0.45 + 0.35 * u_space + 0.25 * u_audio.w);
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
        float wave = sin(v * 20.0 - phase * 9.0 + float(i) * 0.9) * exp(-v * 1.0) * energy;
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

vec3 sample_upper_spectrum(float u, float v, float blur, float disp, out float ripple_mod) {
    float r_mod, g_mod, b_mod;
    vec3 cr = sample_upper_raw(u - disp, v, blur, r_mod);
    vec3 cg = sample_upper_raw(u, v, blur, g_mod);
    vec3 cb = sample_upper_raw(u + disp, v, blur, b_mod);
    ripple_mod = g_mod;
    vec3 col = vec3(cr.r, cg.g, cb.b);
    float fil = caustic_filaments(u, v, 7.0, -u_time * 0.55 + u_aim.x * 2.6);
    col *= 0.84 + fil * (0.50 + 0.38 * u_space + 0.30 * u_audio.w);
    return col;
}

void light_rig(out vec3 bulb_pos, out vec3 lamp_dir) {
    vec3 aim_pt = vec3(0.06 + u_aim.x * 0.48, 0.42, 0.16 + u_aim.y * 0.26);
    bulb_pos = LIGHT_ORIGIN + vec3(u_aim.x * 0.24, 0.0, u_aim.y * 0.12);
    lamp_dir = normalize(aim_pt - bulb_pos);
}

float sd_box(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sd_prism_frame(vec3 p, float x0, float x1, float y0, float y1, float z0, float z1, float rim) {
    vec3 c = vec3(0.5 * (x0 + x1), 0.5 * (y0 + y1), 0.5 * (z0 + z1));
    vec3 h = vec3(0.5 * (x1 - x0), 0.5 * (y1 - y0), 0.5 * (z1 - z0));
    float outer = sd_box(p - c, h) - 0.0016;
    vec3 inner_h = vec3(h.x - rim, h.y + 0.02, h.z - rim * 0.85);
    vec3 inner_c = c + vec3(0.0, 0.0, -rim * 0.15);
    float cutout = sd_box(p - inner_c, inner_h);
    return max(outer, -cutout);
}

vec2 map_prism_frames(vec3 p) {
    float bot = sd_prism_frame(p, SHELF_X0, SHELF_X1, SHELF_Y0, SHELF_Y1, SHELF_Z0, SHELF_Z1, RIM);
    float top = sd_prism_frame(p, TOP_X0, TOP_X1, TOP_Y0, TOP_Y1, TOP_Z0, TOP_Z1, TOP_RIM);
    return bot < top ? vec2(bot, 0.0) : vec2(top, 1.0);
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
    float x0,
    float x1,
    float y0,
    float y1,
    float ym,
    float z0,
    float z1,
    float rim,
    out float outer_shadow,
    out float glass_hit,
    out float edge_refract,
    out float u,
    out float v,
    out float blur
) {
    outer_shadow = 0.0;
    glass_hit = 0.0;
    edge_refract = 0.0;
    u = 0.0;
    v = 0.0;
    blur = 0.01;

    if (p.y >= y1 || bulb_pos.y <= y0) {
        return;
    }

    float dy = bulb_pos.y - p.y;
    float tm = (ym - p.y) / dy;
    if (tm <= 0.0 || tm >= 1.0) {
        return;
    }

    vec2 qm = p.xz + tm * (bulb_pos.xz - p.xz);
    float pen = clamp((0.009 + u_space * 0.015) * (tm / max(1.0 - tm, 0.12)), 0.004, 0.12);

    float gx0 = x0 + rim;
    float gx1 = x1 - rim;
    float gz0 = z0;
    float gz1 = z1 - rim;

    float pad_x = 0.036 + pen * 0.78;
    float in_shadow_x = smoothstep(x0 - pad_x, x0 + pen * 0.45, qm.x) *
                        (1.0 - smoothstep(x1 - pen * 0.45, x1 + pad_x, qm.x));
    float in_shadow_z = smoothstep(z0 - 0.02, z0 + 0.02, qm.y) *
                        (1.0 - smoothstep(z1 - 0.02, z1 + pad_x, qm.y));
    outer_shadow = clamp(in_shadow_x * in_shadow_z, 0.0, 1.0);

    float in_glass_x = smoothstep(gx0 - pen, gx0 + pen, qm.x) *
                       (1.0 - smoothstep(gx1 - pen, gx1 + pen, qm.x));
    float in_glass_z = smoothstep(gz0 - pen * 0.4, gz0 + pen * 0.4, qm.y) *
                       (1.0 - smoothstep(gz1 - pen, gz1 + pen, qm.y));
    glass_hit = clamp(in_glass_x * in_glass_z, 0.0, 1.0);

    float edge_l = exp(-pow((qm.x - gx0) / max(pen * 1.4, 0.012), 2.0));
    float edge_r = exp(-pow((qm.x - gx1) / max(pen * 1.4, 0.012), 2.0));
    edge_refract = (edge_l + edge_r) * in_glass_z;

    u = (qm.x - gx0) / (gx1 - gx0);
    v = clamp((qm.y - gz0) / (gz1 - gz0), 0.0, 1.0);
    blur = clamp(pen / (gx1 - gx0) * 1.15 + 0.004, 0.004, 0.12);
}

vec3 shade_back_wall(vec3 p, vec3 bulb_pos, vec3 lamp_dir, float lamp_gain) {
    vec3 n = vec3(0.0, 0.0, 1.0);
    vec3 pn = plaster_normal(p.xy, n, vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), 0.11);
    float grain = plaster(p.xy * 1.5);
    vec3 base_albedo = vec3(0.42, 0.44, 0.47) * (1.0 + grain * 0.08);

    vec3 to_l = bulb_pos - p;
    float dist = length(to_l);
    vec3 ldir = to_l / dist;
    float ndl = max(dot(pn, ldir), 0.0);

    float spot_cos = dot(-ldir, lamp_dir);
    float spot_wide = pow(clamp((spot_cos - 0.46) / 0.54, 0.0, 1.0), 2.6);
    float spot_core = pow(clamp((spot_cos - 0.72) / 0.28, 0.0, 1.0), 2.0);
    float atten = 1.0 / (0.44 + dist * dist * 1.35);
    float direct_spot = (0.28 * spot_wide + 1.08 * spot_core) * atten;

    float top_shadow, top_glass, top_edge_r, top_u, top_v, top_blur;
    eval_panel_filter(
        p, bulb_pos,
        TOP_X0, TOP_X1, TOP_Y0, TOP_Y1, TOP_YM, TOP_Z0, TOP_Z1, TOP_RIM,
        top_shadow, top_glass, top_edge_r, top_u, top_v, top_blur
    );

    float bot_shadow, bot_glass, bot_edge_r, bot_u, bot_v, bot_blur;
    eval_panel_filter(
        p, bulb_pos,
        SHELF_X0, SHELF_X1, SHELF_Y0, SHELF_Y1, SHELF_YM, SHELF_Z0, SHELF_Z1, RIM,
        bot_shadow, bot_glass, bot_edge_r, bot_u, bot_v, bot_blur
    );

    float top_drop = max(TOP_Y0 - p.y, 0.0);
    float top_disp = clamp(0.012 + top_drop * (0.018 + u_space * 0.020), 0.010, 0.055);
    float top_ripple = 0.0;
    vec3 top_spec = sample_upper_spectrum(top_u, top_v, top_blur, top_disp, top_ripple);
    float top_fade = exp(-top_drop * (0.72 - u_space * 0.16));
    float top_caustic = 1.0 + 0.55 * exp(-top_drop * 4.8) + top_ripple * 0.20;

    float bot_drop = max(SHELF_Y0 - p.y, 0.0);
    float bot_disp = clamp(0.014 + bot_drop * (0.022 + u_space * 0.024), 0.012, 0.065);
    float bot_ripple = 0.0;
    vec3 bot_spec = sample_lower_spectrum(bot_u, bot_v, bot_blur, bot_disp, bot_ripple);
    float bot_fade = exp(-bot_drop * (0.80 - u_space * 0.18));
    float bot_caustic = 1.0 + 0.62 * exp(-bot_drop * 4.6) + bot_ripple * 0.22;

    float under_top = smoothstep(TOP_Y1 + 0.015, TOP_Y0 - 0.015, p.y);
    float under_bot = smoothstep(SHELF_Y1 + 0.015, SHELF_Y0 - 0.015, p.y);

    float total_occ = max(max(top_shadow, top_glass) * under_top, max(bot_shadow, bot_glass) * under_bot);
    float wall_occlusion = 1.0 - 0.99 * total_occ;

    vec3 warm_bulb = vec3(1.08, 1.01, 0.90);
    vec3 col = base_albedo * warm_bulb * direct_spot * ndl * wall_occlusion * 0.78 * lamp_gain;

    float bot_block_of_top = 1.0 - 0.96 * max(bot_shadow, bot_glass) * under_bot;
    vec3 upper_beam = top_spec * top_glass * direct_spot * top_fade * top_caustic * bot_block_of_top * 2.85;

    float double_refract_wave = sin((bot_u * 14.0 - top_u * 9.0) * 3.14159 + u_time * 0.8) * 0.5 + 0.5;
    vec3 upper_tint = mix(vec3(1.0), 0.52 + 0.78 * top_spec, top_glass * 0.52);
    vec3 lower_beam = bot_spec * upper_tint * bot_glass * direct_spot * bot_fade * bot_caustic * (0.90 + 0.26 * double_refract_wave) * 3.65;

    vec3 top_edge_prism = vec3(1.35, 0.85, 0.45) * top_edge_r * exp(-top_drop * 2.4) * bot_block_of_top * direct_spot * 1.15;
    vec3 bot_edge_prism = vec3(0.75, 1.10, 1.45) * bot_edge_r * exp(-bot_drop * 2.2) * direct_spot * 1.35;

    col += base_albedo * (upper_beam + lower_beam + top_edge_prism + bot_edge_prism) * (0.76 + 0.48 * ndl) * lamp_gain;

    vec2 top_bounce_d = vec2((p.x - (TOP_X0 + 0.06)) * 1.55, (p.y - (TOP_Y1 + 0.04)) * 2.2);
    float top_shelf_bloom = exp(-dot(top_bounce_d, top_bounce_d) * 6.8) * smoothstep(TOP_Y0 - 0.04, TOP_Y1 + 0.02, p.y);
    col += base_albedo * vec3(1.32, 1.24, 1.02) * top_shelf_bloom * (0.68 + 0.35 * u_top_band[0]) * lamp_gain;

    vec2 bot_bounce_d = vec2((p.x - (SHELF_X0 + 0.04)) * 1.75, (p.y - (SHELF_Y1 + 0.03)) * 2.4);
    float bot_shelf_bloom = exp(-dot(bot_bounce_d, bot_bounce_d) * 7.8) * smoothstep(SHELF_Y0 - 0.04, SHELF_Y1 + 0.02, p.y);
    col += base_albedo * vec3(1.24, 1.18, 1.00) * bot_shelf_bloom * (0.58 + 0.35 * u_band[0]) * lamp_gain;

    float top_ao_x = smoothstep(TOP_X0 - 0.03, TOP_X0 + 0.015, p.x) *
                     (1.0 - smoothstep(TOP_X1 - 0.015, TOP_X1 + 0.03, p.x));
    float top_ao_y = exp(-abs(p.y - TOP_YM) * 36.0);
    col *= 1.0 - 0.58 * top_ao_x * top_ao_y;

    float bot_ao_x = smoothstep(SHELF_X0 - 0.03, SHELF_X0 + 0.015, p.x) *
                     (1.0 - smoothstep(SHELF_X1 - 0.015, SHELF_X1 + 0.03, p.x));
    float bot_ao_y = exp(-abs(p.y - SHELF_YM) * 36.0);
    col *= 1.0 - 0.62 * bot_ao_x * bot_ao_y;

    return col;
}

vec3 refracted_air_glow(vec3 ro, vec3 rd, float max_t, vec3 bulb_pos, float lamp_gain) {
    vec3 to_l = bulb_pos - ro;
    float t_bulb = clamp(dot(to_l, rd), 0.0, max_t);
    vec3 closest_bulb = ro + rd * t_bulb;
    float d_bulb = length(closest_bulb - bulb_pos);

    float core = exp(-d_bulb * d_bulb * 210.0) * 1.45;
    float halo = exp(-d_bulb * 4.8) * 0.30;
    float outer = exp(-d_bulb * 2.0) * 0.07;

    vec3 a = bulb_pos;
    vec3 b = vec3(0.5 * (TOP_X0 + TOP_X1), TOP_Y1 + 0.02, 0.5 * (TOP_Z0 + TOP_Z1));
    vec3 ab = b - a;
    float ab_len = length(ab);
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
    float beam_r = mix(0.048, 0.38, frac);
    float beam = exp(-pow(d_seg / beam_r, 2.0) * 2.1) * smoothstep(0.0, 0.14, frac) * (1.0 - smoothstep(0.84, 1.0, frac));
    float above = smoothstep(TOP_Y0 - 0.02, TOP_Y1 + 0.08, p_ray.y);

    vec3 warm = vec3(1.08, 1.01, 0.90);
    vec3 out_col = warm * ((core + halo + outer) + beam * above * (0.26 + u_space * 0.28));

    float t_mid = clamp((0.20 - ro.z) / min(rd.z, -1e-4), 0.0, max_t);
    vec3 air_p = ro + rd * t_mid;
    if (air_p.y < TOP_Y0 && air_p.y > -0.95) {
        float dy_t = max(bulb_pos.y - air_p.y, 0.05);
        float tm_t = clamp((TOP_YM - air_p.y) / dy_t, 0.0, 0.99);
        float qx_t = air_p.x + tm_t * (bulb_pos.x - air_p.x);
        float u_t = (qx_t - (TOP_X0 + TOP_RIM)) / ((TOP_X1 - TOP_RIM) - (TOP_X0 + TOP_RIM));
        float in_t = smoothstep(-0.04, 0.06, u_t) * (1.0 - smoothstep(0.94, 1.04, u_t));
        float drop_t = max(TOP_Y0 - air_p.y, 0.0);
        float r_tmp;
        vec3 mist_t = sample_upper_raw(clamp(u_t, 0.0, 1.0), 0.5, 0.04, r_tmp);
        out_col += mist_t * in_t * exp(-drop_t * 3.2) * (0.07 + u_space * 0.09);
    }
    if (air_p.y < SHELF_Y0 && air_p.y > -1.1) {
        float dy_b = max(bulb_pos.y - air_p.y, 0.05);
        float tm_b = clamp((SHELF_YM - air_p.y) / dy_b, 0.0, 0.99);
        float qx_b = air_p.x + tm_b * (bulb_pos.x - air_p.x);
        float u_b = (qx_b - (SHELF_X0 + RIM)) / ((SHELF_X1 - RIM) - (SHELF_X0 + RIM));
        float in_b = smoothstep(-0.04, 0.06, u_b) * (1.0 - smoothstep(0.94, 1.04, u_b));
        float drop_b = max(SHELF_Y0 - air_p.y, 0.0);
        float r_tmp;
        vec3 mist_b = sample_lower_raw(clamp(u_b, 0.0, 1.0), 0.5, 0.04, r_tmp);
        out_col += mist_b * in_b * exp(-drop_b * 3.0) * (0.09 + u_space * 0.11);
    }

    return out_col * lamp_gain;
}

bool intersect_pane(
    vec3 ro,
    vec3 rd,
    float max_t,
    float ym,
    float gx0,
    float gx1,
    float gz0,
    float gz1,
    out float t_hit,
    out vec3 hit_p
) {
    if (abs(rd.y) < 1e-5) return false;
    float t = (ym - ro.y) / rd.y;
    if (t <= 0.001 || t >= max_t) return false;
    vec3 p = ro + rd * t;
    if (p.x >= gx0 && p.x <= gx1 && p.z >= gz0 && p.z <= gz1) {
        t_hit = t;
        hit_p = p;
        return true;
    }
    return false;
}

vec3 shade_glass_pane(
    vec3 bg_col,
    vec3 rd,
    vec3 glass_p,
    bool is_top,
    float lamp_gain
) {
    float gx0 = is_top ? (TOP_X0 + TOP_RIM) : (SHELF_X0 + RIM);
    float gx1 = is_top ? (TOP_X1 - TOP_RIM) : (SHELF_X1 - RIM);
    float gz0 = is_top ? TOP_Z0 : SHELF_Z0;
    float gz1 = is_top ? (TOP_Z1 - TOP_RIM) : (SHELF_Z1 - RIM);

    float u = clamp((glass_p.x - gx0) / (gx1 - gx0), 0.0, 1.0);
    float v = clamp((glass_p.z - gz0) / (gz1 - gz0), 0.0, 1.0);

    float ripple_mod = 0.0;
    vec3 glass_col;
    float seam = 0.0;

    if (is_top) {
        glass_col = sample_upper_spectrum(u, v, 0.005, 0.010, ripple_mod);
        for (int i = 1; i < 7; i++) {
            float edge = float(i) / 7.0;
            seam += exp(-pow((u - edge) * 145.0, 2.0));
        }
    } else {
        glass_col = sample_lower_spectrum(u, v, 0.006, 0.012, ripple_mod);
        float e[6];
        band_edges(e);
        for (int i = 1; i < 5; i++) {
            seam += exp(-pow((u - e[i]) * 125.0, 2.0));
        }
    }

    float fresnel = pow(1.0 - abs(rd.y), 2.8);
    float back_edge = exp(-v * 6.0) * 0.52;
    float front_edge = exp(-(1.0 - v) * 28.0) * 0.58;
    float internal_glint = pow(max(0.0, sin((u * 9.0 + v * 5.0 + u_aim.x * 1.8) * 3.14159)), 8.0) * 0.35;

    vec3 transmitted = bg_col * mix(vec3(0.10), glass_col, 0.90);
    vec3 lit_glass = glass_col * ((is_top ? 1.02 : 1.08) + back_edge + internal_glint + u_audio.w * 0.30) * lamp_gain;
    lit_glass += vec3(0.65, 0.72, 0.85) * seam * 0.38 * lamp_gain;
    lit_glass += vec3(0.70, 0.74, 0.80) * (fresnel * 0.32 + front_edge) * lamp_gain;

    return mix(transmitted, lit_glass, is_top ? 0.84 : 0.88);
}

void main() {
    vec2 p = (gl_FragCoord.xy - 0.5 * u_res) / u_res.y;

    float yaw = u_cam.x;
    float pitch = u_cam.y;
    float zoom = max(u_cam.z, 0.4);

    vec3 target = vec3(0.06, 0.34, 0.0);
    vec3 base_off = vec3(-0.48, -0.58, 2.86) - target;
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

    vec3 bulb_pos, lamp_dir;
    light_rig(bulb_pos, lamp_dir);

    float breathe = 1.0 + 0.012 * sin(u_time * 1.15) + u_audio.x * 0.14;
    float lamp_gain = clamp(u_lamp, 0.02, 1.6) * breathe;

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
    float hit_id = 0.0;
    bool hit_obj = false;
    float max_march = min(t_wall, 6.5);
    for (int i = 0; i < 88; i++) {
        vec3 pos = ro + rd * t_obj;
        vec2 d = map_prism_frames(pos);
        if (d.x < 0.0007) {
            hit_obj = true;
            hit_id = d.y;
            break;
        }
        t_obj += d.x;
        if (t_obj > max_march) break;
    }

    float limit_t = hit_obj ? t_obj : t_wall;
    float t_bot_g = 1e5, t_top_g = 1e5;
    vec3 p_bot_g, p_top_g;
    bool hit_bot_g = intersect_pane(
        ro, rd, limit_t, SHELF_YM, SHELF_X0 + RIM, SHELF_X1 - RIM, SHELF_Z0, SHELF_Z1 - RIM,
        t_bot_g, p_bot_g
    );
    bool hit_top_g = intersect_pane(
        ro, rd, limit_t, TOP_YM, TOP_X0 + TOP_RIM, TOP_X1 - TOP_RIM, TOP_Z0, TOP_Z1 - TOP_RIM,
        t_top_g, p_top_g
    );

    if (hit_obj) {
        vec3 pos = ro + rd * t_obj;
        vec3 n = calc_frame_normal(pos);
        vec3 to_l = normalize(bulb_pos - pos);
        float ndl = max(dot(n, to_l), 0.0);
        vec3 view_d = -rd;
        vec3 half_v = normalize(to_l + view_d);
        float spec = pow(max(dot(n, half_v), 0.0), 48.0);

        bool is_top = hit_id > 0.5;
        vec3 metal = is_top ? vec3(0.84, 0.85, 0.86) : vec3(0.78, 0.79, 0.80);
        float left_glow = smoothstep(0.3, 0.9, -n.x) * (1.05 + 0.40 * (is_top ? u_top_band[0] : u_band[0]));
        float front_face = smoothstep(0.5, 0.95, n.z);
        float bottom_face = smoothstep(0.5, 0.95, -n.y);
        col = metal * (0.12 + 0.62 * ndl + 0.85 * left_glow) * lamp_gain;
        col = mix(col, vec3(0.11, 0.12, 0.14) * lamp_gain, front_face * 0.74);
        col = mix(col, vec3(0.58, 0.60, 0.62) * lamp_gain, bottom_face * 0.28);
        col += vec3(0.65, 0.62, 0.55) * spec * lamp_gain;
        float y_top = is_top ? TOP_Y1 : SHELF_Y1;
        float top_edge = smoothstep(y_top - 0.005, y_top, pos.y);
        col += vec3(0.95, 0.92, 0.84) * top_edge * lamp_gain;
    }

    float nearest_t = limit_t;
    if (hit_bot_g && hit_top_g) {
        if (t_bot_g > t_top_g) {
            col = shade_glass_pane(col, rd, p_bot_g, false, lamp_gain);
            col = shade_glass_pane(col, rd, p_top_g, true, lamp_gain);
            nearest_t = t_top_g;
        } else {
            col = shade_glass_pane(col, rd, p_top_g, true, lamp_gain);
            col = shade_glass_pane(col, rd, p_bot_g, false, lamp_gain);
            nearest_t = t_bot_g;
        }
    } else if (hit_top_g) {
        col = shade_glass_pane(col, rd, p_top_g, true, lamp_gain);
        nearest_t = t_top_g;
    } else if (hit_bot_g) {
        col = shade_glass_pane(col, rd, p_bot_g, false, lamp_gain);
        nearest_t = t_bot_g;
    }

    col += refracted_air_glow(ro, rd, nearest_t, bulb_pos, lamp_gain);

    o_color = vec4(max(col, vec3(0.0)), 1.0);
}
