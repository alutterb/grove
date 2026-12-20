shader_type spatial;
// UV and UV2 carry the four painted biome weights. Dune receives the
// unallocated weight, so interpolation cannot introduce a third biome.
varying vec3 world_point;
varying vec4 regions;
varying float grade;
uniform bool skyline = false;

float hash21(vec2 p){
	vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float noise_at(vec2 p){
	vec2 i=floor(p);
	vec2 w=fract(p);
	w=w*w*(3.-2.*w);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),w.x),mix(hash21(i+vec2(0,1)),hash21(i+vec2(1,1)),w.x),w.y);
}

void vertex(){
	world_point=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	regions=vec4(UV,UV2);
	grade=NORMAL.y;
}

void fragment(){
	vec2 p=world_point.xz;
	vec4 w=max(regions,vec4(0.));
	float sand=clamp(1.-dot(w,vec4(1.)),0.,1.);
	float mass=noise_at(p*.19);
	float tuft=noise_at(p*vec2(.87,1.31)+mass);
	// Let the fine speckles fade before the camera undersamples them.
	float detail=1.-smoothstep(.03,.11,length(fwidth(p)));
	float chip=mix(.5,hash21(floor(p*13.0)),detail);
	float warm=floor((mass*.59+tuft*.34+chip*.07)*7.)/6.;
	vec3 base=mix(vec3(.10,.38,.30),vec3(.66,.79,.39),warm)*w.r
		+mix(vec3(.56,.74,.88),vec3(.95,.95,1.),warm)*w.g
		+mix(vec3(.65,.27,.14),vec3(.95,.64,.33),warm)*w.b
		+mix(vec3(.27,.22,.39),vec3(.79,.42,.60),warm)*w.a
		+mix(vec3(.80,.52,.29),vec3(.99,.86,.56),warm)*sand;
	float ledge=fract(world_point.y*.55+mass*.45+tuft*.16);
	float rib=smoothstep(.76,.82,ledge)*(1.-smoothstep(.92,1.,ledge));
	float arid=clamp(w.b+sand,0.,1.);
	vec3 rock=mix(vec3(.30,.37,.46),vec3(.70,.31,.18),arid);
	rock=mix(rock,vec3(.91,.73,.58),rib*.30+mass*.18);
	float cliff=1.-smoothstep(.70,.89,grade+tuft*.12-.06);
	float wave=sin(p.x*6.+tuft*2.+sin(p.y*5.));
	vec3 ground=mix(base,rock,cliff);
	ground*=.94+.09*chip+.05*wave*sand;
	ground+=vec3(.11,.10,.06)*step(.992,chip)*(1.-cliff);
	if(skyline){
		float frost=smoothstep(12.,16.,world_point.y-tuft*5.)*(1.-arid);
		float faceted=.97+.025*floor(mass*4.);
		ground=mix(mix(rock*.8,base,.22+.45*sand),vec3(.9,.92,.94),frost)*faceted;
	}
	ALBEDO=ground*.70;
	ROUGHNESS=.94;
}
