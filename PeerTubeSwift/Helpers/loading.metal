//
//  loading.metal
//  PeerTubeSwift
//
//  Created by Eric Wätke on 14.12.26.
//

#include <metal_stdlib>
using namespace metal;

static float skeletonShineHash(float2 cell) {
  return fract(sin(dot(cell, float2(12.9898, 78.233))) * 43758.5453);
}

[[ stitchable ]] half4 skeletonShine(
  float2 position,
  half4 color,
  float progress,
  float2 size
) {
  if (size.x <= 0.0 || size.y <= 0.0 || color.a <= 0.0) {
    return color;
  }

  const float angle = -0.349; // ~20 degrees
  const float cosAngle = cos(angle);
  const float sinAngle = sin(angle);
  float2 centered = position - size * 0.5;
  float2 rotated = float2(
    cosAngle * centered.x - sinAngle * centered.y,
    sinAngle * centered.x + cosAngle * centered.y
  );

  float extent = abs(size.x * cosAngle) + abs(size.y * sinAngle);
  float u = rotated.x / extent + 0.5;

  const float halfWidth = 0.25;
  float center = mix(-halfWidth, 1.0 + halfWidth, fract(progress));
  float distanceFromCenter = abs(u - center) / halfWidth; // 0 centre point, 1 edges
  float shineMask = 1.0 - smoothstep(0.0, 1.0, distanceFromCenter);

  const float grainScale = 0.25;
  float2 cell = floor(position / grainScale);
  float grain = skeletonShineHash(cell);

  float luminance = dot(color.rgb, half3(0.2126, 0.7152, 0.0722));
  half3 target = luminance > 0.5 ? half3(0.0) : half3(1.0);

  half3 grained = mix(color.rgb, target, half(grain * 0.05));

  float reveal = mix(0.40, 1.0, grain);
  float amount = shineMask * reveal;

  const float strength = 0.20;
  half3 result = mix(grained, target, half(amount * strength));

  return half4(result, color.a);
}
