#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uBrightness;
uniform float uContrast;
uniform float uExposure;
uniform float uSharpness;
uniform sampler2D uTexture;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 center = texture(uTexture, uv);
  vec2 texel = 1.0 / uSize;

  vec3 n = texture(uTexture, uv + vec2(0.0, -texel.y)).rgb;
  vec3 s = texture(uTexture, uv + vec2(0.0, texel.y)).rgb;
  vec3 e = texture(uTexture, uv + vec2(texel.x, 0.0)).rgb;
  vec3 w = texture(uTexture, uv + vec2(-texel.x, 0.0)).rgb;
  vec3 blur = (n + s + e + w) * 0.25;

  vec3 c = center.rgb;
  c = c + (c - blur) * (uSharpness * 1.4);
  c = c * pow(2.0, uExposure);
  c = c + vec3(uBrightness * 0.35);
  c = (c - 0.5) * (1.0 + uContrast) + 0.5;

  fragColor = vec4(clamp(c, 0.0, 1.0), center.a);
}
