package flixel3d;

import lime.graphics.PixelFormat;
import openfl.display.BitmapData;
import lime.graphics.opengl.GLTexture;
import lime.graphics.Image;
import openfl.Assets;
import flixel.util.FlxDestroyUtil.IFlxDestroyable;
import flixel3d.internal.Flx3DContext;

@:deprecated("May be replaced in the future")
class Flx3DTexture implements IFlxDestroyable {
	private static var cache:Map<String, Flx3DTexture> = new Map<String, Flx3DTexture>();

	private static var _defaultTexture:Flx3DTexture = null;
	public static var defaultTexture(get, never):Flx3DTexture;

	@:dox(hide) public static function get_defaultTexture() {
		if (_defaultTexture == null)
			_defaultTexture = Flx3DTexture.fromBitmapData(new BitmapData(1, 1, false, 0xFFFFFFFF));
		return _defaultTexture;
	}

	private function new() {}

	private var __glTexture:GLTexture;
	private var __cacheKey:String = null;
	private var __destroyed:Bool = false;

	public static function fromFile(file:String, ?key:String) {
		if (key == null)
			key = file;
		if (cache.exists(key))
			return cache.get(key);
		return fromImage(Image.fromFile(file), key);
	}

	public static function fromBitmapData(data:BitmapData, ?key:String) {
		if (key != null && cache.exists(key))
			return cache.get(key);
		return fromImage(Image.fromBitmapData(data), key);
	}

	public static function fromAssetKey(asset:String, ?key:String) {
		if (key == null)
			key = asset;
		if (cache.exists(key))
			return cache.get(key);
		return fromBitmapData(Assets.getBitmapData(asset), key);
	}

	public static function fromImage(image:Image, ?key:String) {
		if (key != null && cache.exists(key))
			return cache.get(key);
		if (image == null)
			return null;

		var tex = new Flx3DTexture();
		tex.__cacheKey = key;
		image.format = PixelFormat.RGBA32;

		var gl = Flx3DContext.gl;
		tex.__glTexture = gl.createTexture();
		gl.bindTexture(gl.TEXTURE_2D, tex.__glTexture);
		gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, image.width, image.height, 0, gl.RGBA, gl.UNSIGNED_BYTE, image.data);
		gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
		gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
		var potWidth = image.width > 0 && (image.width & (image.width - 1)) == 0;
		var potHeight = image.height > 0 && (image.height & (image.height - 1)) == 0;
		if (potWidth && potHeight) {
			gl.generateMipmap(gl.TEXTURE_2D);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
		} else {
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
		}
		gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);

		if (key != null)
			cache.set(key, tex);

		return tex;
	}

	public function destroy() {
		if (__destroyed)
			return;
		__destroyed = true;

		if (__cacheKey != null && cache.exists(__cacheKey) && cache.get(__cacheKey) == this)
			cache.remove(__cacheKey);

		var gl = Flx3DContext.gl;
		if (gl != null && __glTexture != null)
			gl.deleteTexture(__glTexture);
		__glTexture = null;
	}
}
