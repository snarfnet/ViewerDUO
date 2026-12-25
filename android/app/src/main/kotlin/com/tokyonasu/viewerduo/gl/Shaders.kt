package com.tokyonasu.viewerduo.gl

/**
 * The paper, as the graphics chip is told to draw it. These are the iPhone app's Shaders.metal in another language,
 * statement for statement: the curl, the light on it and its shadow must look the same on both. One thing is found
 * out differently: which side of a sheet is seen (see the page's fragment shader).
 */
object Shaders {
    const val PAGE_VERTEX = """#version 300 es
precision highp float;
layout(location = 0) in vec2 aUV;
uniform vec4 uViewTransform;   // ndc = book * xy + zw
uniform vec2 uQuadSize;        // points
uniform vec2 uQuadOffset;      // where the sheet begins in leaf-local space
uniform vec2 uAxisPoint;       // a point on the axis of the roll
uniform vec2 uAxisNormal;      // unit normal towards the free edge
uniform float uRadius;
uniform float uFlipX;          // +1 or -1: mirrors the whole book
uniform float uMode;           // 0 a flat sheet, 1 the leaf that turns
uniform float uZBase;
out vec2 vUV;
out vec3 vNormal;
out vec2 vLocal;
out float vAngle;
const float PI = 3.14159265358979;
void main() {
    vec2 p = aUV * uQuadSize + uQuadOffset;
    vec2 local = p;
    float z = 0.0;
    vec3 nrm = vec3(0.0, 0.0, 1.0);
    float angle = 0.0;
    if (uMode > 0.5) {
        float d = dot(p - uAxisPoint, uAxisNormal);
        float r = max(uRadius, 0.05);
        if (d > 0.0) {
            if (d < PI * r) {
                angle = d / r;
                p = p - uAxisNormal * d + uAxisNormal * (r * sin(angle));
                z = r * (1.0 - cos(angle));
                nrm = vec3(-uAxisNormal * sin(angle), cos(angle));
            } else {
                angle = PI;
                p = p - uAxisNormal * d - uAxisNormal * (d - PI * r);
                z = 2.0 * r;
                nrm = vec3(0.0, 0.0, -1.0);
            }
        }
    }
    vec2 book = vec2(p.x * uFlipX, p.y);
    vec2 ndc = book * uViewTransform.xy + uViewTransform.zw;
    float depth = 0.5 - (z + uZBase) * 0.002;
    gl_Position = vec4(ndc, depth * 2.0 - 1.0, 1.0);
    vUV = aUV;
    vNormal = nrm;
    vLocal = local;
    vAngle = angle;
}
"""

    const val PAGE_FRAGMENT = """#version 300 es
precision highp float;
uniform sampler2D uFront;
uniform sampler2D uBack;
uniform vec4 uPaperTint;
uniform vec2 uQuadSize;
uniform vec2 uAxisPoint;
uniform vec2 uAxisNormal;
uniform float uRadius;
uniform float uFlipX;
uniform float uMode;
uniform float uBackMode;       // 0 the back's own page, 1 the front shining through, 2 plain paper
uniform float uShadow;         // how dark the turning leaf's shadow falls on this sheet
uniform float uTint;
uniform float uSpineSide;      // 0 none, 1 the spine at u = 0, 2 at u = 1
in vec2 vUV;
in vec3 vNormal;
in vec2 vLocal;
in float vAngle;
out vec4 fragColor;
void main() {
    // Which side of the paper is seen: told from the way the sheet itself leans, not asked of the chip. Looked at
    // straight from above, the printed side shows exactly where it leans towards the reader. (The iPhone asks its
    // chip; chips of Android answer that question differently from one another.)
    bool isFront = vNormal.z > 0.0;
    float uF = (uFlipX < 0.0) ? (1.0 - vUV.x) : vUV.x;
    vec2 tf = vec2(uF, vUV.y);
    vec3 n = normalize(vNormal);
    // Both pictures are looked up before anything is decided: how sharp a lookup is must not depend on a branch.
    vec4 front = texture(uFront, tf);
    vec4 back = texture(uBack, vec2(1.0 - uF, vUV.y));
    vec4 color;
    bool showingBack = (uMode > 0.5) && !isFront;
    if (showingBack) {
        n = -n;
        if (uBackMode < 0.5) {
            color = back;
        } else if (uBackMode < 1.5) {
            color = mix(uPaperTint, front, 0.10);
        } else {
            color = uPaperTint;
        }
    } else {
        color = front;
    }
    vec3 L = normalize(vec3(-0.38, -0.42, 0.82));
    float diff = dot(n, L);
    float light = 1.0 + 0.62 * (diff - L.z);
    vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
    float sheen = (vAngle > 0.01) ? pow(max(dot(n, H), 0.0), 48.0) * 0.09 : 0.0;
    float shade = 1.0;
    if (uSpineSide > 0.5) {
        float sd = (uSpineSide > 1.5) ? (1.0 - vUV.x) : vUV.x;
        shade *= 1.0 - 0.13 * (1.0 - smoothstep(0.0, 0.11, sd));
    }
    float ex = min(vUV.x, 1.0 - vUV.x) * uQuadSize.x;
    float ey = min(vUV.y, 1.0 - vUV.y) * uQuadSize.y;
    float edge = min(ex, ey);
    shade *= 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.9, edge));
    if (uShadow > 0.0) {
        float d = dot(vLocal - uAxisPoint, uAxisNormal);
        float ahead = d - uRadius;
        float w = uRadius * 1.8 + 16.0;
        float s = (d > 0.0) ? (1.0 - smoothstep(0.0, w, ahead)) : 0.0;
        shade *= 1.0 - uShadow * s;
    }
    vec3 rgb = color.rgb * light * shade * uTint + sheen;
    fragColor = vec4(rgb, 1.0);
}
"""

    /** A picture laid flat on the screen: the desk, the hand and its shadow. Colours are already multiplied by their alpha. */
    const val SPRITE_VERTEX = """#version 300 es
precision highp float;
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aTex;
uniform vec4 uViewTransform;
out vec2 vTex;
void main() {
    vTex = aTex;
    gl_Position = vec4(aPos * uViewTransform.xy + uViewTransform.zw, 0.0, 1.0);
}
"""

    const val SPRITE_FRAGMENT = """#version 300 es
precision mediump float;
uniform sampler2D uTex;
uniform float uAlpha;
uniform float uDim;            // the veil over a hand that reads by night
in vec2 vTex;
out vec4 fragColor;
void main() {
    vec4 c = texture(uTex, vTex);
    c.rgb = mix(c.rgb, vec3(0.04, 0.03, 0.06) * c.a, uDim);
    fragColor = c * uAlpha;
}
"""
}
