// one source for dx9 (vs_3_0 / ps_3_0) and shaderapidx12 (vs_5_1 / ps_5_0, DX12=1)
// every guide strand is a bezier curve sent as a bone, bone 0 = model matrix, bone 51 = settings
// texcoord0: along the guide, random number (64 and up = short hair) + side, root to tip, half width
// texcoord1: slope xyz, w = open direction packed into one float
// color: melanin, tip fade, is beard, openness
#ifdef DX12
	#define CLIP_POS SV_Position
	#define OUT_COLOR SV_Target0
#else
	#define CLIP_POS POSITION
	#define OUT_COLOR COLOR0
#endif

struct V2P
{
	float4 pos : CLIP_POS; float3 uv : TEXCOORD0; float3 tangent : TEXCOORD1; float3 view : TEXCOORD2; float4 color : TEXCOORD3; float3 world : TEXCOORD4; float3 facing : TEXCOORD5;
#ifdef DX12
	float4 clip0 : SV_ClipDistance0; float2 clip1 : SV_ClipDistance1; // custom clip planes
#endif
};

#ifdef VERTEX
struct VS_IN
{
	float3 offset : POSITION; float4 color : COLOR0; float4 a : TEXCOORD0; float4 slope : TEXCOORD1; float2 weight : BLENDWEIGHT;
#ifdef DX12
	uint4 bone : BLENDINDICES;
#else
	float4 bone : BLENDINDICES;
#endif
};

#ifdef DX12
cbuffer Constants : register(b0) { float4 cEyePos : packoffset(c2); row_major float4x4 cViewProj : packoffset(c8); float4 cClip[6] : packoffset(c226); };
struct Bone { float4 row[3]; };
StructuredBuffer<Bone> cBone : register(t0, space1);
#define ROW(b, r) cBone[b].row[r]
#define PROJECT(p) mul(cViewProj, p)
#else
const float4 cEyePos : register(c2);
const float4x4 cViewProj : register(c8);
const float4 cBone[159] : register(c58);
#define ROW(b, r) cBone[(b) * 3 + r]
#define PROJECT(p) mul(p, cViewProj)
#endif

V2P main(VS_IN v)
{
	V2P o;
#ifdef DX12
	uint2 b = v.bone.xy;
#else
	float2 b = D3DCOLORtoUBYTE4(v.bone).xy;
#endif
	float4 r0 = ROW(b.x, 0) * v.weight.x + ROW(b.y, 0) * v.weight.y;
	float4 r1 = ROW(b.x, 1) * v.weight.x + ROW(b.y, 1) * v.weight.y;
	float4 r2 = ROW(b.x, 2) * v.weight.x + ROW(b.y, 2) * v.weight.y;
	float t = v.a.x, u = 1 - t;
	float4 at = float4(u * u * u, 3 * t * u * u, 3 * t * t * u, t * t * t);
	float4 dt = float4(-3 * u * u, 3 * u * (u - 2 * t), 3 * t * (2 * u - t), 3 * t * t);
	float4 set = ROW(51, 0);
	float3 p = v.offset * (1 - set.x * smoothstep(0, 1, v.a.z)) + float3(dot(r0, at), dot(r1, at), dot(r2, at));
	float3 d = v.slope.xyz + float3(dot(r0, dt), dot(r1, dt), dot(r2, dt));
	float3 w = float3(dot(ROW(0, 0), float4(p, 1)), dot(ROW(0, 1), float4(p, 1)), dot(ROW(0, 2), float4(p, 1)));
	float3 T = normalize(float3(dot(ROW(0, 0).xyz, d), dot(ROW(0, 1).xyz, d), dot(ROW(0, 2).xyz, d)));
	float3 side = cross(T, cEyePos.xyz - w);
	float edge = frac(v.a.y) < 0.5 ? -1 : 1, seed = floor(v.a.y);
	float3 E = cEyePos.xyz - w;
	// tilt the ribbon a bit so they don't cut into each other in steps
	w += (side * rsqrt(max(dot(side, side), 1e-8)) * set.y + E * rsqrt(dot(E, E)) * (frac(seed * 0.618) * 2.4 - 1.2) * min(set.y, 1)) * edge * v.a.w;
	o.pos = PROJECT(float4(w, 1));
	float3 f = floor(v.slope.w * float3(1 / 16384.0, 1 / 128.0, 1));
	f = float3(f.x, f.yz - 128 * f.xy) / 63 - 64 / 63.0;
	o.facing = float3(dot(ROW(0, 0).xyz, f), dot(ROW(0, 1).xyz, f), dot(ROW(0, 2).xyz, f));
	o.uv = float3(seed + 0.5 + 0.42 * edge, v.a.z, set.z); o.tangent = T; o.view = cEyePos.xyz - w; o.color = v.color; o.world = w;
#ifdef DX12
	o.clip0 = float4(dot(o.pos, cClip[0]), dot(o.pos, cClip[1]), dot(o.pos, cClip[2]), dot(o.pos, cClip[3]));
	o.clip1 = float2(dot(o.pos, cClip[4]), dot(o.pos, cClip[5]));
#endif
	return o;
}
#else

#ifdef DX12
cbuffer Constants : register(b0)
{
	float4 cHead : packoffset(c0); float4 cFog : packoffset(c1); float4 cSky : packoffset(c2); float4 cGround : packoffset(c3);
	float4 cLX : packoffset(c11); float4 cLY : packoffset(c12); float4 cLZ : packoffset(c13); float4 cLW : packoffset(c14);
	float4 cCol0 : packoffset(c15); float4 cCol1 : packoffset(c16); float4 cCol2 : packoffset(c17); float4 cSide : packoffset(c18);
};
#else
const float4 cHead : register(c0); // xyz head, w wetness
const float4 cFog : register(c1); // start, 1/range, max density, exposure
const float4 cSky : register(c2); // light from above, w skull radius
const float4 cGround : register(c3); // light from below
const float4 cLX : register(c11); // $viewprojmat, x y z and 1/distance of 3 lights
const float4 cLY : register(c12);
const float4 cLZ : register(c13);
const float4 cLW : register(c14);
const float4 cCol0 : register(c15); // $invviewprojmat, 3 light colors
const float4 cCol1 : register(c16);
const float4 cCol2 : register(c17);
const float4 cSide : register(c18);
#endif

static const float PI = 3.14159265;

float4 Hash(float4 p) { p = frac(p * 0.1031); p *= p + 33.33; p *= p + p; return frac(p); }
float4 Wave(float4 x) { x = frac(x) * 2 - 1; return 4 * x * (1 - abs(x)); } // fake sine

float4 main(V2P i) : OUT_COLOR
{
	// strands, 2 layers that fade into each other with distance
	float seed = floor(i.uv.x), v = i.uv.y, u = (i.uv.x - seed - 0.08) / 0.84, fuzz = step(63.5, seed), beard = i.color.b;
	float2 du = float2(ddx(u), ddy(u));
	float size = sqrt(dot(du, du)) + 1e-5;
	float level = clamp(-log2(size * 1.7), 1, 5 - 3 * fuzz), l0 = floor(level), f = level - l0;
	float2 lay = float2(l0, l0 + 1), many = exp2(lay);
	float4 h0 = Hash(seed + lay.xyxy * 7.3 + float4(0.37, 0.37, 63.1, 63.1));
	float4 w = Wave(v * float4(0.8, 0.8, 2.07, 2.07) + h0);
	float2 x = (u + (w.xy + 0.5 * w.zw) * v * lerp(0.15, 0.31, beard)) * many;
	float2 id = floor(x);
	float4 r1 = Hash(id.xyxy + seed * 17 + lay.xyxy * 37 + float4(0, 0, 211, 211));
	float4 r2 = Hash(r1 * 911 + 3.7);
	float2 t = saturate(v / (0.45 + 0.55 * r1.xy));
	float2 halfWidth = (0.28 + 0.24 * r1.zw) * (1 - 0.2 * fuzz - 0.2 * beard) * (1 - t * t * t) * saturate((v - 0.1 * r2.zw) * 15 + 0.2);
	float2 px = size * many, blur = saturate(px * 1.5 - 0.9);
	float2 cover = saturate((halfWidth - abs(x - id - 0.35 - 0.3 * r2.zw)) / px + 0.5);
	cover = lerp(cover, 2 * halfWidth, blur) * (abs(id + 0.5 - 0.5 * many) < 0.5 * many);
	float hole = 1 - lerp(cover.x, cover.y, f);
	cover *= float2(1 - f * f, f * (2 - f));
	// fill the gaps or the skin shines through
	float fill = (1 - fuzz) * (1 - 0.6 * beard) * saturate(v * 20) * saturate(2.4 - 3 * v) * saturate(3 - abs(u * 6 - 3)) * 0.85;
	float alpha = (1 - (1 - cover.x) * (1 - cover.y) * (1 - fill)) * saturate(4 - 4 * v);
	// clear pixels would hide the hair behind them
	clip(alpha - lerp(0.4, 0.22, fuzz)); alpha = saturate(alpha * lerp(1.4, 1, fuzz));
	float2 tone = lerp(r1.zw, 0.5, blur);
	float4 look = lerp(float4(r1.xy, r2.xy), 0.5, blur.xyxy);
	float rnd = lerp(tone.y, tone.x, cover.x), low = 1 - lerp(look.y, look.x, cover.x);
	float shift = (lerp(look.w, look.z, cover.x) - 0.5) * 0.3 + 0.05 * w.z;

	float wet = cHead.w, dist2 = dot(i.view, i.view), idist = rsqrt(dist2);
	float3 T = normalize(i.tangent), V = i.view * idist, p = i.world - cHead.xyz;
	float3 s = lerp(float3(cLX.w, cLY.w, cLZ.w), float3(cCol0.w, cCol1.w, cCol2.w), i.color.g)
			 * (2 * i.color.r) * lerp(0.68 + 0.64 * rnd, 0.55 + 0.9 * rnd, beard) * (1 + 0.3 * wet);
	float2 old = step(frac(r1.xy * 57.3) + 0.001, i.uv.z); // grey hairs
	s *= 1 - 0.8 * lerp(lerp(old.y, old.x, cover.x), i.uv.z, 0.85 * saturate(size * 12 - 0.9)); // no grey stripes from far away
	s = max(s, 0.02);
	float3 q = float3(p.xy, lerp(max(p.z, 0.4 * p.z), 0.5 * p.z + 1.4, i.color.b));
	float qq = dot(q, q), iq = rsqrt(qq);
	float gap = 0.4 + 1.2 * hole + 2.5 * low * low;
	gap += 3 * saturate(1 - 4 * v) + i.color.b;

	// 3 lights at once, one per component
	float3 lx = cLX.xyz - p.x * cLW.xyz, ly = cLY.xyz - p.y * cLW.xyz, lz = cLZ.xyz - p.z * cLW.xyz;
	float3 fall = 1 / max(lx * lx + ly * ly + lz * lz, 0.2), il = sqrt(fall);
	lx *= il; ly *= il; lz *= il;
	float3 sl = T.x * lx + T.y * ly + T.z * lz, vl = V.x * lx + V.y * ly + V.z * lz, b = q.x * lx + q.y * ly + q.z * lz;
	float sv = dot(T, V), cv2 = max(1 - sv * sv, 1e-3), icv = rsqrt(cv2);
	float3 cl2 = max(1 - sl * sl, 1e-3), icl = rsqrt(cl2), cl = cl2 * icl;
	float3 cphi = clamp((vl - sl * sv) * icl * icv, -1, 1);
	float3 chalf = sqrt(0.5 + 0.5 * cphi);
	float3 cd = sqrt(saturate(0.5 + 0.5 * (cl * cv2 * icv + sl * sv)));

	// how much hair is in front of the light
	float3 F = i.facing;
	float3 see = i.color.a + 3 * (F.x * lx + F.y * ly + F.z * lz);
	float3 n = -log(clamp(see * 2.1 - 0.2, 0.015, 1)) / 0.4 * (0.15 + 0.85 * cl) + gap;
	float3 skull = 1 - saturate((cSky.w * cSky.w - qq + b * b) * 0.12) * saturate(b * -0.5);
	fall *= skull;

	// highlights: reflected, through and bounced inside the strand
	float rough = 0.085 * (1 - 0.45 * wet);
	float3 sum = sl + sv + shift;
	float3 xr = (sum + 0.09) / rough, xt = (sum - 0.035) / (0.5 * rough + 0.03), xb = (sum - 0.14) / (2 * rough);
	float3 k = 1 - cd * chalf, k2 = k * k, g = 1 - cd, g2 = g * g;
	float3 R = exp(-0.5 * xr * xr - n) * ((0.1 + 0.3 * rnd) / (2.5066 * rough)) * chalf * (0.0465 + 0.9535 * k2 * k2 * k);
	float3 TT = exp(-0.5 * xt * xt - 3.65 * cphi - 3.96 - n) * (0.86 / (2.5066 * (0.5 * rough + 0.03))) * (1 - g2);
	float3 TRT = exp(-0.5 * xb * xb + 12.25 * cphi - 11.92 - n) * (1 / (2.5066 * 2 * rough)) * (0.064 + 0.45 * g2 * (1 - g2));
	float3 ab = s * s, tint = exp(ab * (-1.87 * rsqrt(1 - 0.416 * sv * sv)));

	// light bouncing between hairs
	float3 N = normalize(q * iq * 0.25 + F * 2);
	float3 mu = saturate(saturate(0.92 * (N.x * lx + N.y * ly + N.z * lz) + 0.08)
		+ saturate(-vl) * exp(-n)); // edges glow against the light
	float3 cone = saturate(1 - sum * sum * 0.55); cone *= cone;
	float3 ms = mu * (0.27 + 0.76 * cone) * (1 + 0.4 * sl * sl) * fall / PI;
	float3 e = -s * 1.0;
	float3 path = 3.9 + n;
	float3 M0 = exp(e * path.x - 0.05 * n.x), M1 = exp(e * path.y - 0.05 * n.y), M2 = exp(e * path.z - 0.05 * n.z);
	R *= fall; TT *= fall; TRT *= fall;
	float3 c0 = R.x + tint * (TT.x + tint * TRT.x) + M0 * ms.x;
	float3 c1 = R.y + tint * (TT.y + tint * TRT.y) + M1 * ms.y;
	float3 c2 = R.z + tint * (TT.z + tint * TRT.z) + M2 * ms.z;
	float3 rgb = (c0 * cCol0.rgb + c1 * cCol1.rgb + c2 * cCol2.rgb) * PI;

	// ambient
	N = normalize(N + 0.6 * (V - T * sv));
	float3 amb = lerp(cGround.rgb, cSky.rgb, N.z * 0.5 + 0.5) * saturate(1 + dot(N, cSide.xyz));
	float na = -log(clamp(i.color.a * 3 - 0.2, 0.015, 1)) / 0.4 + gap;
	rgb += amb * (exp(-s * (3.9 + na) - 0.19 * na) + 0.03 * exp(-na));

	rgb *= cFog.w;
	float fog = min(saturate((dist2 * idist - cFog.x) * cFog.y), cFog.z);
	return float4(lerp(rgb, float3(cLW.w, cSide.w, cGround.w), fog * fog), alpha); // same curve as the game's fog
}
#endif
