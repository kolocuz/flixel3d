package flixel3d.skeletal;

import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GL;

/**
 * Capability helpers for choosing between GPU and CPU skeletal skinning.
 */
class SkinningSupport {
	/**
	 * Hard upper bound of `uBoneMatrices` in the default shader.
	 */
	public static inline var MAX_GPU_BONES:Int = 64;

	/**
	 * Vertex uniform vectors kept free for the regular scene/camera/material uniforms.
	 */
	public static inline var RESERVED_VERTEX_UNIFORM_VECTORS:Int = 20;

	/**
	 * Returns how many bone matrices the current GL context can hold in the vertex shader.
	 * Returns 0 when GPU skinning is unavailable.
	 */
	public static function getMaxGPUBones(?gl:WebGLRenderContext):Int {
		if (gl == null)
			return 0;
		var maxVectors:Int = 0;
		try {
			maxVectors = cast gl.getParameter(GL.MAX_VERTEX_UNIFORM_VECTORS);
		} catch (e:Dynamic) {
			return 0;
		}
		if (maxVectors <= RESERVED_VERTEX_UNIFORM_VECTORS)
			return 0;
		var bones = Math.floor((maxVectors - RESERVED_VERTEX_UNIFORM_VECTORS) / 4);
		if (bones > MAX_GPU_BONES)
			bones = MAX_GPU_BONES;
		if (bones < 0)
			bones = 0;
		return bones;
	}
}
