package flixel3d.loaders;

import flixel3d.Flx3DGeometry;
import flixel3d.Flx3DGeometry.VertexAttribute;
import flixel3d.Flx3DMesh;
import flixel3d.Flx3DModel;
import flixel3d.Flx3DSkeletalModel;
import flixel3d.Flx3DTexture;
import flixel3d.materials.Flx3DBaseMaterial;
import flixel3d.materials.Flx3DStandardMaterial;
import flixel3d.skeletal.SkeletalData;
import flixel3d.skeletal.SkeletalMath;
import flixel.util.FlxColor;
import flixel3d.system.Flx3DAssets;
import haxe.Json;
import haxe.crypto.Base64;
import haxe.io.Bytes;
import haxe.io.FPHelper;
import haxe.io.Path;
import openfl.display.BitmapData;
import openfl.utils.ByteArray;

private typedef GltfBufferView = {
	var buffer:Int;
	var byteOffset:Int;
	var byteLength:Int;
	var byteStride:Int;
}

private typedef GltfAccessor = {
	var bufferView:Int;
	var byteOffset:Int;
	var componentType:Int;
	var normalized:Bool;
	var count:Int;
	var type:String;
	var numComponents:Int;
	var sparseCount:Int;
	var sparseIdxView:Int;
	var sparseIdxOffset:Int;
	var sparseIdxComponentType:Int;
	var sparseValView:Int;
	var sparseValOffset:Int;
}

private typedef GltfPrimitiveResult = {
	var geometry:Flx3DGeometry;
	var binding:SkelBinding;
}

/**
 * KHR glTF 2.0 / GLB loader (static meshes, materials, textures, nodes, skins and TRS animation).
 * Only open formats are supported; proprietary FBX is intentionally not implemented.
 */
class GltfLoader {
	private var buffers:Array<Bytes> = [];
	private var bufferViews:Array<GltfBufferView> = [];
	private var accessors:Array<GltfAccessor> = [];
	private var nodes:Array<SkelNode> = [];
	private var skins:Array<SkelSkin> = [];
	private var baseDir:String = '';
	private var textureCache:Map<Int, Flx3DTexture> = new Map<Int, Flx3DTexture>();
	private var materialCache:Array<Flx3DBaseMaterial> = [];

	public function new() {}

	/**
	 * Compatibility entry point used by simple loaders: returns geometry maps only.
	 */
	public function load(source:String):Map<String, Flx3DGeometry> {
		var model = loadModel(source);
		var result = new Map<String, Flx3DGeometry>();
		for (kv in model.meshes.keyValueIterator())
			result.set(kv.key, kv.value.data);
		return result;
	}

	/**
	 * Loads a .gltf or .glb file and returns a ready model.
	 * Models with skins return Flx3DSkeletalModel; all others return Flx3DModel.
	 */
	public function loadModel(source:String):Flx3DModel {
		var bytes = LoaderUtils.readBytes(source);
		if (bytes == null)
			throw 'Could not read glTF source: $source';
		baseDir = Path.directory(source);
		return loadModelBytes(bytes);
	}

	public function loadModelBytes(bytes:Bytes, ?baseDir:String):Flx3DModel {
		if (baseDir != null)
			this.baseDir = baseDir;
		buffers = [];
		bufferViews = [];
		accessors = [];
		nodes = [];
		skins = [];
		textureCache = new Map<Int, Flx3DTexture>();
		materialCache = [];

		var binChunk:Bytes = null;
		var jsonBytes:Bytes = bytes;
		if (bytes.length >= 12 && readU32(bytes, 0) == 0x46546C67) { // "glTF"
			var version = readU32(bytes, 4);
			if (version != 2)
				throw 'GLB version $version is not supported (only glTF 2.0).';
			var total = readU32(bytes, 8);
			var end = Math.min(bytes.length, total);
			var offset = 12;
			while (offset + 8 <= end) {
				var chunkLen = readU32(bytes, offset);
				var chunkType = readU32(bytes, offset + 4);
				offset += 8;
				if (offset + chunkLen > bytes.length)
					chunkLen = bytes.length - offset;
				if (chunkType == 0x4E4F534A) { // JSON
					jsonBytes = bytes.sub(offset, chunkLen);
				} else if (chunkType == 0x004E4942) { // BIN
					binChunk = bytes.sub(offset, chunkLen);
				}
				offset += chunkLen;
			}
		}

		var json:Dynamic = null;
		try {
			json = Json.parse(StringTools.trim(jsonBytes.toString()));
		} catch (e:Dynamic) {
			throw 'Invalid glTF JSON: $e';
		}
		if (json == null)
			throw 'Empty glTF document.';

		parseBuffers(json, binChunk);
		parseBufferViews(json);
		parseAccessors(json);
		parseNodes(json);
		parseSkins(json);

		var textures = parseTextures(json);
		materialCache = parseMaterials(json, textures);
		var animationsMap = parseAnimations(json);

		var meshes = new Map<String, Flx3DMesh>();
		var bindings:Array<SkelBinding> = [];
		var staticGlobals = computeGlobals();

		var jsonNodes = asArray(getField(json, 'nodes'));
		var jsonMeshes = asArray(getField(json, 'meshes'));
		var meshCounter = 0;

		for (nodeIndex in 0...jsonNodes.length) {
			var nodeObj = jsonNodes[nodeIndex];
			var meshIndex = asInt(getField(nodeObj, 'mesh'), -1);
			if (meshIndex < 0 || meshIndex >= jsonMeshes.length)
				continue;
			var meshDef = jsonMeshes[meshIndex];
			var primitives = asArray(getField(meshDef, 'primitives'));
			var skinIndex = asInt(getField(nodeObj, 'skin'), -1);
			var nodeName = asString(getField(nodeObj, 'name'), 'node$nodeIndex');
			var meshName = asString(getField(meshDef, 'name'), 'mesh$meshIndex');
			var world = staticGlobals[nodeIndex];
			if (world == null)
				world = SkeletalMath.identity();

			for (primIndex in 0...primitives.length) {
				var prim = primitives[primIndex];
				var primKey = '${nodeName}_${meshName}_${primIndex}';
				if (meshes.exists(primKey))
					primKey = '${primKey}_${meshCounter}';
				meshCounter++;

				var primitive = buildPrimitive(prim, primKey, world, skinIndex, meshes, bindings);
				if (primitive == null || primitive.geometry == null)
					continue;
				var mesh = new Flx3DMesh(primitive.geometry);
				var matIndex = asInt(getField(prim, 'material'), -1);
				if (matIndex >= 0 && matIndex < materialCache.length && materialCache[matIndex] != null)
					mesh.material = materialCache[matIndex];
				meshes.set(primKey, mesh);
				if (primitive.binding != null) {
					primitive.binding.mesh = mesh;
					bindings.push(primitive.binding);
				}
			}
		}

		var model:Flx3DModel;
		if (bindings.length > 0 || skins.length > 0) {
			var skeletal = new Flx3DSkeletalModel();
			skeletal.meshes = meshes;
			var names:Array<String> = [];
			for (key in animationsMap.keys())
				names.push(key);
			skeletal.setupSkeleton(nodes, skins, bindings, animationsMap, names);
			model = skeletal;
		} else {
			model = new Flx3DModel();
			model.meshes = meshes;
		}
		return model;
	}

	private function parseBuffers(json:Dynamic, binChunk:Bytes):Void {
		var jsonBuffers = asArray(getField(json, 'buffers'));
		for (i in 0...jsonBuffers.length) {
			var b = jsonBuffers[i];
			var uriDynamic = getField(b, 'uri');
			var data:Bytes = null;
			if (uriDynamic != null && asString(uriDynamic) != '') {
				var uri = asString(uriDynamic);
				if (StringTools.startsWith(uri, 'data:')) {
					var comma = uri.indexOf(',');
					if (comma < 0)
						throw 'Invalid data URI in glTF buffer.';
					var payload = uri.substr(comma + 1);
					try {
						data = Base64.decode(payload);
					} catch (e:Dynamic) {
						throw 'Could not decode base64 glTF buffer: $e';
					}
				} else {
					data = LoaderUtils.readBytesResolved(baseDir, uri);
				}
			} else {
				data = binChunk;
			}
			if (data == null && binChunk != null && i == 0)
				data = binChunk;
			if (data == null)
				throw 'Missing glTF buffer data.';
			buffers.push(data);
		}
	}

	private function parseBufferViews(json:Dynamic):Void {
		var jsonViews = asArray(getField(json, 'bufferViews'));
		for (i in 0...jsonViews.length) {
			var v = jsonViews[i];
			bufferViews.push({
				buffer: asInt(getField(v, 'buffer'), 0),
				byteOffset: asInt(getField(v, 'byteOffset'), 0),
				byteLength: asInt(getField(v, 'byteLength'), 0),
				byteStride: asInt(getField(v, 'byteStride'), 0)
			});
		}
	}

	private function parseAccessors(json:Dynamic):Void {
		var jsonAccs = asArray(getField(json, 'accessors'));
		for (i in 0...jsonAccs.length) {
			var a = jsonAccs[i];
			var typeName = asString(getField(a, 'type'), 'SCALAR');
			var acc:GltfAccessor = {
				bufferView: getField(a, 'bufferView') != null ? asInt(getField(a, 'bufferView')) : -1,
				byteOffset: asInt(getField(a, 'byteOffset'), 0),
				componentType: asInt(getField(a, 'componentType'), 5126),
				normalized: asBool(getField(a, 'normalized'), false),
				count: asInt(getField(a, 'count'), 0),
				type: typeName,
				numComponents: componentCount(typeName),
				sparseCount: 0,
				sparseIdxView: -1,
				sparseIdxOffset: 0,
				sparseIdxComponentType: 5123,
				sparseValView: -1,
				sparseValOffset: 0
			};
			var sparse = getField(a, 'sparse');
			if (sparse != null) {
				acc.sparseCount = asInt(getField(sparse, 'count'), 0);
				var indices = getField(sparse, 'indices');
				var values = getField(sparse, 'values');
				if (indices != null) {
					acc.sparseIdxView = asInt(getField(indices, 'bufferView'), -1);
					acc.sparseIdxOffset = asInt(getField(indices, 'byteOffset'), 0);
					acc.sparseIdxComponentType = asInt(getField(indices, 'componentType'), 5123);
				}
				if (values != null) {
					acc.sparseValView = asInt(getField(values, 'bufferView'), -1);
					acc.sparseValOffset = asInt(getField(values, 'byteOffset'), 0);
				}
			}
			accessors.push(acc);
		}
	}

	private function parseNodes(json:Dynamic):Void {
		var jsonNodes = asArray(getField(json, 'nodes'));
		nodes = [];
		for (i in 0...jsonNodes.length) {
			var n = jsonNodes[i];
			var matrixDynamic = getField(n, 'matrix');
			var matrix:Array<Float> = null;
			if (matrixDynamic != null) {
				matrix = new Array<Float>();
				var arr = asArray(matrixDynamic);
				for (v in arr)
					matrix.push(asFloat(v));
			}
			nodes.push({
				name: asString(getField(n, 'name'), 'node$i'),
				parent: -1,
				children: [],
				translation: readNumberArray(getField(n, 'translation'), [0.0, 0.0, 0.0], 3),
				rotation: readNumberArray(getField(n, 'rotation'), [0.0, 0.0, 0.0, 1.0], 4),
				scale: readNumberArray(getField(n, 'scale'), [1.0, 1.0, 1.0], 3),
				matrix: matrix
			});
		}
		for (i in 0...jsonNodes.length) {
			var children = asArray(getField(jsonNodes[i], 'children'));
			for (c in children) {
				var ci = asInt(c, -1);
				if (ci >= 0 && ci < nodes.length) {
					nodes[ci].parent = i;
					nodes[i].children.push(ci);
				}
			}
		}
	}

	private function parseSkins(json:Dynamic):Void {
		skins = [];
		var jsonSkins = asArray(getField(json, 'skins'));
		for (si in 0...jsonSkins.length) {
			var s = jsonSkins[si];
			var jointNodes:Array<Int> = [];
			var jointsArr = asArray(getField(s, 'joints'));
			for (j in jointsArr)
				jointNodes.push(asInt(j, -1));
			var inverseBind:Array<Float> = [];
			var ibmIndex = asInt(getField(s, 'inverseBindMatrices'), -1);
			if (ibmIndex >= 0 && ibmIndex < accessors.length) {
				inverseBind = readAccessorFloat(ibmIndex);
			} else {
				for (j in 0...jointNodes.length) {
					var id = SkeletalMath.identity();
					for (v in id)
						inverseBind.push(v);
				}
			}
			skins.push({joints: jointNodes, inverseBind: inverseBind});
		}
	}

	private function parseTextures(json:Dynamic):Array<Flx3DTexture> {
		var jsonImages = asArray(getField(json, 'images'));
		var jsonTextures = asArray(getField(json, 'textures'));
		var result:Array<Flx3DTexture> = [];
		result.resize(jsonTextures.length);
		for (ti in 0...jsonTextures.length) {
			var t = jsonTextures[ti];
			var imageIndex = asInt(getField(t, 'source'), -1);
			if (imageIndex < 0 || imageIndex >= jsonImages.length)
				continue;
			var texKey = 'gltf:${baseDir}:${imageIndex}';
			if (textureCache.exists(imageIndex)) {
				result[ti] = textureCache.get(imageIndex);
				continue;
			}
			var img = jsonImages[imageIndex];
			var bytes:Bytes = null;
			var uriDynamic = getField(img, 'uri');
			if (uriDynamic != null && asString(uriDynamic) != '') {
				var uri = asString(uriDynamic);
				if (StringTools.startsWith(uri, 'data:')) {
					var comma = uri.indexOf(',');
					if (comma < 0)
						continue;
					try {
						bytes = Base64.decode(uri.substr(comma + 1));
					} catch (e:Dynamic) {
						continue;
					}
				} else {
					try {
						bytes = LoaderUtils.readBytesResolved(baseDir, uri);
					} catch (e:Dynamic) {
						bytes = null;
					}
				}
			} else {
				var viewIndex = asInt(getField(img, 'bufferView'), -1);
				if (viewIndex >= 0 && viewIndex < bufferViews.length) {
					var view = bufferViews[viewIndex];
					if (view.buffer >= 0 && view.buffer < buffers.length) {
						var buf = buffers[view.buffer];
						var start = view.byteOffset;
						var len = view.byteLength;
						if (start >= 0 && len > 0 && start + len <= buf.length)
							bytes = buf.sub(start, len);
					}
				}
			}
			if (bytes == null)
				continue;
			var bitmap:BitmapData = null;
			try {
				bitmap = BitmapData.fromBytes(ByteArray.fromBytes(bytes));
			} catch (e:Dynamic) {
				bitmap = null;
			}
			if (bitmap == null)
				continue;
			var texture = Flx3DTexture.fromBitmapData(bitmap, texKey);
			textureCache.set(imageIndex, texture);
			result[ti] = texture;
		}
		return result;
	}

	private function parseMaterials(json:Dynamic, textures:Array<Flx3DTexture>):Array<Flx3DBaseMaterial> {
		var result:Array<Flx3DBaseMaterial> = [];
		var jsonMaterials = asArray(getField(json, 'materials'));
		for (i in 0...jsonMaterials.length) {
			var mat = jsonMaterials[i];
			var color = FlxColor.WHITE;
			var albedo:Flx3DTexture = null;
			var pbr = getField(mat, 'pbrMetallicRoughness');
			if (pbr != null) {
				var factor = asArray(getField(pbr, 'baseColorFactor'));
				if (factor.length >= 3) {
					var r = asFloat(factor[0], 1);
					var g = asFloat(factor[1], 1);
					var b = asFloat(factor[2], 1);
					var a = factor.length >= 4 ? asFloat(factor[3], 1) : 1;
					color = FlxColor.fromRGBFloat(r, g, b, a);
				}
				var texInfo = getField(pbr, 'baseColorTexture');
				if (texInfo != null) {
					var texIndex = asInt(getField(texInfo, 'index'), -1);
					if (texIndex >= 0 && texIndex < textures.length)
						albedo = textures[texIndex];
				}
			}
			var standard = new Flx3DStandardMaterial(color);
			if (albedo != null)
				standard.setAlbedoMap(albedo);
			if (asBool(getField(mat, 'doubleSided'), false)) {
				// RenderBuffer has no per-material cull toggle yet; document intent via property if available.
			}
			result.push(standard);
		}
		return result;
	}

	private function parseAnimations(json:Dynamic):Map<String, SkelAnimation> {
		var result:Map<String, SkelAnimation> = new Map();
		var jsonAnims = asArray(getField(json, 'animations'));
		for (ai in 0...jsonAnims.length) {
			var a = jsonAnims[ai];
			var animName = asString(getField(a, 'name'), '');
			if (animName == '')
				animName = 'animation$ai';
			if (result.exists(animName))
				animName = '${animName}_$ai';
			var samplers = asArray(getField(a, 'samplers'));
			var channels = asArray(getField(a, 'channels'));
			var tracks:Array<SkelTrack> = [];
			var duration = 0.0;
			for (ch in channels) {
				var target = getField(ch, 'target');
				if (target == null)
					continue;
				var nodeIndex = asInt(getField(target, 'node'), -1);
				var path = asString(getField(target, 'path'), '');
				if (nodeIndex < 0 || nodeIndex >= nodes.length)
					continue;
				if (path != 'translation' && path != 'rotation' && path != 'scale')
					continue;
				var samplerIndex = asInt(getField(ch, 'sampler'), -1);
				if (samplerIndex < 0 || samplerIndex >= samplers.length)
					continue;
				var sampler = samplers[samplerIndex];
				var inputIndex = asInt(getField(sampler, 'input'), -1);
				var outputIndex = asInt(getField(sampler, 'output'), -1);
				if (inputIndex < 0 || inputIndex >= accessors.length || outputIndex < 0 || outputIndex >= accessors.length)
					continue;
				var times = readAccessorFloat(inputIndex);
				var values = readAccessorFloat(outputIndex);
				if (times.length == 0)
					continue;
				var interpolation = asString(getField(sampler, 'interpolation'), 'LINEAR');
				if (times[times.length - 1] > duration)
					duration = times[times.length - 1];
				tracks.push({
					node: nodeIndex,
					path: path,
					times: times,
					values: values,
					interpolation: interpolation
				});
			}
			if (tracks.length > 0)
				result.set(animName, {name: animName, tracks: tracks, duration: duration});
		}
		return result;
	}

	private function computeGlobals():Array<Array<Float>> {
		var globals:Array<Array<Float>> = [];
		globals.resize(nodes.length);
		function compute(i:Int):Array<Float> {
			if (globals[i] != null)
				return globals[i];
			var n = nodes[i];
			var local:Array<Float>;
			if (n.matrix != null && n.matrix.length == 16)
				local = n.matrix;
			else
				local = SkeletalMath.fromTRS(n.translation, n.rotation, n.scale);
			var result:Array<Float>;
			if (n.parent >= 0 && n.parent < nodes.length)
				result = SkeletalMath.multiply(compute(n.parent), local);
			else
				result = local;
			globals[i] = result;
			return result;
		}
		for (i in 0...nodes.length)
			compute(i);
		return globals;
	}

	private function buildPrimitive(prim:Dynamic, key:String, world:Array<Float>, skinIndex:Int, meshes:Map<String, Flx3DMesh>,
			bindings:Array<SkelBinding>):GltfPrimitiveResult {
		var attrs = getField(prim, 'attributes');
		if (attrs == null)
			return null;
		var posIndex = asInt(getField(attrs, 'POSITION'), -1);
		if (posIndex < 0 || posIndex >= accessors.length)
			return null;
		var posAcc = accessors[posIndex];
		var normIndex = asInt(getField(attrs, 'NORMAL'), -1);
		var uvIndex = asInt(getField(attrs, 'TEXCOORD_0'), -1);
		var colorIndex = asInt(getField(attrs, 'COLOR_0'), -1);
		var jointsIndex = asInt(getField(attrs, 'JOINTS_0'), -1);
		var weightsIndex = asInt(getField(attrs, 'WEIGHTS_0'), -1);

		var positions = readAccessorFloat(posIndex);
		var vertexCount = posAcc.count;
		if (positions.length < vertexCount * 3)
			vertexCount = Std.int(positions.length / 3);
		if (vertexCount <= 0)
			return null;

		var normals:Array<Float> = null;
		if (normIndex >= 0 && normIndex < accessors.length)
			normals = readAccessorFloat(normIndex);
		var uvs:Array<Float> = null;
		if (uvIndex >= 0 && uvIndex < accessors.length)
			uvs = readAccessorFloat(uvIndex);
		var colors:Array<Float> = null;
		if (colorIndex >= 0 && colorIndex < accessors.length)
			colors = readAccessorFloat(colorIndex);
		var colorComps = colorIndex >= 0 && colorIndex < accessors.length ? accessors[colorIndex].numComponents : 0;

		var isSkinned = skinIndex >= 0 && skinIndex < skins.length && jointsIndex >= 0 && weightsIndex >= 0;
		var jointsData:Array<Int> = isSkinned ? readAccessorInt(jointsIndex) : null;
		var weightsData:Array<Float> = isSkinned ? readAccessorFloat(weightsIndex) : null;
		if (isSkinned && (jointsData == null || weightsData == null || weightsData.length < vertexCount * 4))
			isSkinned = false;

		var indices:Array<Int> = [];
		var idxAccIndex = asInt(getField(prim, 'indices'), -1);
		if (idxAccIndex >= 0 && idxAccIndex < accessors.length)
			indices = readAccessorInt(idxAccIndex);
		else {
			indices.resize(vertexCount);
			for (i in 0...vertexCount)
				indices[i] = i;
		}

		var mode = asInt(getField(prim, 'mode'), 4);
		var triIndices = buildTriangleIndices(indices, mode);

		var floatsPerVertex = isSkinned ? 19 : 11;
		var vertexData = new Array<Float>();
		vertexData.resize(vertexCount * floatsPerVertex);
		var p3 = [0.0, 0.0, 0.0];
		var n3 = [0.0, 0.0, 0.0];
		for (v in 0...vertexCount) {
			var px = positions[v * 3];
			var py = positions[v * 3 + 1];
			var pz = positions[v * 3 + 2];
			if (!isSkinned) {
				SkeletalMath.transformPoint(world, px, py, pz, p3);
				px = p3[0];
				py = p3[1];
				pz = p3[2];
			}
			var nx = normals != null && normals.length >= (v + 1) * 3 ? normals[v * 3] : 0.0;
			var ny = normals != null && normals.length >= (v + 1) * 3 ? normals[v * 3 + 1] : 1.0;
			var nz = normals != null && normals.length >= (v + 1) * 3 ? normals[v * 3 + 2] : 0.0;
			if (!isSkinned) {
				SkeletalMath.transformDir(world, nx, ny, nz, n3);
				var len = Math.sqrt(n3[0] * n3[0] + n3[1] * n3[1] + n3[2] * n3[2]);
				if (len > 0.000001) {
					nx = n3[0] / len;
					ny = n3[1] / len;
					nz = n3[2] / len;
				} else {
					nx = 0;
					ny = 1;
					nz = 0;
				}
			}
			var cr = 1.0, cg = 1.0, cb = 1.0;
			if (colors != null && colorComps > 0 && colors.length >= (v + 1) * colorComps) {
				cr = colors[v * colorComps];
				cg = colorComps > 1 ? colors[v * colorComps + 1] : cr;
				cb = colorComps > 2 ? colors[v * colorComps + 2] : cr;
			}
			var u = uvs != null && uvs.length >= (v + 1) * 2 ? uvs[v * 2] : 0.0;
			var vv = uvs != null && uvs.length >= (v + 1) * 2 ? uvs[v * 2 + 1] : 0.0;
			var base = v * floatsPerVertex;
			// flixel3d geometry space: Y is flipped relative to glTF (shader flips it back)
			vertexData[base + 0] = px;
			vertexData[base + 1] = -py;
			vertexData[base + 2] = pz;
			vertexData[base + 3] = cr;
			vertexData[base + 4] = cg;
			vertexData[base + 5] = cb;
			vertexData[base + 6] = nx;
			vertexData[base + 7] = -ny;
			vertexData[base + 8] = nz;
			vertexData[base + 9] = u;
			vertexData[base + 10] = vv;
			if (isSkinned) {
				for (k in 0...4) {
					var wi = v * 4 + k;
					vertexData[base + 11 + k] = (jointsData != null && wi < jointsData.length) ? jointsData[wi] : 0;
					vertexData[base + 15 + k] = (wi < weightsData.length) ? weightsData[wi] : (k == 0 ? 1.0 : 0.0);
				}
			}
		}

		var attributes:Array<VertexAttribute> = [
			{name: 'vPosition', count: 3},
			{name: 'vColor', count: 3},
			{name: 'vNormal', count: 3},
			{name: 'vTexCoord', count: 2}
		];
		if (isSkinned) {
			attributes.push({name: 'vJoints', count: 4});
			attributes.push({name: 'vWeights', count: 4});
		}
		var geometry = Flx3DGeometry.fromArray(vertexData, triIndices, attributes);
		geometry.key = key;
		var binding:SkelBinding = null;
		if (isSkinned) {
			var jarr = new Array<Int>();
			jarr.resize(vertexCount * 4);
			for (i in 0...vertexCount * 4)
				jarr[i] = (jointsData != null && i < jointsData.length) ? jointsData[i] : 0;
			var warr = new Array<Float>();
			warr.resize(vertexCount * 4);
			for (i in 0...vertexCount * 4)
				warr[i] = i < weightsData.length ? weightsData[i] : (i % 4 == 0 ? 1.0 : 0.0);
			binding = {
				mesh: null,
				skinIndex: skinIndex,
				baseVertexData: vertexData.copy(),
				joints: jarr,
				weights: warr,
				vertexCount: vertexCount
			};
		}
		return {geometry: geometry, binding: binding};
	}

	private function buildTriangleIndices(indices:Array<Int>, mode:Int):Array<Int> {
		var out:Array<Int> = [];
		var count = indices.length;
		if (count == 0)
			return out;
		switch (mode) {
			case 4: // TRIANGLES
				var limit = count - (count % 3);
				for (i in 0...limit)
					out.push(indices[i]);
			case 5: // TRIANGLE_STRIP
				for (i in 0...Std.int(Math.max(0, count - 2))) {
					if (i % 2 == 0) {
						out.push(indices[i]);
						out.push(indices[i + 1]);
						out.push(indices[i + 2]);
					} else {
						out.push(indices[i + 1]);
						out.push(indices[i]);
						out.push(indices[i + 2]);
					}
				}
			case 6: // TRIANGLE_FAN
				for (i in 1...Std.int(Math.max(1, count - 1))) {
					out.push(indices[0]);
					out.push(indices[i]);
					out.push(indices[i + 1]);
				}
			default:
				throw 'Unsupported glTF primitive mode $mode (only triangle modes 4/5/6 are supported).';
		}
		return out;
	}

	// --- accessor reading ---

	private function viewBytes(viewIndex:Int):Bytes {
		if (viewIndex < 0 || viewIndex >= bufferViews.length)
			return null;
		var view = bufferViews[viewIndex];
		if (view.buffer < 0 || view.buffer >= buffers.length)
			return null;
		return buffers[view.buffer];
	}

	private function readAccessorFloat(index:Int):Array<Float> {
		if (index < 0 || index >= accessors.length)
			return [];
		var acc = accessors[index];
		var out = new Array<Float>();
		out.resize(acc.count * acc.numComponents);
		for (i in 0...out.length)
			out[i] = 0;
		var compSize = componentSize(acc.componentType);
		if (acc.bufferView >= 0) {
			var view = bufferViews[acc.bufferView];
			var bytes = viewBytes(acc.bufferView);
			if (bytes != null && view != null) {
				var stride = view.byteStride > 0 ? view.byteStride : compSize * acc.numComponents;
				var start = view.byteOffset + acc.byteOffset;
				for (i in 0...acc.count) {
					var base = start + i * stride;
					for (c in 0...acc.numComponents) {
						var pos = base + c * compSize;
						if (pos + compSize <= bytes.length)
							out[i * acc.numComponents + c] = readComponent(bytes, pos, acc.componentType, acc.normalized);
					}
				}
			}
		}
		applySparse(acc, out, false);
		return out;
	}

	private function readAccessorInt(index:Int):Array<Int> {
		if (index < 0 || index >= accessors.length)
			return [];
		var acc = accessors[index];
		var out = new Array<Int>();
		out.resize(acc.count * acc.numComponents);
		for (i in 0...out.length)
			out[i] = 0;
		var compSize = componentSize(acc.componentType);
		if (acc.bufferView >= 0) {
			var view = bufferViews[acc.bufferView];
			var bytes = viewBytes(acc.bufferView);
			if (bytes != null && view != null) {
				var stride = view.byteStride > 0 ? view.byteStride : compSize * acc.numComponents;
				var start = view.byteOffset + acc.byteOffset;
				for (i in 0...acc.count) {
					var base = start + i * stride;
					for (c in 0...acc.numComponents) {
						var pos = base + c * compSize;
						if (pos + compSize <= bytes.length)
							out[i * acc.numComponents + c] = Std.int(readComponent(bytes, pos, acc.componentType, false));
					}
				}
			}
		}
		if (acc.sparseCount > 0)
			applySparseInt(acc, out);
		return out;
	}

	private function applySparse(acc:GltfAccessor, out:Array<Float>, asInt:Bool):Void {
		if (acc.sparseCount <= 0 || acc.sparseIdxView < 0 || acc.sparseValView < 0)
			return;
		var idxBytes = viewBytes(acc.sparseIdxView);
		var valBytes = viewBytes(acc.sparseValView);
		var idxView = bufferViews[acc.sparseIdxView];
		var valView = bufferViews[acc.sparseValView];
		if (idxBytes == null || valBytes == null || idxView == null || valView == null)
			return;
		var idxCompSize = componentSize(acc.sparseIdxComponentType);
		var valCompSize = componentSize(acc.componentType);
		var idxStart = idxView.byteOffset + acc.sparseIdxOffset;
		var valStart = valView.byteOffset + acc.sparseValOffset;
		for (s in 0...acc.sparseCount) {
			var idxPos = idxStart + s * idxCompSize;
			if (idxPos + idxCompSize > idxBytes.length)
				break;
			var elem = Std.int(readComponent(idxBytes, idxPos, acc.sparseIdxComponentType, false));
			if (elem < 0 || elem >= acc.count)
				continue;
			for (c in 0...acc.numComponents) {
				var pos = valStart + (s * acc.numComponents + c) * valCompSize;
				if (pos + valCompSize <= valBytes.length)
					out[elem * acc.numComponents + c] = readComponent(valBytes, pos, acc.componentType, acc.normalized);
			}
		}
	}

	private function applySparseInt(acc:GltfAccessor, out:Array<Int>):Void {
		if (acc.sparseCount <= 0 || acc.sparseIdxView < 0 || acc.sparseValView < 0)
			return;
		var idxBytes = viewBytes(acc.sparseIdxView);
		var valBytes = viewBytes(acc.sparseValView);
		var idxView = bufferViews[acc.sparseIdxView];
		var valView = bufferViews[acc.sparseValView];
		if (idxBytes == null || valBytes == null || idxView == null || valView == null)
			return;
		var idxCompSize = componentSize(acc.sparseIdxComponentType);
		var valCompSize = componentSize(acc.componentType);
		var idxStart = idxView.byteOffset + acc.sparseIdxOffset;
		var valStart = valView.byteOffset + acc.sparseValOffset;
		for (s in 0...acc.sparseCount) {
			var idxPos = idxStart + s * idxCompSize;
			if (idxPos + idxCompSize > idxBytes.length)
				break;
			var elem = Std.int(readComponent(idxBytes, idxPos, acc.sparseIdxComponentType, false));
			if (elem < 0 || elem >= acc.count)
				continue;
			for (c in 0...acc.numComponents) {
				var pos = valStart + (s * acc.numComponents + c) * valCompSize;
				if (pos + valCompSize <= valBytes.length)
					out[elem * acc.numComponents + c] = Std.int(readComponent(valBytes, pos, acc.componentType, acc.normalized));
			}
		}
	}

	// --- static helpers ---

	private static inline function componentSize(componentType:Int):Int {
		return switch (componentType) {
			case 5120, 5121: 1;
			case 5122, 5123: 2;
			case 5125, 5126: 4;
			default: 4;
		}
	}

	private static function componentCount(type:String):Int {
		return switch (type) {
			case 'SCALAR': 1;
			case 'VEC2': 2;
			case 'VEC3': 3;
			case 'VEC4': 4;
			case 'MAT2': 4;
			case 'MAT3': 9;
			case 'MAT4': 16;
			default: 1;
		}
	}

	private static function readComponent(bytes:Bytes, pos:Int, componentType:Int, normalized:Bool):Float {
		if (pos < 0 || pos >= bytes.length)
			return 0;
		switch (componentType) {
			case 5120: // BYTE
				var v = bytes.get(pos);
				if (v > 127)
					v -= 256;
				return normalized ? Math.max(v / 127.0, -1.0) : v;
			case 5121: // UNSIGNED_BYTE
				var v = bytes.get(pos);
				return normalized ? v / 255.0 : v;
			case 5122: // SHORT
				var v = bytes.get(pos) | (bytes.get(pos + 1) << 8);
				if (v > 32767)
					v -= 65536;
				return normalized ? Math.max(v / 32767.0, -1.0) : v;
			case 5123: // UNSIGNED_SHORT
				var v = bytes.get(pos) | (bytes.get(pos + 1) << 8);
				return normalized ? v / 65535.0 : v;
			case 5125: // UNSIGNED_INT
				var v = readU32(bytes, pos);
				return normalized ? v / 4294967295.0 : v;
			case 5126: // FLOAT
				return readFloatLE(bytes, pos);
			default:
				return 0;
		}
	}

	private static inline function readFloatLE(bytes:Bytes, pos:Int):Float {
		var i = bytes.get(pos) | (bytes.get(pos + 1) << 8) | (bytes.get(pos + 2) << 16) | (bytes.get(pos + 3) << 24);
		return FPHelper.i32ToFloat(i);
	}

	private static inline function readU32(bytes:Bytes, pos:Int):Int {
		return bytes.get(pos) | (bytes.get(pos + 1) << 8) | (bytes.get(pos + 2) << 16) | (bytes.get(pos + 3) << 24);
	}

	private static inline function getField(obj:Dynamic, name:String):Dynamic {
		if (obj == null)
			return null;
		return Reflect.field(obj, name);
	}

	private static inline function asArray(v:Dynamic):Array<Dynamic> {
		return v == null ? [] : cast v;
	}

	private static inline function asFloat(v:Dynamic, def:Float = 0):Float {
		if (v == null)
			return def;
		return v * 1.0;
	}

	private static inline function asInt(v:Dynamic, def:Int = 0):Int {
		if (v == null)
			return def;
		return Std.int(v);
	}

	private static inline function asString(v:Dynamic, def:String = ''):String {
		if (v == null)
			return def;
		return Std.string(v);
	}

	private static inline function asBool(v:Dynamic, def:Bool = false):Bool {
		if (v == null)
			return def;
		return cast v;
	}

	private static function readNumberArray(v:Dynamic, def:Array<Float>, count:Int):Array<Float> {
		var out = def.copy();
		if (v == null)
			return out;
		var arr = asArray(v);
		for (i in 0...Std.int(Math.min(count, arr.length)))
			out[i] = asFloat(arr[i], out[i]);
		return out;
	}
}
