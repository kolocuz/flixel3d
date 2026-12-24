package flixel3d.materials;

import haxe.exceptions.NotImplementedException;
import flixel3d.materials.Flx3DBaseMaterial;
import flixel3d.shading.FlxShader3D;
import flixel3d.system.Flx3DAssets.Flx3DTextureAsset;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLUniformLocation;
import lime.graphics.WebGLRenderContext;
import flixel.util.FlxColor;
import openfl.display.BitmapData;

/**
 * Flx3DStandardMaterial is the standard material.
 * Supports a base color and an optional albedo texture.
 */
@:access(flixel3d.Flx3DTexture)
class Flx3DStandardMaterial extends Flx3DBaseMaterial {
	private var __shader:FlxShader3D;
	private var __uColor:Null<GLUniformLocation> = null;
	private var __uColorCached:Bool = false;
	private var __maxTextureUnits:Int = -1;

	/**
	 * Base color multiplied with the albedo texture (or used as solid color when no texture is set).
	 */
	public var color:FlxColor = FlxColor.WHITE;

	/**
	 * Albedo texture list, index 0 is the main albedo map.
	 */
	public var textures:Array<Flx3DTexture>;

	public function new(color:FlxColor = 0xFFFFFFFF) {
		this.color = color;
		textures = [];
		__shader = FlxShader3D.defaultShader;
	}

	/**
	 * Sets (or clears, if null) the albedo texture.
	 */
	public function setAlbedoMap(?texture:Flx3DTextureAsset, ?key:String):Flx3DStandardMaterial {
		if (texture == null) {
			textures = [];
			return this;
		}
		var newTexture = getTexture(texture, key);
		if (textures.length > 0)
			textures[0] = newTexture;
		else
			textures.push(newTexture);
		return this;
	}

	private function getTexture(texture:Flx3DTextureAsset, ?key:String):Flx3DTexture {
		var newTexture:Flx3DTexture;
		if (Std.isOfType(texture, String)) {
			newTexture = Flx3DTexture.fromAssetKey(texture, key);
		} else if (Std.isOfType(texture, BitmapData)) {
			newTexture = Flx3DTexture.fromBitmapData(texture, key);
		} else {
			throw new NotImplementedException();
		}
		return newTexture;
	}

	private function applyGL(gl:WebGLRenderContext):GLProgram {
		var program:GLProgram = @:privateAccess __shader.__glProgram;
		gl.useProgram(program);

		if (__maxTextureUnits < 0)
			__maxTextureUnits = gl.getParameter(gl.MAX_COMBINED_TEXTURE_IMAGE_UNITS);

		if (textures.length != 0) {
			for (i in 0...textures.length) {
				if (i < __maxTextureUnits) {
					gl.activeTexture(gl.TEXTURE0 + i);
					gl.bindTexture(gl.TEXTURE_2D, textures[i].__glTexture);
				}
			}
		} else {
			gl.activeTexture(gl.TEXTURE0);
			gl.bindTexture(gl.TEXTURE_2D, Flx3DTexture.defaultTexture.__glTexture);
		}

		if (!__uColorCached) {
			__uColor = gl.getUniformLocation(program, "uColor");
			__uColorCached = true;
		}
		if (__uColor != null)
			gl.uniform4f(__uColor, color.redFloat, color.greenFloat, color.blueFloat, color.alphaFloat);

		return program;
	}
}
