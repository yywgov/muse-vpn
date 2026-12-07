// 穿云 1.22.0 玻璃：边缘折射 + 色散 + 高光（BackdropFilter 的 ImageFilter.shader，只在 Impeller 上用）。
// 思路参考公开的液态玻璃做法（圆角矩形 SDF、边缘一圈向内取样、四分之一圆位移曲线），实现为穿云自写。
// 输入是 blur 之后的背景；位置按设备像素给出。Part of 穿云 (GPLv3).
#include <flutter/runtime_effect.glsl>

precision mediump float;

uniform vec2 uSize;       // 引擎填：输入纹理大小（设备像素）
uniform vec4 uRect;       // 玻璃在屏幕上的位置 x, y, w, h（设备像素）
uniform float uRadius;    // 圆角半径（设备像素）
uniform float uEdge;      // 折射边缘宽度（设备像素）
uniform float uRefract;   // 最外一圈向内取样的距离（设备像素）
uniform float uDispersion; // 色散强度 0..1
uniform float uHighlight;  // 静态边缘高光 0..1
uniform vec4 uLight;      // 事件高光：x, y（玻璃内设备像素）, 强度 0..1, 半径
uniform vec4 uTint;       // 着色：rgb（非预乘）+ 不透明度
uniform float uDark;      // 1 = 深色

uniform sampler2D uTexture;

out vec4 fragColor;

vec4 backdrop(vec2 px) {
  vec2 uv = clamp(px / uSize, vec2(0.0), vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTexture, uv);
}

float sdRoundBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  // 引擎可能只给裁剪后的区域，也可能给整屏：大小与玻璃一致时按裁剪区处理
  bool cropped = abs(uSize.x - uRect.z) < 4.0 && abs(uSize.y - uRect.w) < 4.0;
  vec2 origin = cropped ? vec2(0.0) : uRect.xy;
  vec2 hs = uRect.zw * 0.5;
  vec2 local = px - origin - hs;
  float r = min(uRadius, min(hs.x, hs.y));
  float d = sdRoundBox(local, hs, r);
  float depth = -d;

  // SDF 梯度 = 向外法线
  float e = 1.0;
  vec2 n = vec2(
    sdRoundBox(local + vec2(e, 0.0), hs, r) - sdRoundBox(local - vec2(e, 0.0), hs, r),
    sdRoundBox(local + vec2(0.0, e), hs, r) - sdRoundBox(local - vec2(0.0, e), hs, r));
  float nl = length(n);
  n = nl > 0.0001 ? n / nl : vec2(0.0, -1.0);

  float edge = max(uEdge, 1.0);
  float t = clamp(1.0 - depth / edge, 0.0, 1.0); // 边上 1，进到 edge 深处 0
  float disp = uRefract * (1.0 - sqrt(max(1.0 - t * t, 0.0)));
  vec2 dir = -n * disp;

  vec4 c;
  if (uDispersion > 0.001 && disp > 0.01) {
    float k = uDispersion * 0.35;
    c.r = backdrop(px + dir * (1.0 + k)).r;
    vec4 g = backdrop(px + dir);
    c.g = g.g;
    c.a = g.a;
    c.b = backdrop(px + dir * (1.0 - k)).b;
  } else {
    c = backdrop(px + dir);
  }

  // 着色底（保证字的对比度）
  vec3 rgb = mix(c.rgb, uTint.rgb * c.a, uTint.a);

  // 静态边缘高光：左上亮、右下暗一点，只在最外 1/3 边缘
  float rim = smoothstep(0.66, 1.0, t) * step(depth, edge);
  float facing = dot(n, normalize(vec2(-0.6, -0.8)));
  float hi = uHighlight * rim * max(facing, 0.0);
  float lo = uHighlight * rim * max(-facing, 0.0) * 0.35;
  // 事件高光：按下 / 拖动的位置附近，只在边缘
  vec2 lp = uLight.xy - hs;
  float ld = length(local - lp);
  float ev = uLight.z * exp(-(ld * ld) / max(uLight.w * uLight.w, 1.0)) * smoothstep(0.0, 1.0, t);
  vec3 white = vec3(c.a);
  rgb = mix(rgb, white, clamp(hi * (uDark > 0.5 ? 0.35 : 0.55) + ev * 0.45, 0.0, 1.0));
  rgb *= 1.0 - lo * (uDark > 0.5 ? 0.25 : 0.12);

  fragColor = vec4(rgb, c.a);
}
