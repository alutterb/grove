shader_type spatial;

// One set of repeatable maps serves UV and object-space triplanar projection.
// Only the albedo map is in sRGB. Scalar maps and normal vectors are linear.
uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D roughness_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D metallic_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ao_map : repeat_enable, filter_linear_mipmap_anisotropic;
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

// Derive a frame for the *transformed* UVs. This also handles mirrored charts
// and imported geometry without stored tangents. Degenerate areas stay flat.
vec3 perturb(vec2 uv, vec3 position) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec3 px = dFdx(position);
	vec3 py = dFdy(position);
	float handedness = sign(dx.x*dy.y - dx.y*dy.x);
	vec3 u = px*dy.y - py*dx.y;
	vec3 v = py*dx.x - px*dy.x;
	u *= inversesqrt(max(1e-20, dot(u,u)));
	v *= inversesqrt(max(1e-20, dot(v,v)));
	vec3 m = texture(normal_map, uv).xyz * 2.0 - 1.0;
	return handedness * (u*m.x - v*m.y) / max(m.z, 0.35);
}

vec3 properties(vec2 uv) {
	return vec3(texture(ao_map,uv).r,texture(roughness_map,uv).r,texture(metallic_map,uv).r);
}

void fragment() {
	vec3 arm;
	vec3 offset;
	if (triplanar) {
		vec3 w = abs(local_normal);
		w *= w;
		w *= w;
		w /= max(0.00001, w.x + w.y + w.z);
		vec2 x = project_uv(vec2(-local_position.z, -local_position.y));
		vec2 y = project_uv(local_position.xz);
		vec2 z = project_uv(vec2(local_position.x, -local_position.y));
		ALBEDO = texture(albedo_map,x).rgb*w.x + texture(albedo_map,y).rgb*w.y + texture(albedo_map,z).rgb*w.z;
		arm = properties(x)*w.x + properties(y)*w.y + properties(z)*w.z;
		offset = perturb(x,VERTEX)*w.x + perturb(y,VERTEX)*w.y + perturb(z,VERTEX)*w.z;
	} else {
		vec2 uv = project_uv(UV);
		ALBEDO = texture(albedo_map,uv).rgb;
		arm = properties(uv);
		offset = perturb(uv,VERTEX);
	}
	NORMAL = normalize(NORMAL + (offset - NORMAL*dot(offset,NORMAL)) * relief);
	AO = arm.x;
	ROUGHNESS = arm.y;
	METALLIC = arm.z;
}
