package flixel3d.loaders;

import haxe.io.Bytes;
import haxe.io.FPHelper;
import flixel.util.typeLimit.OneOfTwo;
import flixel3d.Flx3DGeometry;
import flixel3d.Flx3DGeometry.VertexAttribute;

private typedef PlyProperty = {
	var name:String;
	var type:String;
	var isList:Bool;
	var countType:String;
	var itemType:String;
}

private typedef PlyElement = {
	var name:String;
	var count:Int;
	var properties:Array<PlyProperty>;
}

private typedef PlyVertex = {
	var x:Float;
	var y:Float;
	var z:Float;
	var r:Float;
	var g:Float;
	var b:Float;
	var nx:Float;
	var ny:Float;
	var nz:Float;
	var u:Float;
	var v:Float;
}

/**
 * Loads .ply files: ASCII and binary little/big endian.
 * Supports vertex positions, vertex colors, normals, UVs and polygonal faces (fan triangulated).
 */
class PlyLoader extends BaseLoader {
	private var _bytes:Bytes;
	private var _pos:Int = 0;
	private var _bigEndian:Bool = false;
	private var _tokens:Array<String>;
	private var _tokenIndex:Int = 0;

	public function new() {
		super("ply");
	}

	override public function load(input:OneOfTwo<String, Bytes>):Map<String, Flx3DGeometry> {
		meshes = new Map<String, Flx3DGeometry>();
		var bytes:Bytes = if (Std.isOfType(input, String))
			LoaderUtils.readBytes(cast input)
		else
			cast input;
		if (bytes == null)
			throw "PLY data is null";
		_bytes = bytes;
		parsePly();
		return meshes;
	}

	private function parsePly():Void {
		var bytes = _bytes;
		var len = bytes.length;
		var headerLines:Array<String> = [];
		var pos = 0;
		var headerEnd = -1;
		while (pos < len) {
			var lineStart = pos;
			while (pos < len && bytes.get(pos) != 10)
				pos++;
			var line = bytes.getString(lineStart, pos - lineStart);
			if (StringTools.endsWith(line, "\r"))
				line = line.substr(0, line.length - 1);
			headerLines.push(line);
			pos++;
			if (StringTools.trim(line) == "end_header") {
				headerEnd = pos;
				break;
			}
		}
		if (headerEnd < 0)
			throw "Invalid PLY file: missing end_header";
		_pos = headerEnd;

		var format = "ascii";
		var elements:Array<PlyElement> = [];
		var currentElement:PlyElement = null;
		for (rawLine in headerLines) {
			var line = StringTools.trim(rawLine);
			if (line.length == 0 || StringTools.startsWith(line, "comment") || StringTools.startsWith(line, "obj_info"))
				continue;
			var parts = splitWhitespace(line);
			if (parts.length == 0)
				continue;
			switch (parts[0]) {
				case "format":
					if (parts.length >= 2)
						format = parts[1];
				case "element":
					if (parts.length >= 3) {
						currentElement = {
							name: parts[1],
							count: Std.parseInt(parts[2]),
							properties: []
						};
						elements.push(currentElement);
					}
				case "property":
					if (currentElement != null && parts.length >= 3) {
						if (parts[1] == "list" && parts.length >= 5) {
							currentElement.properties.push({
								name: parts[4],
								type: "list",
								isList: true,
								countType: parts[2],
								itemType: parts[3]
							});
						} else {
							currentElement.properties.push({
								name: parts[2],
								type: parts[1],
								isList: false,
								countType: "",
								itemType: ""
							});
						}
					}
			}
		}

		var isAscii = format == "ascii";
		_bigEndian = format == "binary_big_endian";
		if (!isAscii && format != "binary_little_endian" && format != "binary_big_endian")
			throw 'Unsupported PLY format: "$format"';
		if (isAscii) {
			var text = bytes.getString(_pos, len - _pos);
			_tokens = splitWhitespace(text);
			_tokenIndex = 0;
		}

		var vertices:Array<PlyVertex> = [];
		var triangles:Array<Int> = [];
		var meshName = "ply";

		for (element in elements) {
			if (element.name == "vertex") {
				for (i in 0...element.count) {
					var vertex:PlyVertex = {
						x: 0, y: 0, z: 0,
						r: 1, g: 1, b: 1,
						nx: 0, ny: 1, nz: 0,
						u: 0, v: 0
					};
					for (prop in element.properties) {
						if (prop.isList) {
							var count = readCount(prop.countType, isAscii);
							for (j in 0...count)
								readValue(prop.itemType, isAscii);
							continue;
						}
						var value = readValue(prop.type, isAscii);
						switch (prop.name) {
							case "x": vertex.x = value;
							case "y": vertex.y = value;
							case "z": vertex.z = value;
							case "red", "r": vertex.r = normalizeColor(value, prop.type);
							case "green", "g": vertex.g = normalizeColor(value, prop.type);
							case "blue", "b": vertex.b = normalizeColor(value, prop.type);
							case "alpha", "a": // RGB only for now
							case "nx", "normal_x": vertex.nx = value;
							case "ny", "normal_y": vertex.ny = value;
							case "nz", "normal_z": vertex.nz = value;
							case "u", "s", "texture_u": vertex.u = value;
							case "v", "t", "texture_v": vertex.v = value;
							default:
						}
					}
					vertices.push(vertex);
				}
			} else if (element.name == "face") {
				for (i in 0...element.count) {
					var indices:Array<Int> = [];
					for (prop in element.properties) {
						if (prop.isList) {
							var count = readCount(prop.countType, isAscii);
							var values:Array<Int> = [];
							for (j in 0...count)
								values.push(Std.int(readValue(prop.itemType, isAscii)));
							if (indices.length == 0 && (prop.name == "vertex_indices" || prop.name == "vertex_index"))
								indices = values;
						} else {
							readValue(prop.type, isAscii);
						}
					}
					if (indices.length >= 3) {
						for (k in 1...indices.length - 1) {
							triangles.push(indices[0]);
							triangles.push(indices[k]);
							triangles.push(indices[k + 1]);
						}
					}
				}
			} else {
				// Skip unknown elements.
				for (i in 0...element.count) {
					for (prop in element.properties) {
						if (prop.isList) {
							var count = readCount(prop.countType, isAscii);
							for (j in 0...count)
								readValue(prop.itemType, isAscii);
						} else {
							readValue(prop.type, isAscii);
						}
					}
				}
			}
		}

		if (vertices.length == 0)
			throw "PLY contains no vertices";
		if (triangles.length == 0) {
			// Point cloud / line data: nothing drawable as triangles, but avoid silently returning empty.
			throw "PLY contains no triangle faces";
		}

		var floatsPerVertex = 11;
		var vertexArray:Array<Float> = [];
		for (v in vertices) {
			vertexArray.push(v.x);
			vertexArray.push(v.y);
			vertexArray.push(v.z);
			vertexArray.push(v.r);
			vertexArray.push(v.g);
			vertexArray.push(v.b);
			vertexArray.push(v.nx);
			vertexArray.push(v.ny);
			vertexArray.push(v.nz);
			vertexArray.push(v.u);
			vertexArray.push(v.v);
		}
		var elementArray:Array<UInt> = [];
		for (idx in triangles) {
			if (idx < 0 || idx >= vertices.length)
				throw "PLY face index out of range";
			elementArray.push(idx);
		}
		var attributes:Array<VertexAttribute> = [
			{name: "vPosition", count: 3},
			{name: "vColor", count: 3},
			{name: "vNormal", count: 3},
			{name: "vTexCoord", count: 2}
		];
		meshes.set(meshName, Flx3DGeometry.fromArray(vertexArray, elementArray, attributes));
	}

	private static function normalizeColor(value:Float, type:String):Float {
		var t = type.toLowerCase();
		if (StringTools.startsWith(t, "float") || StringTools.startsWith(t, "double"))
			return value;
		return value / 255.0;
	}

	private function readCount(type:String, isAscii:Bool):Int {
		return Std.int(readValue(type, isAscii));
	}

	private function readValue(type:String, isAscii:Bool):Float {
		if (isAscii) {
			if (_tokenIndex >= _tokens.length)
				throw "Unexpected end of PLY ASCII data";
			return Std.parseFloat(_tokens[_tokenIndex++]);
		}
		var t = type.toLowerCase();
		var bytes = _bytes;
		switch (t) {
			case "char", "int8":
				var v = bytes.get(_pos++);
				return v > 127 ? v - 256 : v;
			case "uchar", "uint8":
				return bytes.get(_pos++);
			case "short", "int16":
				return readInt16();
			case "ushort", "uint16":
				return readUInt16();
			case "int", "int32":
				return readInt32();
			case "uint", "uint32":
				return readUInt32();
			case "float", "float32":
				var v = readFloat32();
				return v;
			case "double", "float64":
				return readFloat64();
			default:
				throw 'Unsupported PLY property type: "$type"';
		}
	}

	private inline function readInt16():Int {
		var b0 = _bytes.get(_pos++);
		var b1 = _bytes.get(_pos++);
		var v = _bigEndian ? (b0 << 8) | b1 : b0 | (b1 << 8);
		return v > 32767 ? v - 65536 : v;
	}

	private inline function readUInt16():Int {
		var b0 = _bytes.get(_pos++);
		var b1 = _bytes.get(_pos++);
		return _bigEndian ? (b0 << 8) | b1 : b0 | (b1 << 8);
	}

	private inline function readInt32():Int {
		var b0 = _bytes.get(_pos++);
		var b1 = _bytes.get(_pos++);
		var b2 = _bytes.get(_pos++);
		var b3 = _bytes.get(_pos++);
		if (_bigEndian)
			return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3;
		return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
	}

	private inline function readUInt32():Float {
		var b0 = _bytes.get(_pos++);
		var b1 = _bytes.get(_pos++);
		var b2 = _bytes.get(_pos++);
		var b3 = _bytes.get(_pos++);
		var v = _bigEndian ? ((b0 << 24) >>> 0) + (b1 << 16) + (b2 << 8) + b3 : ((b3 << 24) >>> 0) + (b2 << 16) + (b1 << 8) + b0;
		return v;
	}

	private inline function readFloat32():Float {
		var b0 = _bytes.get(_pos++);
		var b1 = _bytes.get(_pos++);
		var b2 = _bytes.get(_pos++);
		var b3 = _bytes.get(_pos++);
		var bits = _bigEndian ? (b0 << 24) | (b1 << 16) | (b2 << 8) | b3 : b0 | (b1 << 8) | (b2 << 16) | (b3 << 24);
		return FPHelper.i32ToFloat(bits);
	}

	private inline function readFloat64():Float {
		if (!_bigEndian) {
			var v = _bytes.getDouble(_pos);
			_pos += 8;
			return v;
		}
		var tmp = Bytes.alloc(8);
		for (i in 0...8)
			tmp.set(i, _bytes.get(_pos + (7 - i)));
		_pos += 8;
		return tmp.getDouble(0);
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
