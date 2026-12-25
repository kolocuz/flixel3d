package flixel3d;

import flixel3d.Flx3DGeometry;
import flixel3d.Flx3DMesh;
import flixel3d.internal.Flx3DContext;
import flixel3d.skeletal.SkeletalData;
import flixel3d.skeletal.SkeletalMath;
import flixel3d.skeletal.SkinningMode;
import flixel3d.skeletal.SkinningSupport;
import lime.utils.Float32Array;

/**
 * A Flx3DModel with hybrid GPU/CPU skinning and glTF node animation support.
 *
 * The loader fills `nodes`, `skins`, `bindings` and `animations` through `setupSkeleton()`.
 * With `skinningMode = AUTO` the model uses vertex-shader skinning when the GL context has
 * enough vertex uniform vectors for the skin, and falls back to CPU vertex deformation otherwise.
 */
class Flx3DSkeletalModel extends Flx3DModel {
	public var nodes:Array<SkelNode> = [];
	public var skins:Array<SkelSkin> = [];
	public var bindings:Array<SkelBinding> = [];
	public var animations:Map<String, SkelAnimation> = new Map();
	public var animationNames:Array<String> = [];

	public var currentAnimation:String = null;
	public var loop:Bool = true;
	public var playing:Bool = false;
	public var speed:Float = 1.0;
	public var animationTime:Float = 0;
	public var animationDuration:Float = 0;

	/**
	 * Requested skinning backend. `AUTO` uses GPU when available and falls back to CPU.
	 */
	public var skinningMode:SkinningMode = SkinningMode.AUTO;

	/**
	 * Backend actually used by the last pose update.
	 */
	public var activeSkinningMode(default, null):SkinningMode = SkinningMode.CPU;

	/**
	 * True when the current GL context and this model's skins can be skinned on the GPU.
	 */
	public var gpuSkinningAvailable(get, null):Bool;

	private var _tracksDirty:Bool = true;
	private var _gpuBoneMatrices:Array<Float32Array> = [];
	private var _gpuBoneCounts:Array<Int> = [];
	private var _waitingForGl:Bool = false;

	public function new(x:Float = 0, y:Float = 0, z:Float = 0) {
		super(x, y, z);
	}

	/**
	 * Called by GltfLoader once all parts of the model are parsed.
	 */
	public function setupSkeleton(nodes:Array<SkelNode>, skins:Array<SkelSkin>, bindings:Array<SkelBinding>, animations:Map<String, SkelAnimation>,
			animationNames:Array<String>):Void {
		this.nodes = nodes;
		this.skins = skins;
		this.bindings = bindings;
		this.animations = animations;
		this.animationNames = animationNames;
		_tracksDirty = true;
		if (animationNames.length > 0) {
			currentAnimation = animationNames[0];
			var anim = animations.get(currentAnimation);
			if (anim != null)
				animationDuration = anim.duration;
		}
		activeSkinningMode = SkinningMode.CPU;
		refreshSkinningBackend(true);
	}

	@:dox(hide) public function get_gpuSkinningAvailable():Bool {
		return canUseGpuSkinning();
	}

	/**
	 * Returns true when GPU skinning can be used for this model right now.
	 */
	public function canUseGpuSkinning():Bool {
		if (skins == null || skins.length == 0 || bindings == null || bindings.length == 0)
			return false;
		var gl = Flx3DContext.gl;
		if (gl == null)
			return false;
		var maxBones = SkinningSupport.getMaxGPUBones(gl);
		if (maxBones <= 0)
			return false;
		for (skin in skins) {
			if (skin == null || skin.joints == null || skin.joints.length > maxBones)
				return false;
		}
		for (binding in bindings) {
			if (binding == null)
				continue;
			if (binding.skinIndex < 0 || binding.skinIndex >= skins.length)
				return false;
			if (binding.mesh != null && binding.mesh.data != null) {
				var geom = binding.mesh.data;
				if (geom.jointOffset < 0 || geom.weightOffset < 0)
					return false;
			}
		}
		return true;
	}

	/**
	 * Selects a skinning backend and immediately applies the current pose with it.
	 * `GPU` falls back to CPU when the context or skin layout cannot support it.
	 */
	public function setSkinningMode(mode:SkinningMode):Void {
		skinningMode = mode;
		refreshSkinningBackend();
	}

	/**
	 * Re-evaluates the active skinning backend. Safe to call at any time.
	 */
	public function refreshSkinningBackend(force:Bool = false):Void {
		_waitingForGl = skinningMode != SkinningMode.CPU && Flx3DContext.gl == null;
		var desired = (skinningMode != SkinningMode.CPU && canUseGpuSkinning()) ? SkinningMode.GPU : SkinningMode.CPU;
		if (!force && desired == activeSkinningMode)
			return;
		activeSkinningMode = desired;
		_gpuBoneMatrices = [];
		_gpuBoneCounts = [];
		if (desired == SkinningMode.GPU) {
			// restore rest vertex data in case CPU skinning modified shared buffers
			for (binding in bindings) {
				if (binding != null && binding.mesh != null && binding.mesh.data != null)
					binding.mesh.data.updateVertexData(binding.baseVertexData);
			}
		}
		applyPose(animationTime);
	}

	/**
	 * Returns GPU bone matrices for the mesh, or null when the mesh should use its CPU-deformed buffer.
	 */
	public function getMeshSkinning(mesh:Flx3DMesh):MeshSkinningData {
		if (mesh == null)
			return null;
		if (skinningMode == SkinningMode.AUTO && activeSkinningMode == SkinningMode.CPU && _waitingForGl && Flx3DContext.gl != null)
			refreshSkinningBackend();
		if (activeSkinningMode != SkinningMode.GPU)
			return null;
		for (binding in bindings) {
			if (binding != null && binding.mesh == mesh) {
				var si = binding.skinIndex;
				if (si < 0 || si >= _gpuBoneMatrices.length)
					return null;
				var mats = _gpuBoneMatrices[si];
				if (mats == null || mats.length == 0)
					return null;
				return {boneMatrices: mats, boneCount: _gpuBoneCounts[si]};
			}
		}
		return null;
	}

	/**
	 * Starts playing a clip by name. Passing null/empty plays the first clip.
	 * Returns false if the clip does not exist.
	 */
	public function playAnimation(?name:String, loop:Bool = true):Bool {
		if (name == null || name == '') {
			if (animationNames.length == 0)
				return false;
			name = animationNames[0];
		}
		if (!animations.exists(name))
			return false;
		currentAnimation = name;
		this.loop = loop;
		animationTime = 0;
		var anim = animations.get(name);
		animationDuration = anim != null ? anim.duration : 0;
		playing = true;
		applyPose(animationTime);
		return true;
	}

	public function copySkeleton(other:Flx3DSkeletalModel):Void {
		if (other == null)
			return;
		nodes = other.nodes;
		skins = other.skins;
		bindings = other.bindings;
		animations = other.animations;
		animationNames = other.animationNames;
		currentAnimation = other.currentAnimation;
		loop = other.loop;
		playing = other.playing;
		speed = other.speed;
		animationTime = other.animationTime;
		animationDuration = other.animationDuration;
		skinningMode = other.skinningMode;
		activeSkinningMode = SkinningMode.CPU;
		_tracksDirty = true;
		refreshSkinningBackend(true);
	}

	public function stopAnimation():Void {
		playing = false;
	}

	public override function update(elapsed:Float) {
		super.update(elapsed);
		if (nodes.length == 0 || skins.length == 0)
			return;

		if (playing && currentAnimation != null) {
			var anim = animations.get(currentAnimation);
			if (anim != null) {
				animationDuration = anim.duration;
				animationTime += elapsed * speed;
				if (anim.duration <= 0) {
					animationTime = 0;
				} else if (loop) {
					animationTime %= anim.duration;
				} else if (animationTime >= anim.duration) {
					animationTime = anim.duration;
					playing = false;
				}
			}
		} else if (!playing) {
			// rest pose: keep current pose stable, no need to reskin every frame
			if (!_tracksDirty)
				return;
		}
		_tracksDirty = false;
		applyPose(animationTime);
	}

	private function getPose(time:Float, outMatrices:Array<Array<Float>>):Void {
		var count = nodes.length;
		var translation:Array<Array<Float>> = [];
		var rotation:Array<Array<Float>> = [];
		var scale:Array<Array<Float>> = [];
		translation.resize(count);
		rotation.resize(count);
		scale.resize(count);
		for (i in 0...count) {
			var n = nodes[i];
			translation[i] = n.translation.copy();
			rotation[i] = n.rotation.copy();
			scale[i] = n.scale.copy();
		}

		if (currentAnimation != null && animations.exists(currentAnimation)) {
			var anim = animations.get(currentAnimation);
			if (anim != null) {
				for (track in anim.tracks) {
					if (track.node < 0 || track.node >= count)
						continue;
					switch (track.path) {
						case 'translation':
							var v = sampleVec3(track, time);
							if (v != null)
								translation[track.node] = v;
						case 'rotation':
							var v = sampleVec4(track, time);
							if (v != null)
								rotation[track.node] = v;
						case 'scale':
							var v = sampleVec3(track, time);
							if (v != null)
								scale[track.node] = v;
						default:
					}
				}
			}
		}

		var computed:Array<Array<Float>> = [];
		computed.resize(count);
		var self = this;
		function compute(i:Int):Array<Float> {
			if (computed[i] != null)
				return computed[i];
			var n = nodes[i];
			var local:Array<Float>;
			if (n.matrix != null && n.matrix.length == 16) {
				local = n.matrix;
			} else {
				local = SkeletalMath.fromTRS(translation[i], rotation[i], scale[i]);
			}
			var result:Array<Float>;
			if (n.parent >= 0 && n.parent < count) {
				var parentM = compute(n.parent);
				result = SkeletalMath.multiply(parentM, local);
			} else {
				result = local;
			}
			computed[i] = result;
			outMatrices[i] = result;
			return result;
		}
		for (i in 0...count)
			compute(i);
	}

	private function sampleTrackKeyIndex(track:SkelTrack, time:Float):Int {
		var times = track.times;
		if (times == null || times.length == 0)
			return -1;
		if (time <= times[0])
			return 0;
		var last = times.length - 1;
		if (time >= times[last])
			return last;
		var lo = 0;
		var hi = last;
		while (lo + 1 < hi) {
			var mid = (lo + hi) >> 1;
			if (times[mid] <= time)
				lo = mid;
			else
				hi = mid;
		}
		return lo;
	}

	private function sampleRaw(track:SkelTrack, time:Float, comps:Int, out:Array<Float>):Bool {
		var times = track.times;
		var values = track.values;
		if (times == null || times.length == 0 || values == null)
			return false;
		var cubic = track.interpolation == 'CUBICSPLINE';
		var perKey = cubic ? comps * 3 : comps;
		var idx = sampleTrackKeyIndex(track, time);
		if (idx < 0)
			return false;
		var last = times.length - 1;
		var valueOffset = cubic ? comps : 0; // value is the middle element for CUBICSPLINE
		var baseA = idx * perKey + valueOffset;
		if (track.interpolation == 'STEP' || idx == last) {
			for (c in 0...comps)
				out[c] = values[baseA + c];
			return true;
		}
		var t0 = times[idx];
		var t1 = times[idx + 1];
		var factor = t1 > t0 ? (time - t0) / (t1 - t0) : 0.0;
		if (factor < 0)
			factor = 0;
		if (factor > 1)
			factor = 1;
		var baseB = (idx + 1) * perKey + valueOffset;
		if (!cubic) {
			for (c in 0...comps)
				out[c] = values[baseA + c] * (1 - factor) + values[baseB + c] * factor;
			return true;
		}
		// Hermite interpolation for CUBICSPLINE
		var dt = t1 - t0;
		var inTanA = idx * perKey;
		var outTanA = idx * perKey + comps * 2;
		var inTanB = (idx + 1) * perKey;
		var outTanB = (idx + 1) * perKey + comps * 2;
		var f2 = factor * factor;
		var f3 = f2 * factor;
		var h00 = 2 * f3 - 3 * f2 + 1;
		var h10 = f3 - 2 * f2 + factor;
		var h01 = -2 * f3 + 3 * f2;
		var h11 = f3 - f2;
		for (c in 0...comps) {
			var p0 = values[baseA + c];
			var p1 = values[baseB + c];
			var m0 = values[outTanA + c];
			var m1 = values[inTanB + c];
			out[c] = h00 * p0 + h10 * dt * m0 + h01 * p1 + h11 * dt * m1;
		}
		return true;
	}

	private function sampleVec3(track:SkelTrack, time:Float):Array<Float> {
		var tmp = [0.0, 0.0, 0.0];
		if (!sampleRaw(track, time, 3, tmp))
			return null;
		return tmp;
	}

	private function sampleVec4(track:SkelTrack, time:Float):Array<Float> {
		var tmp = [0.0, 0.0, 0.0, 1.0];
		if (!sampleRaw(track, time, 4, tmp))
			return null;
		var len = Math.sqrt(tmp[0] * tmp[0] + tmp[1] * tmp[1] + tmp[2] * tmp[2] + tmp[3] * tmp[3]);
		if (len > 0.000001) {
			tmp[0] /= len;
			tmp[1] /= len;
			tmp[2] /= len;
			tmp[3] /= len;
		}
		return tmp;
	}

	private function applyPose(time:Float):Void {
		if (nodes.length == 0 || skins.length == 0)
			return;
		var globals:Array<Array<Float>> = [];
		globals.resize(nodes.length);
		getPose(time, globals);

		// Precompute bone matrices for every skin: globalJoint * inverseBind (column-major, glTF space)
		var skinBones:Array<Array<Array<Float>>> = [];
		skinBones.resize(skins.length);
		for (si in 0...skins.length) {
			var skin = skins[si];
			var mats:Array<Array<Float>> = [];
			var jointCount = skin.joints.length;
			mats.resize(jointCount);
			for (j in 0...jointCount) {
				var nodeIndex = skin.joints[j];
				var global = (nodeIndex >= 0 && nodeIndex < globals.length) ? globals[nodeIndex] : SkeletalMath.identity();
				var inv = getInverseBind(skin, j);
				mats[j] = SkeletalMath.multiply(global, inv);
			}
			skinBones[si] = mats;
		}

		if (activeSkinningMode == SkinningMode.GPU) {
			_gpuBoneMatrices = [];
			_gpuBoneCounts = [];
			_gpuBoneMatrices.resize(skins.length);
			_gpuBoneCounts.resize(skins.length);
			for (si in 0...skins.length) {
				var mats = skinBones[si];
				if (mats == null) {
					_gpuBoneCounts[si] = 0;
					continue;
				}
				var count = mats.length;
				var data = new Float32Array(count * 16);
				for (j in 0...count) {
					var m = mats[j];
					if (m == null)
						continue;
					var offset = j * 16;
					for (k in 0...16)
						data[offset + k] = m[k];
				}
				_gpuBoneMatrices[si] = data;
				_gpuBoneCounts[si] = count;
			}
			return;
		}

		var p3 = [0.0, 0.0, 0.0];
		var n3 = [0.0, 0.0, 0.0];
		for (binding in bindings) {
			if (binding == null || binding.mesh == null || binding.mesh.data == null)
				continue;
			var geom = binding.mesh.data;
			var skinIndex = binding.skinIndex;
			if (skinIndex < 0 || skinIndex >= skinBones.length)
				continue;
			var boneMats = skinBones[skinIndex];
			var base = binding.baseVertexData;
			var outData = base.copy();
			var posByteOff = geom.positionOffset;
			var normByteOff = geom.normalOffset;
			if (posByteOff < 0)
				continue;
			var posOff = posByteOff >> 2;
			var normOff = normByteOff >= 0 ? (normByteOff >> 2) : -1;
			var stride = geom.vertexStride >> 2;
			if (stride <= 0)
				stride = 11;
			var vcount = binding.vertexCount;
			for (v in 0...vcount) {
				var baseIndex = v * stride;
				var px = base[baseIndex + posOff];
				var py = base[baseIndex + posOff + 1];
				var pz = base[baseIndex + posOff + 2];
				var gx = px;
				var gy = -py;
				var gz = pz;
				var sx = 0.0, sy = 0.0, sz = 0.0;
				for (k in 0...4) {
					var w = binding.weights[v * 4 + k];
					if (w == 0)
						continue;
					var jointIdx = binding.joints[v * 4 + k];
					if (jointIdx < 0 || jointIdx >= boneMats.length)
						continue;
					var m = boneMats[jointIdx];
					SkeletalMath.transformPoint(m, gx, gy, gz, p3);
					sx += p3[0] * w;
					sy += p3[1] * w;
					sz += p3[2] * w;
				}
				outData[baseIndex + posOff] = sx;
				outData[baseIndex + posOff + 1] = -sy;
				outData[baseIndex + posOff + 2] = sz;

				if (normOff >= 0) {
					var nx = base[baseIndex + normOff];
					var ny = base[baseIndex + normOff + 1];
					var nz = base[baseIndex + normOff + 2];
					var gnx = nx;
					var gny = -ny;
					var gnz = nz;
					var snx = 0.0, sny = 0.0, snz = 0.0;
					for (k in 0...4) {
						var w = binding.weights[v * 4 + k];
						if (w == 0)
							continue;
						var jointIdx = binding.joints[v * 4 + k];
						if (jointIdx < 0 || jointIdx >= boneMats.length)
							continue;
						var m = boneMats[jointIdx];
						SkeletalMath.transformDir(m, gnx, gny, gnz, n3);
						snx += n3[0] * w;
						sny += n3[1] * w;
						snz += n3[2] * w;
					}
					SkeletalMath.normalize(snx, sny, snz, n3);
					outData[baseIndex + normOff] = n3[0];
					outData[baseIndex + normOff + 1] = -n3[1];
					outData[baseIndex + normOff + 2] = n3[2];
				}
			}
			geom.updateVertexData(outData);
		}
	}

	private inline function getInverseBind(skin:SkelSkin, jointIndex:Int):Array<Float> {
		var inv = skin.inverseBind;
		if (inv == null || jointIndex * 16 + 16 > inv.length)
			return SkeletalMath.identity();
		var m = new Array<Float>();
		m.resize(16);
		for (i in 0...16)
			m[i] = inv[jointIndex * 16 + i];
		return m;
	}

	override function destroy() {
		_gpuBoneMatrices = null;
		_gpuBoneCounts = null;
		bindings = null;
		animations = null;
		animationNames = null;
		nodes = null;
		skins = null;
		super.destroy();
	}
}
