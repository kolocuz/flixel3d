package flixel3d.shading;

import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLProgram;
import openfl.Lib;
import flixel3d.internal.Flx3DContext;
import flixel3d.skeletal.SkinningSupport;

@:deprecated("FlxShader3D will be reworked at a later stage.")
@:access(openfl.display3D.Context3D)
@:allow(flixel3d.render.ViewBitmap)
class FlxShader3D {
	var __glProgram:GLProgram;
	var uniforms:Map<String, Dynamic>;

	public static final DEFAULT_FRAGMENT = "
		#ifdef GL_ES
		precision highp float;
		#endif

		varying vec2 fTexCoord;
		varying vec3 fColor;
		varying vec3 fNormal;

		uniform sampler2D bitmap;
		uniform vec4 uModelColor;
		uniform vec4 uColor;
		uniform vec3 uLightDirection;
		uniform float uAmbient;
		uniform float uUseLighting;

		uniform float iTime;
		uniform float light;
		void main()
		{
			float lighting = 1.0;
			if (uUseLighting > 0.5) {
				vec3 n = normalize(fNormal);
				vec3 l = normalize(-uLightDirection);
				float ndl = max(dot(n, l), 0.0);
				lighting = clamp(uAmbient + (1.0 - uAmbient) * ndl, 0.0, 1.0);
			}
			vec3 litColor = vec4(fColor, 1.).rgb;
			gl_FragColor = texture2D(bitmap, fTexCoord) * uColor * uModelColor * vec4(litColor * lighting, 1.);
		}

	";

	public static final DEFAULT_VERTEX = "
		#ifdef GL_ES
		precision highp float;
		#endif

		#define PI 3.14159265

		attribute vec3 vPosition;
		attribute vec3 vColor;
		attribute vec3 vNormal;
		attribute vec2 vTexCoord;
		attribute vec4 vJoints;
		attribute vec4 vWeights;

		uniform float uUseSkinning;
		uniform int uBoneCount;
		#ifndef MAX_BONES
		#define MAX_BONES 1
		#endif
		uniform mat4 uBoneMatrices[MAX_BONES];

		uniform vec3 uCameraPosition;
		uniform mat4 uViewTransform;
		uniform mat4 uModelTransform;
		uniform mat4 uPerspectiveTransform;
		uniform vec2 uViewSize;

		varying vec3 fColor;
		varying vec2 fTexCoord;
		varying vec3 fNormal;

		uniform float uTime;
		uniform float uFov;
		uniform float uNear;
		uniform float uFar;

		void main()
		{
			float aspect = uViewSize.x / uViewSize.y;
			float f = 1. / tan(uFov / 2.);
			mat4 projection;
			projection[0] = vec4(f / aspect, 0., 0., 0.);
			projection[1] = vec4(0.,         f,  0., 0.);
			projection[2] = vec4(0., 0., -((uFar+uNear)/(uFar-uNear)), -((2.*uFar*uNear)/(uFar-uNear)));
			projection[3] = vec4(0., 0., -1., 0.);

			mat4 model = uModelTransform;
			mat4 view = uViewTransform;

			vec3 gltfPos = vPosition * vec3(1., -1., 1.);
			vec3 gltfNormal = vNormal * vec3(1., -1., 1.);
			vec3 outPos = gltfPos;
			vec3 outNormal = vNormal;
			if (uUseSkinning > 0.5) {
				vec4 skinned = vec4(0.);
				vec3 skinnedNormal = vec3(0.);
				for (int i = 0; i < 4; i++) {
					float w = vWeights[i];
					if (w > 0.0) {
						int joint = int(vJoints[i] + 0.5);
						if (joint >= 0 && joint < uBoneCount && joint < MAX_BONES) {
							mat4 bone = uBoneMatrices[joint];
							skinned += (bone * vec4(gltfPos, 1.)) * w;
							skinnedNormal += (mat3(bone) * gltfNormal) * w;
						}
					}
				}
				if (skinned.w != 0.0)
					outPos = skinned.xyz / skinned.w;
				float nlen = length(skinnedNormal);
				if (nlen > 0.000001)
					outNormal = vec3(skinnedNormal.x, -skinnedNormal.y, skinnedNormal.z) / nlen;
			}

			fColor = vColor;
			fTexCoord = vTexCoord;
			fNormal = outNormal * mat3(model);
			vec4 pos = (vec4(outPos, 1.) * model + vec4(uCameraPosition, 0.)) * view * projection;

			gl_Position = pos;
		}
	";

	private static var _defaultShader:FlxShader3D;
	public static var defaultShader(get, null):FlxShader3D;

	@:dox(hide) public static function get_defaultShader() {
		if (_defaultShader != null)
			return _defaultShader;
		_defaultShader = new FlxShader3D(DEFAULT_FRAGMENT, DEFAULT_VERTEX);
		return _defaultShader;
	}

	public function new(fragmentSource:String, vertexSource:String) {
		uniforms = new Map<String, Dynamic>();
		var gl = Flx3DContext.context3D.gl;
		if (vertexSource == DEFAULT_VERTEX) {
			var maxBones = SkinningSupport.getMaxGPUBones(gl);
			if (maxBones < 1)
				maxBones = 1;
			vertexSource = "#define MAX_BONES " + maxBones + "\n" + vertexSource;
		}
		__glProgram = GLProgram.fromSources(gl, vertexSource, fragmentSource);
	}
}
