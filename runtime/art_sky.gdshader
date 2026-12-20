shader_type sky;

// Gradient bands and wind-sheared cloud banks. Color constants arrive as sRGB.
uniform vec4 horizon : source_color = vec4(1.0,0.66,0.44,1.0);
uniform vec4 zenith : source_color = vec4(0.1,0.29,0.46,1.0);
uniform vec4 cloud : source_color = vec4(1.0,0.77,0.58,1.0);
uniform vec4 disk : source_color = vec4(1.0,0.96,0.78,1.0);
uniform vec4 high_air : source_color = vec4(0.39,0.65,0.70,1.0);
uniform bool meadow = false;
uniform float night : hint_range(0.0,1.0) = 0.0;
uniform bool clocked = false;
uniform vec3 sun_direction = vec3(0.0,1.0,0.0);

float hash21(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx + 33.33);
	return fract((q.x + q.y)*q.z);
}
float noise(vec2 p){
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.0-2.0*f);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),
		mix(hash21(i+vec2(0,1)),hash21(i+vec2(1,1)),f.x),f.y);
}

// Stereographic projection keeps the star field continuous around the dome.
// Stable, sparse points, with a little bloom on the brightest ones.
vec3 starlight(vec3 d) {
	vec2 uv = d.xz/(1.0+max(d.y,0.0))*98.0;
	vec2 cell = floor(uv);
	float seed = hash21(cell);
	vec2 center = vec2(hash21(cell+9.1),hash21(cell-3.5))*.6+.2;
	float r = length(fract(uv)-center);
	float bright = smoothstep(.986,1.0,seed);
	float star = step(.93,seed)*(1.0-smoothstep(.0,.11+.06*bright,r));
	float glow = bright*.22*exp(-r*6.0);
	vec3 tint = mix(vec3(.65,.8,1.0),vec3(1.0,.85,.64),center.x);
	return tint*(star*(.48+.44*bright)+glow)*smoothstep(.015,.25,d.y);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = max(d.y,0.0);
	vec3 c = mix(horizon.rgb,high_air.rgb,smoothstep(0.05,0.47,h));
	c = mix(c,zenith.rgb,smoothstep(0.27,0.88,h));
	vec3 sun = clocked ? sun_direction : normalize(vec3(0.465,0.345,-1.0));
	float dist = distance(sun,d);
	float halo = 0.28*exp(-dist*4.0)+0.35*exp(-dist*10.0);
	float disc = 1.0-smoothstep(0.067,0.0685,dist);
	float moon = 0.0;
	if (clocked) {
		c = mix(c,zenith.rgb,.75*smoothstep(.0,.9,-d.y));
		halo *= smoothstep(-.23,.06,sun.y);
		disc *= smoothstep(-.012,.002,d.y);
		if (night > 0.0) {
			c += night*starlight(d);
			float lunar_dist = distance(-sun,d);
			moon = (1.0-smoothstep(.052,.054,lunar_dist))*smoothstep(.0,.12,-sun.y);
			vec3 silver = vec3(.82,.93,1.0);
			c = mix(c,silver,night*(.2*exp(-lunar_dist*4.0)+.46*exp(-lunar_dist*15.0)));
			// Project a few soft-edged maria in the plane of the disk.
			if (moon > 0.0) {
				vec3 east = normalize(cross(sun,vec3(0,1,0)));
				vec2 uv = vec2(dot(d,east),dot(d,cross(east,sun)))*52.0;
				float maria = smoothstep(.55,.66,noise(uv)*.74+noise(uv*2.6)*.26);
				c = mix(c,silver*(1.0-.17*maria),moon);
			}
		}
	}
	c = mix(c,disk.rgb,halo);
	c = mix(c,disk.rgb,disc);
	disc = max(disc,moon);
	vec2 plane = d.xz / max(0.035,h+0.02);
	if (clocked) {
		plane += sun.xz*vec2(.70,.19);
	}
	vec2 uv = plane*vec2(1.02,3.7)+vec2(35.6,9.4);
	float bank = noise(uv)*0.56+noise(uv*2.2)*0.28+noise(uv*5.7)*0.12+noise(uv*13.0)*0.04;
	float veil = smoothstep(0.04,0.21,h)*(1.0-smoothstep(0.52,0.9,h));
	float wisps = (0.32*smoothstep(0.56,0.58,bank)+0.34*smoothstep(0.64,0.66,bank)+0.23*smoothstep(0.71,0.73,bank));
	c = mix(c,cloud.rgb,veil*wisps*(1.0-disc*0.4));
	if (meadow) {
		vec2 cu = plane*vec2(.72,1.54)+vec2(2.18,.13);
		float density = .67*noise(cu)+.24*noise(cu*2.8)+.09*noise(cu*5.1);
		float cotton = .54*smoothstep(.57,.59,density)+.31*smoothstep(.625,.64,density);
		c = mix(c,cloud.rgb,cotton*veil*(1.0-disc));
	}
	if (!clocked) {
		vec2 stars = plane*107.0;
		float star = step(0.9945,hash21(floor(stars))) * (1.0 - smoothstep(0.075,0.20,length(fract(stars)-0.5)));
		c += vec3(star*smoothstep(0.25,0.75,h)*(0.26+0.56*night));
	}
	COLOR = c;
}
