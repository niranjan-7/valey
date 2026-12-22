#version 320 es
precision highp float;

#include <flutter/runtime_effect.glsl>

layout(location = 0) uniform vec2 uSize;
layout(location = 1) uniform vec2 uTilt;
layout(location = 2) uniform vec4 uPrimary;
layout(location = 3) uniform vec4 uAccent;
layout(location = 4) uniform vec4 uFoil;
layout(location = 5) uniform vec4 uFlags; // x: uTime, y: uIsDark, z: uIsBack, w: intensity

layout(location = 0) out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

void main() {
  vec2 size = max(uSize, vec2(1.0));
  vec2 uv = FlutterFragCoord().xy / size;
  vec2 p = uv - 0.5;

  float uTime = uFlags.x;
  float isDark = uFlags.y;
  float isBack = uFlags.z;
  float intensity = uFlags.w;

  vec2 tilt = clamp(uTilt, vec2(-1.0), vec2(1.0));

  // 1. Base metallic mesh tone with gentle perimeter vignette
  float cornerDist = length(p * vec2(1.15, 0.95));
  vec3 base = mix(uPrimary.rgb, uPrimary.rgb * (isDark > 0.5 ? 0.68 : 0.88), smoothstep(0.15, 0.78, cornerDist));

  // 2. Parallax accent glow orb reacting to phone tilt / finger drag
  vec2 orbCenter = vec2(-0.28, -0.32) + tilt * vec2(0.24, 0.18);
  float orbDist = length((p - orbCenter) * vec2(0.95, 1.2));
  float orbGlow = exp(-3.4 * orbDist * orbDist) * (isBack > 0.5 ? 0.25 : 0.52);
  base = mix(base, uAccent.rgb, clamp(orbGlow, 0.0, 0.75));

  // Secondary subtle counter-orb in opposite corner for mesh richness
  vec2 orb2Center = vec2(0.36, 0.34) - tilt * vec2(0.14, 0.10);
  float orb2Dist = length((p - orb2Center) * vec2(1.0, 1.25));
  float orb2Glow = exp(-4.2 * orb2Dist * orb2Dist) * (isBack > 0.5 ? 0.12 : 0.28);
  base += uFoil.rgb * orb2Glow * (isDark > 0.5 ? 0.22 : 0.12);

  // 3. Anisotropic specular light ribbon + soft bloom halo
  vec2 lightDir = normalize(vec2(0.76, 0.58) + tilt * 0.22);
  float band = dot(p - tilt * 0.34, lightDir);
  float sharpSheen = exp(-28.0 * band * band) * (isBack > 0.5 ? 0.10 : 0.24) * intensity;
  float wideBloom = exp(-5.0 * band * band) * (isBack > 0.5 ? 0.06 : 0.14) * intensity;

  vec3 sheenTint = mix(vec3(1.0), uFoil.rgb, 0.45);
  base += sheenTint * (sharpSheen + wideBloom);

  // 4. Brushed metal streaks & fine micro-grain noise (anodized surface)
  float grain = (hash12(FlutterFragCoord().xy + vec2(floor(uTime * 0.0), 0.0)) - 0.5) * 0.022;
  float brushStreak = (hash12(vec2(floor(uv.x * 48.0), floor(uv.y * 420.0))) - 0.5) * 0.016;
  base += vec3(grain + brushStreak);

  // 5. Chamfered foil rim dispersion glow synced with tilt direction
  float edgeProx = smoothstep(0.36, 0.5, max(abs(p.x), abs(p.y)));
  vec2 normP = normalize(p + vec2(0.0001));
  float rimCatch = max(0.0, dot(normP, normalize(tilt + vec2(0.35, -0.35))));
  vec3 prism = mix(uFoil.rgb, uAccent.rgb, 0.5 + 0.5 * sin(uv.x * 4.0 + tilt.x * 3.0));
  base += prism * edgeProx * (0.10 + 0.24 * rimCatch) * intensity;

  // Satin matte darkening on back face so magnetic stripe & CVV pop cleanly
  if (isBack > 0.5) {
    base = mix(base, base * 0.84, 0.65);
  }

  fragColor = vec4(clamp(base, 0.0, 1.0), 1.0);
}
