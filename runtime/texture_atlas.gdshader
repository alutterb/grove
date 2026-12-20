shader_type spatial;

// Arrays retain independent mip chains and bilinear footprints even at the
// smallest level. Repeating a UV never samples the neighboring recipe.
uniform sampler2DArray color_bank : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2DArray data_bank : repeat_enable, filter_linear_mipmap_anisotropic;
uniform int layer = 0;
uniform bool triplanar = false;
uniform float tiles = 1.0;
uniform float rotation = 0.0;
uniform float relief = 1.0;

varying vec3 local_position;
varying vec3 local_normal;

void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
}

vec2 project_uv(vec2 uv) {
	float c = cos(rotation);
	float s = sin(rotation);
	return mat2(vec2(c, s), vec2(-s, c)) * ((uv - vec2(0.5)) * tiles) + vec2(0.5);
}

// Work in the same transformed UV frame as the ordinary finish shader.
// The two packed normal components are linear. Grove maps face forward.
vec3 perturb(vec2 uv, vec3 position, vec2 encoded) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec3 px = dFdx(position);
	vec3 py = dFdy(position);
	float handedness = sign(dx.x*dy.y - dx.y*dy.x);
	vec3 u = px*dy.y - py*dx.y;
	vec3 v = py*dx.x - px*dy.x;
	u *= inversesqrt(max(1e-20, dot(u,u)));
	v *= inversesqrt(max(1e-20, dot(v,v)));
	vec2 m = encoded * 2.0 - 1.0;
	float z = sqrt(max(0.0, 1.0 - dot(m,m)));
	return handedness * (u*m.x - v*m.y) / max(z, 0.35);
}

void fragment() {
	vec4 color_ao;
	vec2 surface;
	vec3 offset;
	float slot = float(layer);
	if (triplanar) {
		vec3 w = abs(local_normal);
		w *= w;
		w *= w;
		w /= max(0.00001, w.x + w.y + w.z);
		vec2 x = project_uv(vec2(-local_position.z, -local_position.y));
		vec2 y = project_uv(local_position.xz);
		vec2 z = project_uv(vec2(local_position.x, -local_position.y));
		color_ao = texture(color_bank,vec3(x,slot))*w.x +
			texture(color_bank,vec3(y,slot))*w.y +
			texture(color_bank,vec3(z,slot))*w.z;
		vec4 a = texture(data_bank,vec3(x,slot));
		vec4 b = texture(data_bank,vec3(y,slot));
		vec4 c = texture(data_bank,vec3(z,slot));
		surface = a.ba*w.x + b.ba*w.y + c.ba*w.z;
		offset = perturb(x,VERTEX,a.rg)*w.x + perturb(y,VERTEX,b.rg)*w.y +
			perturb(z,VERTEX,c.rg)*w.z;
	} else {
		vec2 uv = project_uv(UV);
		color_ao = texture(color_bank,vec3(uv,slot));
		vec4 packed = texture(data_bank,vec3(uv,slot));
		surface = packed.ba;
		offset = perturb(uv,VERTEX,packed.rg);
	}
	ALBEDO = color_ao.rgb;
	NORMAL = normalize(NORMAL + (offset - NORMAL*dot(offset,NORMAL)) * relief);
	AO = color_ao.a;
	ROUGHNESS = surface.x;
	METALLIC = surface.y;
}
