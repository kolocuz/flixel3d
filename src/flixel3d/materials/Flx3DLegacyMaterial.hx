package flixel3d.materials;

import flixel3d.materials.Flx3DBaseMaterial;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLUniformLocation;
import lime.graphics.WebGLRenderContext;
import flixel3d.shading.FlxShader3D;
import flixel.util.FlxColor;
import flixel3d.system.Flx3DAssets.Flx3DTextureAsset;
import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;
import haxe.exceptions.NotImplementedException;

/**
 * A temporary implementation of the deprecated FlxMaterial class in the new material system.
 * Kept for backwards compatibility; new code should use Flx3DStandardMaterial or Flx3DShadelessColorMaterial.
 */
@:deprecated("Use Flx3DStandardMaterial or Flx3DShadelessColorMaterial instead.")
class Flx3DLegacyMaterial extends Flx3DBaseMaterial {
	private var __shader:FlxShader3D;
	private var __uColor:Null<GLUniformLocation> = null;
	private var __uUseLighting:Null<GLUniformLocation> = null;
	private var __uColorCached:Bool = false;
	private var __maxTextureUnits:Int = -1;

	public var color:FlxColor = FlxColor.WHITE;

	public var textures:Array<Flx3DTexture>;

	private function applyGL(gl:WebGLRenderContext):GLProgram @:privateAccess {
		var program:GLProgram = __shader.__glProgram;
		gl.useProgram(program);

		if (__maxTextureUnits < 0)
			__maxTextureUnits = gl.getParameter(gl.MAX_COMBINED_TEXTURE_IMAGE_UNITS);

		// Shader
		if (textures.length != 0) {
			for (i in 0...textures.length) {
				var tex = textures[i];
				if (tex == null)
					tex = Flx3DTexture.defaultTexture;
				if (i < __maxTextureUnits) {
					gl.activeTexture(gl.TEXTURE0 + i);
					gl.bindTexture(gl.TEXTURE_2D, tex.__glTexture);
				}
			}
		} else {
			gl.activeTexture(gl.TEXTURE0);
			gl.bindTexture(gl.TEXTURE_2D, Flx3DTexture.defaultTexture.__glTexture);
		}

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

	/**
	 * A helper for setting the main texture.
	 */
	public function setTexture(texture:Flx3DTextureAsset, ?key:String):Flx3DLegacyMaterial {
		var newTexture:Flx3DTexture = getTexture(texture, key);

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
		} else if (Std.isOfType(texture, Flx3DTexture)) {
			newTexture = cast texture;
		} else if (Std.isOfType(texture, FlxGraphic)) {
			newTexture = Flx3DTexture.fromBitmapData(cast(texture, FlxGraphic).bitmap, key);
		} else {
			throw new NotImplementedException("Unsupported texture asset type.");
		}
		return newTexture;
	}

	public function addTexture(texture:Flx3DTextureAsset, ?key:String):Flx3DLegacyMaterial {
		var newTexture:Flx3DTexture = getTexture(texture, key);
		textures.push(newTexture);
		return this;
	}

	public function insertTexture(index:UInt, texture:Flx3DTextureAsset, ?key:String):Flx3DLegacyMaterial {
		var newTexture:Flx3DTexture = getTexture(texture, key);
		textures.insert(index, newTexture);
		return this;
	}

	public function new() {
		textures = [];
		__shader = FlxShader3D.defaultShader;
	}
}
