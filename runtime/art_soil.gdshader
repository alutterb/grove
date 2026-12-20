shader_type spatial;

uniform vec4 ground : source_color = vec4(0.8,0.55,0.38,1.0);
uniform vec4 verge : source_color = vec4(0.5,0.32,0.24,1.0);
uniform vec4 gravel : source_color = vec4(0.9,0.77,0.62,1.0);
uniform bool paving = false;
uniform bool meadow = false;
varying vec2 position;

float hash21(vec2 p) {
	vec3 p3 = fract(p.xyx*vec3(0.1031,0.1030,0.0973));
	p3 += dot(p3,p3.yzx+33.33);
	return fract((p3.x+p3.y)*p3.z);
}
float noise(vec2 p){
	vec2 i=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),
		mix(hash21(i+vec2(0,1)),hash21(i+vec2(1,1)),f.x),f.y);
}
void vertex() {
	position = VERTEX.xz;
}
void fragment() {
	vec2 p = position;
	float mass = noise(p*0.33)+0.35*noise(p*1.1);
	float chip = noise(p*14.0);
	float grit = noise(p*41.0);
	float worn = noise(p*vec2(2.4,0.8));
	float axis = abs(p.x+0.8*sin(p.y*0.115));
	float path = smoothstep(1.8,3.2,axis+mass*0.71+worn*0.33);
	float tire = (1.0-smoothstep(0.05,0.15,abs(axis-0.83)+chip*0.03))*smoothstep(0.32,0.8,mass+grit*0.13);
	float cut = fract(p.y*7.0+axis*2.0);
	float print = tire * (0.48+step(0.44,cut)*0.52);
	float patches = floor(4.0*mass+0.49*chip)*0.25;
	vec3 c = mix(ground.rgb,verge.rgb,clamp((patches-0.23)*0.47+path*0.41,0.0,1.0));
	c = mix(c,gravel.rgb,0.23*smoothstep(0.77,0.81,chip)+0.13*(1.0-path));
	c *= 0.91+0.13*grit+0.1*chip-0.23*print;
	if (meadow) {
		vec2 stem = p * vec2(4.5,2.5);
		float herbs = floor(4.0*noise(stem+noise(p*.91)))*.25;
		float bank = 0.34*noise(p*.175)+0.32*herbs+0.45*noise(p*.68);
		float border = smoothstep(1.16,2.56,axis+herbs*.36+mass*.5);
		vec3 pasture = mix(ground.rgb, verge.rgb, clamp(bank*.98,0.0,1.0));
		vec3 trail = mix(gravel.rgb, ground.rgb,clamp(.16+bank*.5+chip*.13,0.0,1.0));
		c = mix(trail,pasture,border)*(.95+.11*herbs+.05*grit);
	}
	if (paving){
		vec2 seam = abs(fract(position/2.5)-0.5)*2.5;
		c *= 1.0-0.32*(1.0-smoothstep(0.012,0.027,min(seam.x,seam.y)));
		float edge = 1.0-smoothstep(0.03,0.05,abs(axis-1.85));
		c = mix(c,vec3(0.85,0.46,0.1),edge*smoothstep(0.1,0.88,mass+grit*0.30)*0.75);
	}
	ROUGHNESS=0.92;
	ALBEDO=c * (paving ? 0.76 : 0.61);
}
