package flixel3d;

import openfl.display.Bitmap;
import openfl.display.BitmapData;
import flixel.FlxSprite;
import flixel.FlxCamera;
import flixel.FlxG;
import openfl.filters.ShaderFilter;
import lime.utils.Float32Array;
import openfl.display.Sprite;
import flixel3d.render.Flx3DRenderBuffer;

/**
 * 3D camera camera controls for a view.
 * Generally does not need to be instantiated manually, as it is automatically added to each view, which only supports a single camera at a time.
 */
class Flx3DCamera extends Flx3DObject {
	/**
	 * The field of view of the camera lens.
	 */
	public var fov:Float;

	/**
	 * Near clipping plane distance.
	 */
	public var near:Float = 0.1;

	/**
	 * Far clipping plane distance.
	 */
	public var far:Float = 100;

	/**
	 * @param   fov		The field of view of the camera, in degrees.
	 */
	public function new(fov:Float = 70) {
		super();
		this.fov = fov;
		this._ignorePosition = true;
	}
}
