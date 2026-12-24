package flixel3d;

import haxe.Exception;
import flixel3d.internal.Flx3DContext;
import lime.utils.UInt16Array;
import lime.utils.UInt32Array;
import lime.utils.Float32Array;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.WebGLRenderContext;
import lime.utils.ArrayBufferView;
import flixel.util.FlxDestroyUtil.IFlxDestroyable;

typedef VertexAttribute = {
	public var name:String;
	public var count:Int;
}

/**
 * `Flx3DGeometry` represents the geometry data used by `Flx3DMesh`.
 */
class Flx3DGeometry implements IFlxDestroyable {
	private var __elementBuffer:GLBuffer;
	private var __elementCount:UInt = 0;
	private var __vertexBuffer:GLBuffer;
	private var __vertexData:Array<Float> = null;
	private var __elementData:Array<UInt> = null;

	public var key:String = "";

	public var attributes:Array<VertexAttribute>;

	/**
	 * Size of one vertex in bytes (including all attributes).
	 */
	public var vertexStride(default, null):Int = 0;

	/**
	 * Byte offset of each attribute inside one vertex, or -1 when the attribute is absent.
	 */
	public var positionOffset(default, null):Int = -1;
	public var colorOffset(default, null):Int = -1;
	public var normalOffset(default, null):Int = -1;
	public var texCoordOffset(default, null):Int = -1;
	public var jointOffset(default, null):Int = -1;
	public var weightOffset(default, null):Int = -1;

	/**
	 * Local-space bounding sphere, used for frustum culling.
	 */
	public var boundsCenter(default, null):Array<Float> = [0, 0, 0];
	public var boundsRadius(default, null):Float = 0;

	public var useCount:Int = 0;

	public var persist:Bool = false;

	/**
	 * True when indices did not fit into 16 bits and an unsigned 32-bit element buffer is used.
	 */
	public var usesUInt32Indices(default, null):Bool = false;

	public function destroy() {
		var gl = Flx3DContext.gl;
		if (gl != null) {
			if (__vertexBuffer != null)
				gl.deleteBuffer(__vertexBuffer);
			if (__elementBuffer != null)
				gl.deleteBuffer(__elementBuffer);
		}
		__vertexBuffer = null;
		__elementBuffer = null;
		__elementCount = 0;
		__vertexData = null;
		__elementData = null;
		usesUInt32Indices = false;
		attributes = [];
		vertexStride = 0;
		positionOffset = colorOffset = normalOffset = texCoordOffset = jointOffset = weightOffset = -1;
		boundsRadius = 0;
		boundsCenter = [0, 0, 0];
	}

	public function new() {
		attributes = new Array<VertexAttribute>();
	}

	public function makeUnique():Flx3DGeometry {
		if (__vertexData == null || __elementData == null)
			throw new Exception("Cannot make geometry unique: no CPU-side vertex data is available.");
		var geom = fromArray(__vertexData, __elementData, attributes);
		geom.key = key;
		return geom;
	}

	/**
	 * Replaces CPU-side vertex data and updates the GPU vertex buffer in place.
	 * Used by CPU-skinned models every frame while an animation is active.
	 */
	public function updateVertexData(vertexData:Array<Float>):Void {
		if (vertexData == null)
			return;
		__vertexData = vertexData.copy();
		var gl:WebGLRenderContext = Flx3DContext.gl;
		if (gl != null && __vertexBuffer != null) {
			gl.bindBuffer(gl.ARRAY_BUFFER, __vertexBuffer);
			gl.bufferData(gl.ARRAY_BUFFER, __haxeArrayToFloat32Array(__vertexData), gl.DYNAMIC_DRAW);
		}
		__computeBounds();
	}

	public static function fromArray(vertexData:Array<Float>, elementData:Array<UInt>, attributes:Array<VertexAttribute>):Flx3DGeometry {
		if (vertexData == null || elementData == null)
			throw new Exception("Cannot create geometry: vertexData and elementData must not be null.");

		var mesh = new Flx3DGeometry();
		mesh.initLayout(vertexData, elementData, attributes);

		mesh.__vertexBuffer = __createArrayBuffer(__haxeArrayToFloat32Array(vertexData));
		var maxIndex:UInt = 0;
		for (idx in elementData) {
			if (idx > maxIndex)
				maxIndex = idx;
		}
		mesh.usesUInt32Indices = maxIndex > 65535;
		if (mesh.usesUInt32Indices)
			mesh.__elementBuffer = __createElementArrayBuffer(__haxeArrayToUInt32Array(elementData));
		else
			mesh.__elementBuffer = __createElementArrayBuffer(__haxeArrayToUInt16Array(elementData));
		mesh.__elementCount = cast elementData.length;
		mesh.__vertexData = vertexData.copy();
		mesh.__elementData = elementData.copy();
		mesh.__computeBounds();

		return mesh;
	}

	private function initLayout(vertexData:Array<Float>, elementData:Array<UInt>, providedAttributes:Array<VertexAttribute>):Void {
		var maxIndex:Int = -1;
		for (idx in elementData) {
			if (idx > maxIndex)
				maxIndex = cast idx;
		}
		var indexedVertices = maxIndex + 1;
		var floatsPerVertex:Int = 0;
		if (indexedVertices > 0 && vertexData.length % indexedVertices == 0)
			floatsPerVertex = Std.int(vertexData.length / indexedVertices);

		var layout:Array<VertexAttribute> = [];
		if (providedAttributes != null && providedAttributes.length > 0) {
			for (attr in providedAttributes)
				layout.push({name: attr.name, count: attr.count});
		} else if (floatsPerVertex == 11) {
			// vPosition(3), vColor(3), vNormal(3), vTexCoord(2)
			layout = [
				{name: "vPosition", count: 3},
				{name: "vColor", count: 3},
				{name: "vNormal", count: 3},
				{name: "vTexCoord", count: 2}
			];
		} else if (floatsPerVertex == 8) {
			// Legacy layout: vPosition(3), vColor(3), vTexCoord(2)
			layout = [
				{name: "vPosition", count: 3},
				{name: "vColor", count: 3},
				{name: "vTexCoord", count: 2}
			];
		} else if (floatsPerVertex > 0) {
			// Unknown layout without metadata: assume the legacy 8-float format if possible.
			layout = [
				{name: "vPosition", count: 3},
				{name: "vColor", count: 3},
				{name: "vTexCoord", count: 2}
			];
		} else {
			throw new Exception("Cannot create geometry: unable to determine vertex layout. Pass explicit attributes.");
		}

		var stride = 0;
		var expectedFloats = 0;
		for (attr in layout) {
			var name = attr.name.toLowerCase();
			var offset = stride;
			switch (name) {
				case "vposition", "position", "vertex", "aposition":
					positionOffset = offset;
				case "vcolor", "color", "acolor":
					colorOffset = offset;
				case "vnormal", "normal", "anormal":
					normalOffset = offset;
				case "vtexcoord", "texcoord", "uv", "atexcoord":
					texCoordOffset = offset;
				case "vjoints", "joints", "ajoints":
					jointOffset = offset;
				case "vweights", "weights", "aweights":
					weightOffset = offset;
			}
			stride += attr.count * 4;
			expectedFloats += attr.count;
		}

		if (floatsPerVertex > 0 && expectedFloats != floatsPerVertex)
			throw new Exception('Geometry attribute declaration has $expectedFloats floats per vertex, but the data uses $floatsPerVertex.');

		if (positionOffset < 0)
			throw new Exception("Geometry is missing a position attribute.");

		attributes = layout;
		vertexStride = stride;
	}

	private function __computeBounds():Void {
		if (positionOffset < 0 || vertexStride <= 0)
			return;
		var floatsPerVertex = Std.int(vertexStride / 4);
		if (floatsPerVertex <= 0 || __vertexData == null)
			return;
		var vertexCount = Std.int(__vertexData.length / floatsPerVertex);
		if (vertexCount <= 0)
			return;
		var posBase = Std.int(positionOffset / 4);
		var minX = Math.POSITIVE_INFINITY, minY = Math.POSITIVE_INFINITY, minZ = Math.POSITIVE_INFINITY;
		var maxX = Math.NEGATIVE_INFINITY, maxY = Math.NEGATIVE_INFINITY, maxZ = Math.NEGATIVE_INFINITY;
		for (i in 0...vertexCount) {
			var base = i * floatsPerVertex + posBase;
			var x = __vertexData[base];
			var y = __vertexData[base + 1];
			var z = __vertexData[base + 2];
			if (x < minX) minX = x;
			if (y < minY) minY = y;
			if (z < minZ) minZ = z;
			if (x > maxX) maxX = x;
			if (y > maxY) maxY = y;
			if (z > maxZ) maxZ = z;
		}
		var cx = (minX + maxX) * 0.5;
		var cy = (minY + maxY) * 0.5;
		var cz = (minZ + maxZ) * 0.5;
		var radius = 0.0;
		for (i in 0...vertexCount) {
			var base = i * floatsPerVertex + posBase;
			var dx = __vertexData[base] - cx;
			var dy = __vertexData[base + 1] - cy;
			var dz = __vertexData[base + 2] - cz;
			var distSq = dx * dx + dy * dy + dz * dz;
			if (distSq > radius)
				radius = distSq;
		}
		boundsCenter = [cx, cy, cz];
		boundsRadius = Math.sqrt(radius);
	}

	private static function __haxeArrayToFloat32Array(haxeArray:Array<Float>):Float32Array {
		var float32array = new Float32Array(haxeArray.length);
		for (i in 0...haxeArray.length) {
			float32array[i] = haxeArray[i];
		}
		return float32array;
	}

	private static function __haxeArrayToUInt16Array(haxeArray:Array<UInt>):UInt16Array {
		var uint16array = new UInt16Array(haxeArray.length);
		for (i in 0...haxeArray.length) {
			uint16array[i] = haxeArray[i];
		}
		return uint16array;
	}

	private static function __haxeArrayToUInt32Array(haxeArray:Array<UInt>):UInt32Array {
		var uint32array = new UInt32Array(haxeArray.length);
		for (i in 0...haxeArray.length) {
			uint32array[i] = haxeArray[i];
		}
		return uint32array;
	}

	private static function __createArrayBuffer(data:ArrayBufferView):GLBuffer {
		var gl:WebGLRenderContext = Flx3DContext.gl;
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
		gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
		return buffer;
	}

	private static function __createElementArrayBuffer(data:ArrayBufferView):GLBuffer {
		var gl:WebGLRenderContext = Flx3DContext.gl;
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, buffer);
		gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, data, gl.STATIC_DRAW);
		return buffer;
	}
}
