package flixel3d.loaders;

import haxe.io.Eof;
import flixel.util.typeLimit.OneOfTwo;
import flixel3d.Flx3DGeometry;
import flixel3d.Flx3DGeometry.VertexAttribute;

/**
 * Loads .obj files
 *
 * Spec: https://www.martinreddy.net/gfx/3d/OBJ.spec
 * Spec: https://www.fileformat.info/format/material/
 */
class ObjLoader extends BaseLoader {
	private static inline var FLOATS_PER_VERTEX = 11; // position(3), color(3), normal(3), texCoord(2)

	private var currentName:String = "default";

	public function new() {
		super("obj");
	}

	private static function splitWhitespace(line:String):Array<String> {
		var trimmed = StringTools.trim(line);
		var result:Array<String> = [];
		if (trimmed.length == 0)
			return result;
		var start = 0;
		var len = trimmed.length;
		for (i in 0...len) {
			var c = trimmed.charCodeAt(i);
			if (c == 32 || c == 9) {
				if (i > start)
					result.push(trimmed.substring(start, i));
				start = i + 1;
			}
		}
		if (start < len)
			result.push(trimmed.substring(start, len));
		return result;
	}

	private static function resolveIndex(raw:Null<Int>, count:Int):Int {
		if (raw == null)
			return -1;
		var idx = raw < 0 ? count + raw : raw - 1;
		if (idx < 0 || idx >= count)
			return -1;
		return idx;
	}

	private function flushMesh() {
		if (vertexArray.length == 0 || elementArray.length == 0)
			return;
		var name = currentName;
		if (meshes.exists(name)) {
			var suffix = 1;
			while (meshes.exists(name + "_" + suffix))
				suffix++;
			name = name + "_" + suffix;
		}
		var attributes:Array<VertexAttribute> = [
			{name: "vPosition", count: 3},
			{name: "vColor", count: 3},
			{name: "vNormal", count: 3},
			{name: "vTexCoord", count: 2}
		];
		meshes.set(name, Flx3DGeometry.fromArray(vertexArray, elementArray, attributes));
		vertexArray = [];
		elementArray = [];
	}

	private static function computeFaceNormal(vertexArray:Array<Float>, cornerA:Int, cornerB:Int, cornerC:Int):Array<Float> {
		var a = cornerA * FLOATS_PER_VERTEX;
		var b = cornerB * FLOATS_PER_VERTEX;
		var c = cornerC * FLOATS_PER_VERTEX;
		var ux = vertexArray[b] - vertexArray[a];
		var uy = vertexArray[b + 1] - vertexArray[a + 1];
		var uz = vertexArray[b + 2] - vertexArray[a + 2];
		var vx = vertexArray[c] - vertexArray[a];
		var vy = vertexArray[c + 1] - vertexArray[a + 1];
		var vz = vertexArray[c + 2] - vertexArray[a + 2];
		var nx = uy * vz - uz * vy;
		var ny = uz * vx - ux * vz;
		var nz = ux * vy - uy * vx;
		var len = Math.sqrt(nx * nx + ny * ny + nz * nz);
		if (len > 0.000001) {
			nx /= len;
			ny /= len;
			nz /= len;
		} else {
			nx = 0;
			ny = 0;
			nz = 1;
		}
		return [nx, ny, nz];
	}

	private function parseLine(line:String) {
		var splitLine = splitWhitespace(line);
		if (splitLine.length == 0)
			return;
		switch (splitLine[0]) {
			case "o" | "g":
				flushMesh();
				currentName = splitLine.length > 1 ? splitLine[1] : "default";
			case "v":
				vertexCoords.push([
					splitLine.length > 1 ? Std.parseFloat(splitLine[1]) : 0,
					splitLine.length > 2 ? Std.parseFloat(splitLine[2]) : 0,
					splitLine.length > 3 ? Std.parseFloat(splitLine[3]) : 0
				]);
			case "vn":
				normalCoords.push([
					splitLine.length > 1 ? Std.parseFloat(splitLine[1]) : 0,
					splitLine.length > 2 ? Std.parseFloat(splitLine[2]) : 0,
					splitLine.length > 3 ? Std.parseFloat(splitLine[3]) : 0
				]);
			case "vt":
				textureCoords.push([
					splitLine.length > 1 ? Std.parseFloat(splitLine[1]) : 0,
					splitLine.length > 2 ? Std.parseFloat(splitLine[2]) : 0
				]);
			case "f":
				var cornerCount = splitLine.length - 1;
				if (cornerCount < 3)
					return;
				var baseVertex:Int = Std.int(vertexArray.length / FLOATS_PER_VERTEX);
				var corners:Array<Int> = [];
				var needsNormal:Bool = false;
				for (i in 1...splitLine.length) {
					var parts = splitLine[i].split("/");
					if (parts.length == 0 || parts[0] == null || parts[0] == "") {
						vertexArray.resize(baseVertex * FLOATS_PER_VERTEX);
						return;
					}
					var vi = resolveIndex(Std.parseInt(parts[0]), vertexCoords.length);
					if (vi < 0) {
						vertexArray.resize(baseVertex * FLOATS_PER_VERTEX);
						return;
					}
					var v = vertexCoords[vi];
					vertexArray.push(v[0]);
					vertexArray.push(v[1]);
					vertexArray.push(v[2]);
					vertexArray.push(1);
					vertexArray.push(1);
					vertexArray.push(1);

					var ni = -1;
					if (parts.length > 2 && parts[2] != null && parts[2] != "")
						ni = resolveIndex(Std.parseInt(parts[2]), normalCoords.length);
					if (ni >= 0) {
						var nc = normalCoords[ni];
						vertexArray.push(nc[0]);
						vertexArray.push(nc[1]);
						vertexArray.push(nc[2]);
					} else {
						needsNormal = true;
						vertexArray.push(0);
						vertexArray.push(0);
						vertexArray.push(0);
					}

					var ti = -1;
					if (parts.length > 1 && parts[1] != null && parts[1] != "")
						ti = resolveIndex(Std.parseInt(parts[1]), textureCoords.length);
					if (ti >= 0) {
						var tc = textureCoords[ti];
						vertexArray.push(tc[0]);
						vertexArray.push(tc[1]);
					} else {
						vertexArray.push(0);
						vertexArray.push(0);
					}
					var corner:Int = baseVertex + corners.length;
					corners.push(corner);
				}

				if (needsNormal) {
					var faceNormal = computeFaceNormal(vertexArray, corners[0], corners[1], corners[2]);
					for (corner in corners) {
						var nBase = corner * FLOATS_PER_VERTEX + 6;
						if (vertexArray[nBase] == 0 && vertexArray[nBase + 1] == 0 && vertexArray[nBase + 2] == 0) {
							vertexArray[nBase] = faceNormal[0];
							vertexArray[nBase + 1] = faceNormal[1];
							vertexArray[nBase + 2] = faceNormal[2];
						}
					}
				}

				// Fan triangulation supports triangles, quads and arbitrary convex polygons.
				for (i in 1...corners.length - 1) {
					elementArray.push(corners[0]);
					elementArray.push(corners[i]);
					elementArray.push(corners[i + 1]);
				}
		}
	}

	public override function load(data:OneOfTwo<String, haxe.io.Bytes>):Map<String, Flx3DGeometry> {
		super.load(data);

		currentName = "default";
		normalCoords = [];
		if (vertexArray == null)
			vertexArray = [];
		if (elementArray == null)
			elementArray = [];

		try {
			while (true) {
				var line = this.data.readLine();
				parseLine(line);
			}
		} catch (e:Eof) {}

		flushMesh();
		return meshes;
	}
}
