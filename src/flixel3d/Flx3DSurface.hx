package flixel3d;

import flixel.FlxSprite;

/**
 * A lightweight collection of FlxSprites that is meant to be placed on a 2D surface/plane.
 * The collection works like a simplified FlxGroup.
 */
class Flx3DSurface {
	public var members:Array<FlxSprite>;

	public function new() {
		members = [];
	}

	public function add(sprite:FlxSprite) {
		if (sprite == null)
			return;
		members.push(sprite);
	}

	public function remove(sprite:FlxSprite) {
		if (sprite == null)
			return;
		members.remove(sprite);
	}

	public function clear() {
		members = [];
	}

	public function update(elapsed:Float) {
		for (member in members) {
			if (member != null && member.exists && member.active)
				member.update(elapsed);
		}
	}

	public function destroy() {
		for (member in members) {
			if (member != null)
				member.destroy();
		}
		members = [];
	}
}
