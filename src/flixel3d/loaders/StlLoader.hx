package flixel3d.loaders;

import haxe.io.Bytes;
import flixel.util.typeLimit.OneOfTwo;
import flixel3d.Flx3DGeometry;
import flixel3d.Flx3DGeometry.VertexAttribute;

/**
 * Loads .stl files: binary and ASCII.
 * STL stores unindexed triangle soup with face normals, no UVs/colors.
 */
class StlLoader extends BaseLoader {
	public function new() {
		super("stl");
	}

	override public function load(input:OneOfTwo<String, Bytes>):Map<String, Flx3DGeometry> {
		meshes = new Map<String, Flx3DGeometry>();
		var bytes:Bytes = if (Std.isOfType(input, String))
			LoaderUtils.readBytes(cast input)
		else
			cast input;
		if (bytes == null)
			throw "STL data is null";

		if (isBinaryStl(bytes))
			parseBinary(bytes);
		else
			parseAscii(bytes);
		return meshes;
	}

	private static function readUInt32LE(bytes:Bytes, pos:Int):Int {
		return bytes.get(pos) | (bytes.get(pos + 1) << 8) | (bytes.get(pos + 2) << 16) | (bytes.get(pos + 3) << 24);
	}

	private static function readFloatLE(bytes:Bytes, pos:Int):Float {
		var bits = bytes.get(pos) | (bytes.get(pos + 1) << 8) | (bytes.get(pos + 2) << 16) | (bytes.get(pos + 3) << 24);
		return haxe.io.FPHelper.i32ToFloat(bits);
	}

	private static function isBinaryStl(bytes:Bytes):Bool {
		if (bytes.length < 84)
			return false;
		var triangles = readUInt32LE(bytes, 80);
		return triangles > 0 && 84 + triangles * 50 == bytes.length;
	}

	private function parseBinary(bytes:Bytes):Void {
		var triangleCount = readUInt32LE(bytes, 80);
		var pos = 84;
		var vertexArray:Array<Float> = [];
		var elementArray:Array<UInt> = [];
		var vertexIndex = 0;
		for (t in 0...triangleCount) {
			var nx = readFloatLE(bytes, pos);
			var ny = readFloatLE(bytes, pos + 4);
			var nz = readFloatLE(bytes, pos + 8);
			pos += 12;
			for (v in 0...3) {
				var x = readFloatLE(bytes, pos);
				var y = readFloatLE(bytes, pos + 4);
				var z = readFloatLE(bytes, pos + 8);
				pos += 12;
				vertexArray.push(x);
				vertexArray.push(y);
				vertexArray.push(z);
				vertexArray.push(1);
				vertexArray.push(1);
				vertexArray.push(1);
				vertexArray.push(nx);
				vertexArray.push(ny);
				vertexArray.push(nz);
				vertexArray.push(0);
				vertexArray.push(0);
				elementArray.push(vertexIndex++);
			}
			pos += 2; // attribute byte count
		}
		finish(vertexArray, elementArray);
	}

	private function parseAscii(bytes:Bytes):Void {
		var text = bytes.getString(0, bytes.length);
		var tokens = splitWhitespace(text);
		var vertexArray:Array<Float> = [];
		var elementArray:Array<UInt> = [];
		var vertexIndex = 0;
		var nx = 0.0;
		var ny = 0.0;
		var nz = 1.0;
		var i = 0;
		while (i < tokens.length) {
			var tok = tokens[i];
			if (tok == "facet") {
				if (i + 4 < tokens.length && tokens[i + 1] == "normal") {
					nx = Std.parseFloat(tokens[i + 2]);
					ny = Std.parseFloat(tokens[i + 3]);
					nz = Std.parseFloat(tokens[i + 4]);
					i += 5;
				} else {
					i++;
				}
			} else if (tok == "vertex") {
				if (i + 3 >= tokens.length)
					throw "Unexpected end of ASCII STL vertex";
				var x = Std.parseFloat(tokens[i + 1]);
				var y = Std.parseFloat(tokens[i + 2]);
				var z = Std.parseFloat(tokens[i + 3]);
				vertexArray.push(x);
				vertexArray.push(y);
				vertexArray.push(z);
				vertexArray.push(1);
				vertexArray.push(1);
				vertexArray.push(1);
				vertexArray.push(nx);
				vertexArray.push(ny);
				vertexArray.push(nz);
				vertexArray.push(0);
				vertexArray.push(0);
				elementArray.push(vertexIndex++);
				i += 4;
			} else {
				i++;
			}
		}
		finish(vertexArray, elementArray);
	}

	private function finish(vertexArray:Array<Float>, elementArray:Array<UInt>):Void {
		if (vertexArray.length == 0 || elementArray.length == 0)
			throw "STL contains no triangles";
		// Drop incomplete trailing vertices, if any.
		while (elementArray.length % 3 != 0)
			elementArray.pop();
		if (elementArray.length == 0)
			throw "STL contains no complete triangles";
		var attributes:Array<VertexAttribute> = [
			{name: "vPosition", count: 3},
			{name: "vColor", count: 3},
			{name: "vNormal", count: 3},
			{name: "vTexCoord", count: 2}
		];
		meshes.set("stl", Flx3DGeometry.fromArray(vertexArray, elementArray, attributes));
	}

	private static function splitWhitespace(line:String):Array<String> {
		var trimmed = StringTools.trim(line);
		var result:Array<String> = [];
		var len = trimmed.length;
		if (len == 0)
			return result;
		var start = 0;
		for (i in 0...len) {
			var c = trimmed.charCodeAt(i);
			if (c == 32 || c == 9 || c == 10 || c == 13) {
				if (i > start)
					result.push(trimmed.substring(start, i));
				start = i + 1;
			}
		}
		if (start < len)
			result.push(trimmed.substring(start, len));
		return result;
	}
}
