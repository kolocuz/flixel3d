package flixel3d.materials;

import haxe.exceptions.NotImplementedException;
import flixel3d.materials.Flx3DBaseMaterial;
import flixel3d.shading.FlxShader3D;
import flixel3d.system.Flx3DAssets.Flx3DTextureAsset;
import flixel3d.math.Flx3DPoint;
import flixel3d.math.Flx3DMath;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLUniformLocation;
import lime.graphics.WebGLRenderContext;
import flixel.util.FlxColor;
import flixel.graphics.FlxGraphic;
import openfl.display.BitmapData;

/**
 * Flx3DStandardMaterial is the standard material.
 * Supports a base color, an optional albedo texture and directional lighting.
 */
@:access(flixel3d.Flx3DTexture)
class Flx3DStandardMaterial extends Flx3DBaseMaterial {
	private var __shader:FlxShader3D;
	private var __uColor:Null<GLUniformLocation> = null;
	private var __uUseLighting:Null<GLUniformLocation> = null;
	private var __uAmbient:Null<GLUniformLocation> = null;
	private var __uLightDirection:Null<GLUniformLocation> = null;
	private var __uColorCached:Bool = false;
	private var __maxTextureUnits:Int = -1;

	/**
	 * Base color multiplied with the albedo texture (or used as solid color when no texture is set).
	 */
	public var color:FlxColor = FlxColor.WHITE;

	/**
	 * Whether directional lighting is applied to the model normals.
	 */
	public var useLighting:Bool = true;

	/**
	 * Ambient intensity used when lighting is enabled (0 = black shadows, 1 = fully unlit).
	 */
	public var ambient:Float = 0.35;

	/**
	 * Direction the light travels in world space.
	 */
	public var lightDirection:Flx3DPoint = new Flx3DPoint(-0.3, -0.7, -0.6);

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
		} else if (Std.isOfType(texture, Flx3DTexture)) {
			newTexture = cast texture;
		} else if (Std.isOfType(texture, FlxGraphic)) {
			newTexture = Flx3DTexture.fromBitmapData(cast(texture, FlxGraphic).bitmap, key);
		} else {
			throw new NotImplementedException("Unsupported texture asset type.");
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
			__uAmbient = gl.getUniformLocation(program, "uAmbient");
			__uLightDirection = gl.getUniformLocation(program, "uLightDirection");
			__uColorCached = true;
		}
		if (__uColor != null)
			gl.uniform4f(__uColor, color.redFloat, color.greenFloat, color.blueFloat, color.alphaFloat);
		if (__uUseLighting != null)
			gl.uniform1f(__uUseLighting, useLighting ? 1 : 0);
		if (__uAmbient != null)
			gl.uniform1f(__uAmbient, Math.max(0, Math.min(1, ambient)));

		if (__uLightDirection != null) {
			var dir = lightDirection;
			var len = dir != null ? dir.length() : 0;
			if (dir == null || len < 0.000001) {
				gl.uniform3f(__uLightDirection, 0, 0, -1);
			} else {
				var inv = 1 / len;
				gl.uniform3f(__uLightDirection, dir.x * inv, dir.y * inv, dir.z * inv);
			}
		}

		return program;
	}
}
