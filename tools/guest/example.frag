#version 150
// Henge guest GL example. Texture coordinates run from (0,0) to (1,1).
in vec2 uv;
out vec4 color;
void main() {
    vec2 p = (uv - 0.5) * vec2(1.5, 1.);
    vec3 sky = mix(vec3(.03,.04,.12), vec3(.11,.38,.54), uv.y);
    float r = length(p);
    vec3 n = vec3(p/.32, sqrt(max(0., 1.-r*r/(.32*.32))));
    vec3 light = normalize(vec3(-.6,.75,.5));
    float lit = max(dot(n, light), 0.);
    vec3 ball = vec3(.06,.11,.25) + lit*vec3(.13,.76,.68)
              + pow(1.-n.z, 3.) * vec3(.55,.4,.7)
              + pow(max(dot(n, normalize(light+vec3(0,0,1))),0.), 46.) * .85;
    vec2 ring = mat2(.9397,-.342,.342,.9397)*p;
    float d = length(ring*vec2(1.,4.));
    float bands = smoothstep(.46,.465,d)*(1.-smoothstep(.54,.545,d))
                + smoothstep(.56,.565,d)*(1.-smoothstep(.58,.585,d));
    vec3 gold = vec3(1.,.73,.43);
    vec3 background = mix(sky,gold,bands);
    vec3 foreground = mix(ball,gold,bands*step(ring.y,0.));
    color = vec4(mix(foreground,background,smoothstep(.318,.322,r)),1.);
}
