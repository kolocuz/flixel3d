package flixel3d.skeletal;

import flixel3d.Flx3DMesh;
import lime.utils.Float32Array;

/**
 * One node of a glTF scene hierarchy.
 * Translation, rotation and scale are kept in glTF space.
 */
typedef SkelNode = {
	var name:String;
	var parent:Int;
	var children:Array<Int>;
	var translation:Array<Float>;
	var rotation:Array<Float>;
	var scale:Array<Float>;
	var matrix:Array<Float>;
}

/**
 * Skin data: joint node indices and inverse bind matrices (16 floats per joint, column-major).
 */
typedef SkelSkin = {
	var joints:Array<Int>;
	var inverseBind:Array<Float>;
}

/**
 * Animation track for one node property (translation, rotation or scale).
 * Values are flattened: 3 floats per key for translation/scale, 4 for rotation.
 */
typedef SkelTrack = {
	var node:Int;
	var path:String;
	var times:Array<Float>;
	var values:Array<Float>;
	var interpolation:String;
}

typedef SkelAnimation = {
	var name:String;
	var tracks:Array<SkelTrack>;
	var duration:Float;
}

/**
 * Links a mesh geometry to its skin and per-vertex joint/weight attributes.
 * Base vertex data is stored in flixel coordinate space (x, -y, z).
 */
typedef SkelBinding = {
	var mesh:Flx3DMesh;
	var skinIndex:Int;
	var baseVertexData:Array<Float>;
	var joints:Array<Int>; // 4 skin-local joints per vertex
	var weights:Array<Float>; // 4 weights per vertex
	var vertexCount:Int;
}

/**
 * Per-skin bone matrices ready to be uploaded to the vertex shader (column-major, 16 floats per joint).
 */
typedef MeshSkinningData = {
	var boneMatrices:Float32Array;
	var boneCount:Int;
}
