//
//  ButtonTexture.metal
//  PeerTubeSwift
//
//  Created by Eric Wätke on 11.12.26.
//

#include <metal_stdlib>
using namespace metal;


[[ stitchable ]] half4 grain(float2 position, half4 color) {
  float pixelSize = 0.25;
  float2 cellID = floor(position / pixelSize);

  float randomValue = fract(sin(dot(cellID, float2(12.9898, 78.233))) * 43758.5453);
  float opacity = 0.05;
  
  half3 rgb = mix(color.rgb, half3(0.0), randomValue * opacity);
  return half4(rgb, color.a);
}
