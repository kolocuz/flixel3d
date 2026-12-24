package flixel3d.skeletal;

/**
 * Small column-major 4x4 matrix helpers used for glTF skinning.
 */
class SkeletalMath {
	public static function identity():Array<Float> {
		return [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];
	}

	public static function multiply(a:Array<Float>, b:Array<Float>):Array<Float> {
		var out = new Array<Float>();
		out.resize(16);
		for (col in 0...4) {
			for (row in 0...4) {
				var sum = 0.0;
				for (k in 0...4)
					sum += a[k * 4 + row] * b[col * 4 + k];
				out[col * 4 + row] = sum;
			}
		}
		return out;
	}

	public static function fromTRS(t:Array<Float>, r:Array<Float>, s:Array<Float>):Array<Float> {
		var x = r[0], y = r[1], z = r[2], w = r[3];
		var len = Math.sqrt(x * x + y * y + z * z + w * w);
		if (len > 0.000001) {
			x /= len;
			y /= len;
			z /= len;
			w /= len;
		} else {
			x = 0;
			y = 0;
			z = 0;
			w = 1;
		}
		var xx = x * x, yy = y * y, zz = z * z;
		var xy = x * y, xz = x * z, yz = y * z;
		var wx = w * x, wy = w * y, wz = w * z;
		var sx = s[0], sy = s[1], sz = s[2];
		return [
			(1 - 2 * (yy + zz)) * sx, 2 * (xy + wz) * sx, 2 * (xz - wy) * sx, 0,
			2 * (xy - wz) * sy, (1 - 2 * (xx + zz)) * sy, 2 * (yz + wx) * sy, 0,
			2 * (xz + wy) * sz, 2 * (yz - wx) * sz, (1 - 2 * (xx + yy)) * sz, 0,
			t[0], t[1], t[2], 1
		];
	}

	public static function transformPoint(m:Array<Float>, x:Float, y:Float, z:Float, out:Array<Float>):Void {
		out[0] = m[0] * x + m[4] * y + m[8] * z + m[12];
		out[1] = m[1] * x + m[5] * y + m[9] * z + m[13];
		out[2] = m[2] * x + m[6] * y + m[10] * z + m[14];
	}

	public static function transformDir(m:Array<Float>, x:Float, y:Float, z:Float, out:Array<Float>):Void {
		out[0] = m[0] * x + m[4] * y + m[8] * z;
		out[1] = m[1] * x + m[5] * y + m[9] * z;
		out[2] = m[2] * x + m[6] * y + m[10] * z;
	}

	public static function normalize(x:Float, y:Float, z:Float, out:Array<Float>):Void {
		var len = Math.sqrt(x * x + y * y + z * z);
		if (len > 0.000001) {
			out[0] = x / len;
			out[1] = y / len;
			out[2] = z / len;
		} else {
			out[0] = 0;
			out[1] = 1;
			out[2] = 0;
		}
	}
}
