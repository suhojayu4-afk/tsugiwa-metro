#include <flutter/runtime_effect.glsl>

// Input tiles describe the terrain. Build small decorative lots on the same
// 0.75-unit pixel grid as the surveyed city centres, anchored in map space.
uniform vec4 bounds;
uniform vec4 survey;
uniform sampler2D ground;
out vec4 fragColor;

float hash(vec2 p) {
    vec3 v = fract(vec3(p.xyx) * vec3(0.1031,0.1030,0.0973));
    v += dot(v, v.yzx + 33.33);
    return fract((v.x + v.y) * v.z);
}

float noiseAt(vec2 p) {
    vec2 i = floor(p);
    vec2 t = smoothstep(vec2(0.), vec2(1.), fract(p));
    return mix(mix(hash(i),hash(i+vec2(1.,0.)),t.x),
               mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.)),t.x),t.y);
}

vec3 town(vec2 p) {
    // Straight streets within a neighbourhood. Diagonal avenues separate
    // local grids, so neither streets nor roofs bend in the middle of a block.
    vec2 plan = vec2(dot(p,vec2(.96,.28)), dot(p,vec2(-.28,.96)));
    vec2 district = floor(plan / vec2(173.,119.));
    vec2 edge = mod(plan,vec2(173.,119.));
    if (edge.x < 2. || edge.y < 1.) return vec3(251.,249.,243.);
    float tilt = (hash(district)-.5)*.86;
    vec2 q = floor(p*1.12 + vec2(p.y,-p.x)*tilt);
    float row = floor(q.y / 19.);
    q.x += floor(hash(vec2(row,7.))*27.);
    vec2 block = floor(q / vec2(26.,19.));
    vec2 pos = mod(q, vec2(26.,19.));
    float b = hash(block);
    if (pos.y < 1. || pos.x < 1. || (pos.y == 10. && b < .62))
        return vec3(252.,251.,247.);
    if (b > .55) pos = pos.yx;
    vec2 lot = b > .87 ? vec2(8.,6.) : vec2(3.+floor(b*3.), 3.+floor(fract(b*11.)*3.));
    vec2 cell = floor(pos / lot);
    float h = hash(block*17. + cell);
    vec2 xy = mod(pos, lot);
    vec3 base = vec3(236.,231.,221.);
    if (h < .11) return base;
    if (h < .127) return mix(vec3(158.,194.,133.), vec3(196.,218.,170.),hash(p));
    vec2 end = lot - vec2(1.+floor(fract(h*39.)*2.),1.+floor(fract(h*71.)*2.));
    if (xy.x > end.x || xy.y > end.y) return base;
    if (xy.x == end.x || xy.y == end.y) return vec3(190.,184.,174.);
    if (b > .87) {
        if (xy.x == 0. || xy.y == 0.) return vec3(189.,192.,197.);
        return mix(vec3(206.,214.,224.),vec3(240.,240.,242.),h);
    }
    return h < .45 ? vec3(219.,205.,190.) : h < .7 ? vec3(198.,205.,216.) : vec3(227.,217.,202.);
}

vec4 terrain(vec2 p) {
    vec2 uv = ((p+.5)*.75 - bounds.xy)/bounds.zw;
    vec4 texel = texture(ground, clamp(uv,vec2(.00001),vec2(.99999)));
    vec3 c = texel.rgb * (255. / max(texel.a,.001));
    // Coarse highways have a full source pixel of brown casing per side.
    // Recover the verge from nearby land, keeping a narrow, crisp outline.
    if (c.r > 152. && c.r > c.g + 8. && c.g > c.b + 40. && c.b < 155.) {
        vec2 stepUV = 4.5 / bounds.zw;
        vec3 verge = c;
        for (int i=0; i<4; i++) {
            vec2 offset = i < 2 ? vec2(stepUV.x,0.) : vec2(0.,stepUV.y);
            vec2 sampleUV = uv + (i==0 || i==2 ? offset : -offset);
            vec3 n = texture(ground,clamp(sampleUV,vec2(.00001),vec2(.99999))).rgb*255.;
            if (n.r-n.g < verge.r-verge.g) verge = n;
        }
        if (verge.r < verge.g && c.r < 230.) {
            c = verge;
        } else if (c.r < 237.) {
            c = vec3(197.,146.,87.);
        } else {
            c = vec3(246.,200.,132.);
        }
    }
    float grain = hash(p);
    // Interpolate only to classify the land. Snap the output back to a
    // small palette, so a shoreline is not a smear of blue and green.
    if (c.b > c.r + 24. && c.b > 165.) {
        float depth = c.r;
        c = depth < 154. ? vec3(150.,196.,228.) :
            depth < 161. ? vec3(157.,201.,231.) :
            depth < 171. ? vec3(165.,207.,234.) : vec3(174.,213.,237.);
        if (hash(floor(p/vec2(5.,3.))) < .035 && mod(p.y,3.) == 0.)
            c = mix(c,vec3(218.,241.,248.),.38);
    } else if (c.g > c.r + 18. && c.g > c.b) {
        // Irregular clusters of trees with sunlit upper-left slopes.
        float grove = noiseAt(p/29.);
        float canopy = noiseAt(p/8. + grove*3.);
        float light = .48*grove + .85*canopy + .22*noiseAt(p/3.) + .13*grain - .50;
        if (c.r > 165.) {
            c = grain < .15 ? vec3(180.,210.,140.) : vec3(192.,222.,158.);
        } else {
            c = light < -.02 ? vec3(64.,116.,72.) :
                light < .24 ? vec3(86.,145.,83.) :
                light < .58 ? vec3(126.,182.,102.) : vec3(166.,207.,126.);
        }
    } else if (c.r > 214. && c.g > 220. && c.g-c.b > 14. && c.r <= c.g+3.) {
        vec2 plot = mod(p, vec2(19.,13.));
        float crop = hash(floor(p/vec2(19.,13.)));
        c = mix(c,vec3(176.,206.,125.),crop*.48);
        c += mod(p.y,3.) == 0. ? -8. : 2.;
        if (plot.x == 0. || plot.y == 0.) c += 12.;
    } else if (c.r > 200. && c.g > 195. && c.b > 181. && c.r-c.b < 30.) {
        c = town(p);
    } else if (c.r > 226. && c.g > 185. && c.b < 195.) {
        c = c.g < 215. ? vec3(246.,200.,132.) : vec3(250.,228.,169.);
    } else {
        c = floor(c/8.)*8. + 4.;
    }
    return vec4(clamp(c/255.,0.,1.)*texel.a,texel.a);
}

void main() {
    vec2 world = FlutterFragCoord().xy;
    vec2 p = floor(world / .75);
    if (survey.z > survey.x) {
        vec2 d = min(world-survey.xy, survey.zw-world);
        float border = min(d.x,d.y);
        // Leave the survey interior opaque. Only the outer band needs noise.
        float alpha = 1.;
        if (border < 84.) {
            float width = 48. + 36.*noiseAt(p/42.);
            alpha = smoothstep(0.,width,border);
        }
        fragColor = texture(ground,(world-bounds.xy)/bounds.zw)*alpha;
    } else {
        fragColor = terrain(p);
    }
}
