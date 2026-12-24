package flixel3d.system.frontEnds;

import flixel3d.Flx3DModel;
import flixel3d.system.Flx3DAssets;
import flixel3d.loaders.BaseLoader;
import flixel3d.loaders.ObjLoader;
import flixel3d.loaders.PlyLoader;
import flixel3d.loaders.StlLoader;
import flixel3d.loaders.GltfLoader;
import haxe.exceptions.NotImplementedException;
import haxe.io.Path;

class MeshFrontEnd {
	public function new() {}

	/**
	 * Caches specified FlxGraphic object.
	 *
	 * @param	graphic	FlxGraphic to store in the cache.
	 * @return	cached FlxGraphic object.
	 */
	/*public inline function addMeshes(mesh:Flx3DGeometry):Flx3DGeometry {
		_cache.set(mesh.key, mesh);
		return mesh;
	}*/
	/**
	 * Gets Flx3DGeometry object from this storage by specified key.
	 * @param	key	Key for Flx3DGeometry object (its name)
	 * @return	Flx3DGeometry with the key name, or null if there is no such object
	 */
	/*public inline function get(key:String):Flx3DGeometry {
		return _cache.get(key);
	}*/
	public static inline function getFormatFromExtension(path:String) {
		var ext = Path.extension(path);
		return switch (ext != null ? ext.toLowerCase() : '') {
			case 'obj': Flx3DMeshFormat.OBJ;
			case 'fbx': Flx3DMeshFormat.FBX;
			case 'gltf': Flx3DMeshFormat.GLTF;
			case 'glb': Flx3DMeshFormat.GLB;
			case 'ply': Flx3DMeshFormat.PLY;
			case 'stl': Flx3DMeshFormat.STL;
			default: Flx3DMeshFormat.RAW;
		}
	}

	public function load(source:String):Map<String, Flx3DMesh> {
		var format = getFormatFromExtension(source);
		switch (format) {
			case Flx3DMeshFormat.FBX:
				throw new NotImplementedException("FBX is a proprietary format and is not supported. Convert the model to glTF/GLB (.gltf/.glb, recommended), OBJ (.obj), PLY (.ply) or STL (.stl).");
			case Flx3DMeshFormat.GLTF, Flx3DMeshFormat.GLB:
				return loadModel(source).meshes;
			case Flx3DMeshFormat.OBJ, Flx3DMeshFormat.PLY, Flx3DMeshFormat.STL:
				var loader = getStaticLoader(format);
				var datas = loader.load(source);
				var meshes:Map<String, Flx3DMesh> = new Map<String, Flx3DMesh>();
				for (data in datas.keyValueIterator()) {
					meshes.set(data.key, new Flx3DMesh(data.value));
				}
				return meshes;
			default: throw new NotImplementedException("Unsupported model format. Supported open formats: glTF/GLB, OBJ, PLY, STL.");
		}
	}

	/**
	 * Loads a model from any supported open format and returns a ready Flx3DModel.
	 * Static meshes are wrapped into Flx3DModel; glTF/GLB with skins returns Flx3DSkeletalModel.
	 */
	public function loadModel(source:String):Flx3DModel {
		var format = getFormatFromExtension(source);
		switch (format) {
			case Flx3DMeshFormat.GLTF, Flx3DMeshFormat.GLB:
				return new GltfLoader().loadModel(source);
			case Flx3DMeshFormat.FBX:
				throw new NotImplementedException("FBX is a proprietary format and is not supported. Convert the model to glTF/GLB (.gltf/.glb, recommended), OBJ (.obj), PLY (.ply) or STL (.stl).");
			case Flx3DMeshFormat.OBJ, Flx3DMeshFormat.PLY, Flx3DMeshFormat.STL:
				var model = new Flx3DModel();
				model.meshes = load(source);
				return model;
			default: throw new NotImplementedException("Unsupported model format. Supported open formats: glTF/GLB, OBJ, PLY, STL.");
		}
	}

	private function getStaticLoader(format:Flx3DMeshFormat):BaseLoader {
		return switch (format) {
			case Flx3DMeshFormat.OBJ: new ObjLoader();
			case Flx3DMeshFormat.PLY: new PlyLoader();
			case Flx3DMeshFormat.STL: new StlLoader();
			default: throw new NotImplementedException("No static loader for this format.");
		}
	}
}
