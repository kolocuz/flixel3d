package flixel3d.skeletal;

/**
 * Selects how skeletal meshes are deformed.
 * `AUTO` prefers GPU skinning when the GL context can support it and falls back to CPU otherwise.
 */
enum SkinningMode {
	AUTO;
	CPU;
	GPU;
}
