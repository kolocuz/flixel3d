package flixel3d.loaders;

import haxe.io.Bytes;
import openfl.Assets;

/**
 * Shared helpers for model loaders: resolving asset/file paths and reading bytes.
 */
class LoaderUtils {
	/**
	 * Reads bytes by filesystem path (on sys targets) or by OpenFL asset key.
	 */
	public static function readBytes(source:String):Bytes {
		var bytes:Bytes = null;
		#if sys
		if (sys.FileSystem.exists(source))
			bytes = sys.io.File.getBytes(source);
		#end
		if (bytes == null)
			bytes = Assets.getBytes(source);
		if (bytes == null)
			throw 'Could not load model data from "$source"';
		return bytes;
	}

	/**
	 * Reads text by filesystem path (on sys targets) or by OpenFL asset key.
	 */
	public static function readText(source:String):String {
		var text:String = null;
		#if sys
		if (sys.FileSystem.exists(source))
			text = sys.io.File.getContent(source);
		#end
		if (text == null)
			text = Assets.getText(source);
		if (text == null)
			throw 'Could not load text data from "$source"';
		return text;
	}

	/**
	 * Resolves an URI relative to the directory of the model file, then falls back
	 * to reading the URI directly as an asset key / filesystem path.
	 */
	public static function resolvePath(baseDir:String, uri:String):String {
		if (uri == null || uri.length == 0)
			return uri;
		if (uri.indexOf("http://") == 0 || uri.indexOf("https://") == 0 || uri.indexOf("data:") == 0)
			return uri;
		if (baseDir != null && baseDir.length > 0 && uri.charAt(0) != '/') {
			var joined = baseDir + "/" + uri;
			#if sys
			if (sys.FileSystem.exists(joined))
				return joined;
			#end
			if (Assets.exists(joined))
				return joined;
		}
		return uri;
	}

	public static function readBytesResolved(baseDir:String, uri:String):Bytes {
		if (uri == null)
			throw "Missing model resource URI";
		if (uri.indexOf("http://") == 0 || uri.indexOf("https://") == 0)
			throw 'Remote resources are not supported: "$uri"';
		return readBytes(resolvePath(baseDir, uri));
	}

	public static function readTextResolved(baseDir:String, uri:String):String {
		if (uri == null)
			throw "Missing model resource URI";
		if (uri.indexOf("http://") == 0 || uri.indexOf("https://") == 0)
			throw 'Remote resources are not supported: "$uri"';
		return readText(resolvePath(baseDir, uri));
	}
}
