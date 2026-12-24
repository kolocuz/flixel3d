package flixel3d.render;

import flixel.FlxG;
import flixel.util.FlxColor;
import openfl.display3D.textures.RectangleTexture;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLTexture;
import lime.graphics.opengl.GLUniformLocation;
import lime.graphics.WebGLRenderContext;
import flixel3d.internal.Flx3DContext;
import openfl.display.BitmapData;
import lime.graphics.opengl.GL;
import openfl.Lib;
#if (flixel >= "5.7.0")
import flixel.group.FlxContainer.FlxTypedContainer;
#else
import flixel3d.internal.compat.FlxContainer.FlxTypedContainer;
#end
import openfl.geom.Rectangle;
import flixel.FlxBasic;
import flixel.util.FlxSignal.FlxTypedSignal;
import flixel.util.FlxSort;
import flixel.util.FlxArrayUtil;
import flixel3d.Flx3DScene.IFlx3DScene;
import flixel3d.internal.Flx3DSceneContainer;
import flixel3d.math.Flx3DMath;
import flixel3d.Flx3DSkeletalModel;
import flixel3d.skeletal.SkeletalData;
import lime.utils.Float32Array;

private class ProgramLocations {
	public var program:GLProgram;
	public var uCameraPosition:Null<GLUniformLocation>;
	public var uViewSize:Null<GLUniformLocation>;
	public var uViewTransform:Null<GLUniformLocation>;
	public var uModelTransform:Null<GLUniformLocation>;
	public var uModelColor:Null<GLUniformLocation>;
	public var uFov:Null<GLUniformLocation>;
	public var uNear:Null<GLUniformLocation>;
	public var uFar:Null<GLUniformLocation>;
	public var uUseSkinning:Null<GLUniformLocation>;
	public var uBoneCount:Null<GLUniformLocation>;
	public var uBoneMatrices:Null<GLUniformLocation>;
	public var vPosition:Int;
	public var vColor:Int;
	public var vNormal:Int;
	public var vTexCoord:Int;
	public var vJoints:Int;
	public var vWeights:Int;

	public function new(gl:WebGLRenderContext, program:GLProgram) {
		this.program = program;
		uCameraPosition = gl.getUniformLocation(program, "uCameraPosition");
		uViewSize = gl.getUniformLocation(program, "uViewSize");
		uViewTransform = gl.getUniformLocation(program, "uViewTransform");
		uModelTransform = gl.getUniformLocation(program, "uModelTransform");
		uModelColor = gl.getUniformLocation(program, "uModelColor");
		uFov = gl.getUniformLocation(program, "uFov");
		uNear = gl.getUniformLocation(program, "uNear");
		uFar = gl.getUniformLocation(program, "uFar");
		uUseSkinning = gl.getUniformLocation(program, "uUseSkinning");
		uBoneCount = gl.getUniformLocation(program, "uBoneCount");
		uBoneMatrices = gl.getUniformLocation(program, "uBoneMatrices[0]");
		if (uBoneMatrices == null)
			uBoneMatrices = gl.getUniformLocation(program, "uBoneMatrices");
		vPosition = gl.getAttribLocation(program, "vPosition");
		vColor = gl.getAttribLocation(program, "vColor");
		vNormal = gl.getAttribLocation(program, "vNormal");
		vTexCoord = gl.getAttribLocation(program, "vTexCoord");
		vJoints = gl.getAttribLocation(program, "vJoints");
		vWeights = gl.getAttribLocation(program, "vWeights");
	}
}

/**
 * Flx3DRenderBuffer is a BitmapData which a 3D scene is rendered onto.
 * This is the underlying framebuffer used by Flx3DScene, so it doesn't usually need to be instantiated manually outside of advanced use cases. 
 */
@:access(openfl.display3D.textures.TextureBase)
@:access(openfl.display3D.Context3D)
@:access(flixel3d.Flx3DGeometry)
@:access(flixel3d.shading.FlxMaterial)
@:access(flixel3d.shading.FlxShader3D)
@:access(flixel3d.Flx3DTexture)
@:access(flixel3d.Flx3DModel)
class Flx3DRenderBuffer extends BitmapData implements IFlx3DScene {
	// just some bullshit needed for the IFlx3DScene interface
	private var _camera3D:Flx3DCamera;
	private var _objects:Flx3DSceneContainer;
	private var _bgColor:FlxColor = 0x00000000;

	/**
	 * The 3D scene's clear colour.
	 */
	public var bgColor(get, set):FlxColor;

	@:dox(hide) public function get_bgColor()
		return _bgColor;

	@:dox(hide) public function set_bgColor(value:FlxColor)
		return _bgColor = value;

	/**
	 * The 3D scene's camera.
	 */
	public var camera3D(get, set):Flx3DCamera;

	@:dox(hide) public function get_camera3D()
		return _camera3D;

	@:dox(hide) public function set_camera3D(value:Flx3DCamera)
		return _camera3D = value;

	/**
	 * An FlxContainer containing all of the objects in the scene. (Dev note: should this be renamed?)
	 */
	public var objects(get, null):Flx3DSceneContainer;

	@:dox(hide) public function get_objects()
		return _objects;

	private var __renderTarget:RectangleTexture;
	private var capabilities:Array<Int>;
	private var depthFunc:Int;
	private var _renderQueue:Array<Flx3DModel>;
	private var _programLocations:Array<ProgramLocations>;

	/**
	 * Enables backface culling for rendered triangles.
	 */
	public var cullFace:Bool = false;

	/**
	 * Enables conservative bounding-sphere frustum culling.
	 */
	public var frustumCulling:Bool = true;

	/**
	 * Sorts models back-to-front before rendering for transparent materials.
	 */
	public var sortTransparent:Bool = true;

	private static function transformRow(x:Float, y:Float, z:Float, w:Float, m:Float32Array, out:Array<Float>):Void {
		out[0] = x * m[0] + y * m[4] + z * m[8] + w * m[12];
		out[1] = x * m[1] + y * m[5] + z * m[9] + w * m[13];
		out[2] = x * m[2] + y * m[6] + z * m[10] + w * m[14];
		out[3] = x * m[3] + y * m[7] + z * m[11] + w * m[15];
	}

	/**
	 * @param   width   	Desired width of the framebuffer.
	 * @param   height   	Desired height of the framebuffer.
	 * @param   maxSize  	Maximum amount of members allowed in the objects group.
	 */
	public function new(width:Int, height:Int, maxSize:Int = 0) {
		if (width <= 0)
			width = FlxG.width;
		if (height <= 0)
			height = FlxG.height;
		super(width, height, true, 0);
		readable = false;
		image = null;
		resize(width, height);

		var gl = Flx3DContext.gl;
		capabilities = [gl.BLEND, gl.DEPTH_TEST];
		depthFunc = gl.LESS;

		_objects = new Flx3DSceneContainer(this, maxSize);
		_renderQueue = new Array<Flx3DModel>();
		_programLocations = new Array<ProgramLocations>();

		camera3D = new Flx3DCamera();
	}

	/**
	 * Changes the size of the view.
	 */
	public function resize(width:Int, height:Int) {
		if (width <= 0)
			width = FlxG.width;
		if (height <= 0)
			height = FlxG.height;

		var gl = Flx3DContext.gl;
		if (gl != null) {
			var maxSize:Int = gl.getParameter(gl.MAX_TEXTURE_SIZE);
			if (maxSize > 0) {
				if (width > maxSize)
					width = maxSize;
				if (height > maxSize)
					height = maxSize;
			}
		}

		if (__texture != null) {
			__texture.dispose();
			__texture = null;
		}

		var ctx = Flx3DContext.context3D;
		__texture = ctx.createRectangleTexture(width, height, BGRA, true);
		__textureContext = __texture.__textureContext;

		this.width = width;
		this.height = height;

		rect = new Rectangle(0, 0, width, height);

		__textureWidth = width;
		__textureHeight = height;
	}

	public function addToRenderQueue(model:Flx3DModel) {
		_renderQueue.push(model);
	}

	private function setRenderToTexture() {
		var ctx = Flx3DContext.context3D;
		ctx.setRenderToTexture(__texture);
	}

	private function flush() {
		var ctx = Flx3DContext.context3D;
		ctx.__flushGLFramebuffer();
		ctx.__flushGLViewport();
	}

	private function clearGL(gl:WebGLRenderContext, color:FlxColor) {
		gl.colorMask(true, true, true, true);
		gl.clearColor(color.redFloat, color.greenFloat, color.blueFloat, color.alphaFloat);
		gl.depthMask(true);
		gl.clearDepth(1);
		gl.stencilMask(0xFF);
		gl.clearStencil(0);
		gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT | gl.STENCIL_BUFFER_BIT);
	}

	private function setRenderToBackBuffer() {
		var ctx = Flx3DContext.context3D;
		ctx.setRenderToBackBuffer();
	}

	private function getLocations(gl:WebGLRenderContext, program:GLProgram):ProgramLocations {
		for (loc in _programLocations) {
			if (loc.program == program)
				return loc;
		}
		var loc = new ProgramLocations(gl, program);
		_programLocations.push(loc);
		return loc;
	}

	private function isMeshVisible(data:Flx3DGeometry, model:Flx3DModel, modelMatrix:Float32Array, camera:Flx3DCamera, viewMatrix:Float32Array, fovRad:Float, near:Float, far:Float):Bool {
		if (data == null || data.boundsRadius <= 0)
			return true;

		var p:Array<Float> = [0, 0, 0, 0];
		transformRow(data.boundsCenter[0], -data.boundsCenter[1], data.boundsCenter[2], 1, modelMatrix, p);
		transformRow(p[0] + camera.x, p[1] + camera.y, p[2] + camera.z, p[3], viewMatrix, p);

		var f = 1 / Math.tan(fovRad * 0.5);
		var aspect = width / Math.max(1, height);
		var zScale = -((far + near) / (far - near));
		var zTrans = -((2 * far * near) / (far - near));

		var cx = p[0] * (f / aspect);
		var cy = p[1] * f;
		var cz = p[2] * zScale + p[3] * zTrans;
		var cw = p[2] * -1;

		if (cw <= 0.0001)
			return true;

		var maxScale = Math.max(Math.abs(model.scale.x), Math.max(Math.abs(model.scale.y), Math.abs(model.scale.z)));
		if (maxScale <= 0)
			return true;
		var radius = data.boundsRadius * maxScale;

		var rX = radius * (f / aspect);
		var rY = radius * f;
		var rZ = radius * Math.abs(zScale) + radius * Math.abs(zTrans) / Math.max(cw, 0.0001);

		if (cx + rX < -cw || cx - rX > cw)
			return false;
		if (cy + rY < -cw || cy - rY > cw)
			return false;
		if (cz + rZ < -cw || cz - rZ > cw)
			return false;
		return true;
	}

	private function _renderModels(gl:WebGLRenderContext) {
		var camera = camera3D;
		var viewMatrix = camera.getTransformMatrix();
		var fov = Math.max(1, Math.min(179, camera.fov)) * Flx3DMath.DEG_TO_RAD;
		var near = Math.max(0.0001, camera.near);
		var far = Math.max(near + 0.001, camera.far);
		var enabledAttribs:Array<Int> = [];

		if (sortTransparent && _renderQueue.length > 1) {
			var camX = camera.x, camY = camera.y, camZ = camera.z;
			_renderQueue.sort(function(a, b) {
				var adx = a.x - camX, ady = a.y - camY, adz = a.z - camZ;
				var bdx = b.x - camX, bdy = b.y - camY, bdz = b.z - camZ;
				var da = adx * adx + ady * ady + adz * adz;
				var db = bdx * bdx + bdy * bdy + bdz * bdz;
				return da < db ? 1 : (da > db ? -1 : 0);
			});
		}

		for (model in _renderQueue) {
			var modelMatrix = model.getTransformMatrix();
			var modelColor = model.color;
			for (mesh in model.meshes) {
				if (mesh == null || mesh.data == null)
					continue;
				if (frustumCulling && !isMeshVisible(mesh.data, model, modelMatrix, camera, viewMatrix, fov, near, far))
					continue;
				var program = @:privateAccess mesh.material.applyGL(gl);
				var locs = getLocations(gl, program);

				if (locs.uCameraPosition != null)
					gl.uniform3f(locs.uCameraPosition, camera.x, camera.y, camera.z);
				if (locs.uViewSize != null)
					gl.uniform2f(locs.uViewSize, width, height);
				if (locs.uViewTransform != null)
					gl.uniformMatrix4fv(locs.uViewTransform, false, viewMatrix);
				if (locs.uModelTransform != null)
					gl.uniformMatrix4fv(locs.uModelTransform, false, modelMatrix);
				if (locs.uModelColor != null)
					gl.uniform4f(locs.uModelColor, modelColor.redFloat, modelColor.greenFloat, modelColor.blueFloat, modelColor.alphaFloat);
				if (locs.uFov != null)
					gl.uniform1f(locs.uFov, fov);
				if (locs.uNear != null)
					gl.uniform1f(locs.uNear, near);
				if (locs.uFar != null)
					gl.uniform1f(locs.uFar, far);

				var data = mesh.data;
				var stride = data.vertexStride > 0 ? data.vertexStride : 32;
				var posOffset = data.positionOffset >= 0 ? data.positionOffset : 0;
				var colorOffset = data.colorOffset >= 0 ? data.colorOffset : 12;
				var normalOffset = data.normalOffset;
				var texOffset = data.texCoordOffset >= 0 ? data.texCoordOffset : 24;
				var jointOffset = data.jointOffset;
				var weightOffset = data.weightOffset;

				var skinningData:MeshSkinningData = null;
				if (Std.isOfType(model, Flx3DSkeletalModel)) {
					var skeletalModel:Flx3DSkeletalModel = cast model;
					skinningData = skeletalModel.getMeshSkinning(mesh);
				}
				var gpuSkinning = skinningData != null
					&& locs.uUseSkinning != null
					&& locs.uBoneMatrices != null
					&& locs.vJoints >= 0
					&& locs.vWeights >= 0
					&& jointOffset >= 0
					&& weightOffset >= 0;
				if (locs.uUseSkinning != null)
					gl.uniform1f(locs.uUseSkinning, gpuSkinning ? 1.0 : 0.0);
				if (locs.uBoneCount != null)
					gl.uniform1i(locs.uBoneCount, gpuSkinning ? skinningData.boneCount : 0);
				if (gpuSkinning)
					gl.uniformMatrix4fv(locs.uBoneMatrices, false, skinningData.boneMatrices);

				// Vertex Buffer
				gl.bindBuffer(gl.ARRAY_BUFFER, data.__vertexBuffer);

				if (locs.vPosition >= 0) {
					gl.vertexAttribPointer(locs.vPosition, 3, gl.FLOAT, false, stride, posOffset);
					gl.enableVertexAttribArray(locs.vPosition);
					enabledAttribs.push(locs.vPosition);
				}
				if (locs.vColor >= 0) {
					gl.vertexAttribPointer(locs.vColor, 3, gl.FLOAT, false, stride, colorOffset);
					gl.enableVertexAttribArray(locs.vColor);
					enabledAttribs.push(locs.vColor);
				}
				if (locs.vNormal >= 0) {
					if (normalOffset >= 0) {
						gl.vertexAttribPointer(locs.vNormal, 3, gl.FLOAT, false, stride, normalOffset);
						gl.enableVertexAttribArray(locs.vNormal);
						enabledAttribs.push(locs.vNormal);
					} else {
						gl.vertexAttrib3f(locs.vNormal, 0, 0, 1);
						gl.disableVertexAttribArray(locs.vNormal);
					}
				}
				if (locs.vTexCoord >= 0) {
					gl.vertexAttribPointer(locs.vTexCoord, 2, gl.FLOAT, false, stride, texOffset);
					gl.enableVertexAttribArray(locs.vTexCoord);
					enabledAttribs.push(locs.vTexCoord);
				}
				if (locs.vJoints >= 0) {
					if (gpuSkinning && jointOffset >= 0) {
						gl.vertexAttribPointer(locs.vJoints, 4, gl.FLOAT, false, stride, jointOffset);
						gl.enableVertexAttribArray(locs.vJoints);
						enabledAttribs.push(locs.vJoints);
					} else {
						gl.vertexAttrib4f(locs.vJoints, 0, 0, 0, 0);
						gl.disableVertexAttribArray(locs.vJoints);
					}
				}
				if (locs.vWeights >= 0) {
					if (gpuSkinning && weightOffset >= 0) {
						gl.vertexAttribPointer(locs.vWeights, 4, gl.FLOAT, false, stride, weightOffset);
						gl.enableVertexAttribArray(locs.vWeights);
						enabledAttribs.push(locs.vWeights);
					} else {
						gl.vertexAttrib4f(locs.vWeights, 1, 0, 0, 0);
						gl.disableVertexAttribArray(locs.vWeights);
					}
				}

				// Draw to framebuffer
				gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, data.__elementBuffer);
				gl.drawElements(gl.TRIANGLES, data.__elementCount, data.usesUInt32Indices ? gl.UNSIGNED_INT : gl.UNSIGNED_SHORT, 0);
			}
		}

		for (attrib in enabledAttribs)
			gl.disableVertexAttribArray(attrib);
	}

	/**
	 * Renders the scene.
	 */
	public function render() {
		_objects.draw();

		var gl:WebGLRenderContext = Flx3DContext.gl;
		setRenderToTexture();
		flush();

		var preRenderCaps = [for (cap in capabilities) gl.isEnabled(cap)];
		var depthFuncOld:Int = cast gl.getParameter(gl.DEPTH_FUNC);
		var depthMaskOld:Bool = cast gl.getParameter(gl.DEPTH_WRITEMASK);
		var activeTextureOld:Int = cast gl.getParameter(gl.ACTIVE_TEXTURE);
		var textureOld:GLTexture = cast gl.getParameter(gl.TEXTURE_BINDING_2D);
		var arrayBufferOld:GLBuffer = cast gl.getParameter(gl.ARRAY_BUFFER_BINDING);
		var elementBufferOld:GLBuffer = cast gl.getParameter(gl.ELEMENT_ARRAY_BUFFER_BINDING);
		var programOld:GLProgram = cast gl.getParameter(gl.CURRENT_PROGRAM);
		var cullFaceOld:Bool = gl.isEnabled(gl.CULL_FACE);
		var cullFaceModeOld:Int = cast gl.getParameter(gl.CULL_FACE_MODE);

		for (cap in capabilities)
			gl.enable(cap);

		if (cullFace) {
			gl.enable(gl.CULL_FACE);
			gl.cullFace(gl.BACK);
		}

		gl.depthMask(false);
		gl.depthFunc(depthFunc);

		// Clear
		clearGL(gl, bgColor);

		_renderModels(gl);

		for (i in 0...capabilities.length) {
			var cap:Int = capabilities[i];
			var value:Bool = preRenderCaps[i];

			if (!value)
				gl.disable(cap);
		}

		if (cullFace)
			gl.cullFace(cullFaceModeOld);
		if (!cullFaceOld)
			gl.disable(gl.CULL_FACE);

		gl.depthMask(depthMaskOld);
		gl.depthFunc(depthFuncOld);
		gl.useProgram(programOld);
		gl.bindBuffer(gl.ARRAY_BUFFER, arrayBufferOld);
		gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, elementBufferOld);
		gl.activeTexture(activeTextureOld);
		gl.bindTexture(gl.TEXTURE_2D, textureOld);

		setRenderToBackBuffer();
		FlxArrayUtil.clearArray(_renderQueue);
	}

	public function update(elapsed:Float) {
		_objects.update(elapsed);
	}

	/**
	 * Frees memory that is used to store the Flx3DRenderBuffer object, as well as the 'objects' group.
	 */
	public override function dispose():Void {
		if (__texture != null) {
			__texture.dispose();
			__texture = null;
		}
		_objects.destroy();
		_programLocations = [];
		super.dispose();
	}
}
