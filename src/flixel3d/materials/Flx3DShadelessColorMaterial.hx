package flixel3d.materials;

import haxe.exceptions.NotImplementedException;
import flixel3d.shading.FlxShader3D;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLUniformLocation;
import lime.graphics.WebGLRenderContext;
import flixel.util.FlxColor;

/**
 * A color material unaffected by shading and lighting.
 */
class Flx3DShadelessColorMaterial extends Flx3DBaseMaterial {
	var __shader:FlxShader3D;
	private var __uColor:Null<GLUniformLocation> = null;
	private var __uUseLighting:Null<GLUniformLocation> = null;
	private var __uColorCached:Bool = false;

	/**
	 * The color of the material.
	 */
	public var color:FlxColor;

	/**
	 * @param color	The initial color of the material.
	 */
	public function new(color:FlxColor = 0xFFFFFFFF) {
		this.color = color;
		__shader = FlxShader3D.defaultShader;
	}

	private function applyGL(gl:WebGLRenderContext):GLProgram {
		var program:GLProgram = @:privateAccess __shader.__glProgram;
		gl.useProgram(program);

		gl.activeTexture(gl.TEXTURE0);
		gl.bindTexture(gl.TEXTURE_2D, @:privateAccess Flx3DTexture.defaultTexture.__glTexture);

		if (!__uColorCached) {
			__uColor = gl.getUniformLocation(program, "uColor");
			__uUseLighting = gl.getUniformLocation(program, "uUseLighting");
			__uColorCached = true;
		}
		if (__uColor != null)
			gl.uniform4f(__uColor, color.redFloat, color.greenFloat, color.blueFloat, color.alphaFloat);
		if (__uUseLighting != null)
			gl.uniform1f(__uUseLighting, 0);

		return program;
	}
}
