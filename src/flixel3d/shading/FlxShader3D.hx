package flixel3d.shading;

import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLProgram;
import openfl.Lib;
import flixel3d.internal.Flx3DContext;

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

		uniform sampler2D bitmap;
		uniform vec4 uModelColor;
		uniform vec4 uColor;

		float near = 07.;
		float far = 8.;

		/*float LinearizeDepth(float depth) 
		{
			float z = depth * 2.0 - 1.0; // back to NDC 
			return (2.0 * near * far) / (far + near - z * (far - near));	
		}*/

		uniform float iTime;
		uniform float light;
		void main()
		{
			//float depth = LinearizeDepth(gl_FragCoord.z) / far; // divide by far for demonstration
			//float depth = (gl_FragCoord.z + 5.0) * 0.01; //0.01;
			//FragColor = vec4(vec3(depth), 1.0);
			//fragColor = vec4(texture(bitmap, fTexCoord).rgb * depth, 1.0); //vec4(fColor * gl_FragCoord.z, 1.0); //0.5 * (1. + sin(iTime))
			gl_FragColor = texture2D(bitmap, fTexCoord) * uColor * uModelColor * vec4(fColor, 1.);
		}

	";

	public static final DEFAULT_VERTEX = "
		#ifdef GL_ES
		precision highp float;
		#endif

		#define PI 3.14159265

		attribute vec3 vPosition;
		attribute vec3 vColor;
		//attribute vec3 vNormal;
		attribute vec2 vTexCoord;

		uniform vec3 uCameraPosition;
		uniform mat4 uViewTransform;
		uniform mat4 uModelTransform;
		uniform mat4 uPerspectiveTransform;
		uniform vec2 uViewSize;

		varying vec3 fColor;
		varying vec2 fTexCoord;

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

			fColor = vColor;
			fTexCoord = vTexCoord;
			vec4 pos = (vec4(vPosition * vec3(1, -1, 1), 1.) * model + vec4(uCameraPosition, 0.)) * view * projection;
			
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
		__glProgram = GLProgram.fromSources(gl, vertexSource, fragmentSource);
	}
}
