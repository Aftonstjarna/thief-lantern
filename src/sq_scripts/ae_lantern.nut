// Thief Lantern (ae_lantern.kpf)
// Clean-room portable streetlamp-head lantern with native dynamic lighting,
// stealth visibility scaling, underwater auto-dousing, flame relighting,
// and live MCM configuration. Pure Squirrel + DML (no native DLLs).

if ("g_AELanternOverlay" in getroottable() && g_AELanternOverlay != null) {
	try {
		DarkOverlay.RemoveHandler(g_AELanternOverlay);
	} catch (e) {}
	g_AELanternOverlay = null;
}

if ("g_AELanternBootstrap" in getroottable() && g_AELanternBootstrap != null) {
	try {
		DarkOverlay.RemoveHandler(g_AELanternBootstrap);
	} catch (e) {}
	g_AELanternBootstrap = null;
}

const AEL_PI = 3.141592653589793;
const AEL_TWO_PI = 6.283185307179586;
const AEL_DRAW_MS = 280.0;
const AEL_LUNGE_MS = 420.0;
const AEL_RELIGHT_REACH = 5.0;        // ~1.52 m in Dark Engine feet
const AEL_RELIGHT_AIM_COS = 0.90;     // ~25 deg aim cone
const AEL_BASE_RADIUS = 32.0;
const AEL_BASE_POWER = 165.0;
const AEL_FLAME_LOCAL_Z = -0.02;      // matches vhot[1] inside aelant.bin
const AEL_ITEM_ARCH = "AE_LanternItem";
const AEL_META_PLAYER = "M-AE_LanternPlayer";
const AEL_LIGHT_NAME = "AE_LanternLight";
const AEL_VIEW_NAME = "AE_LanternView";
const AEL_WICK_PREFIX = "AE_LantWick_";

// Handheld model presets: [modelName, uniformScale, flameOffsetZ]
g_AEL_Models <- [
	["aelant",  0.55, -0.011],
	["lantern", 0.50,  0.00],
	["roblant", 0.45,  0.02],
	["hlamp",   0.38, -0.04]
];

// Color presets: [hue, saturation]
g_AEL_Colors <- [
	[0.08, 0.78], // Warm Gold
	[0.10, 0.10], // Neutral White
	[0.58, 0.45], // Cool Moonlight
	[0.33, 0.65]  // Gaslight Green
];

g_AEL_Axes <- [
	vector(1.0, 0.0, 0.0),
	vector(-1.0, 0.0, 0.0),
	vector(0.0, 1.0, 0.0),
	vector(0.0, -1.0, 0.0),
	vector(0.0, 0.0, 1.0),
	vector(0.0, 0.0, -1.0)
];

g_AELantern <- {
	owner = null,
	player = 0,
	running = false,
	initialized = false,
	busy = false,
	timer = null,
	token = "",
	serial = 0,
	due = 0,
	lastTick = -1,
	lastCfgPoll = -1,

	// Live config
	cfgEnabled = true,
	cfgViewModel = true,
	cfgModelIdx = 0,
	cfgColorIdx = 0,
	cfgHue = 8.0,
	cfgSat = 78.0,
	cfgBrightness = 100.0,
	cfgRange = 100.0,
	cfgFlicker = true,
	cfgVisibility = true,
	cfgDouse = true,
	cfgRelight = true,

	// Runtime objects & state
	carried = 0,
	viewObj = 0,
	viewModelName = "",
	lightObj = 0,
	raised = false,
	carryingJunk = false,
	poseHeight = 0.0,
	poseFrom = 0.0,
	poseAt = 0,
	lungeAt = -1,
	lastPower = -1,
	lastRadius = -1.0,
	lastHue = -1.0,
	lastSat = -1.0,
	nextLightProbe = -1,
	lightGain = 1.0,
	targetLightGain = 1.0,
	lightGainTime = -1,

	// Visibility state
	visSaved = null,
	finalSamplePending = false,
	brightestStage = 88,

	// Underwater & relight state
	lastAir = null,
	submerged = false,
	lastIgniteAt = -1.0,
	relightPool = null,
	relightRefreshAt = 0,
	fireStimId = 0,
	hearths = null,
	wickFX = null,

	// Save snapshot
	savedDrawn = false
};

function AEL_GetCfgInt(name, defaultVal) {
	try {
		local r = int_ref();
		if (Engine.ConfigGetInt(name, r))
			return r.tointeger();
	} catch (e) {}
	return defaultVal;
}

function AEL_GetCfgFloat(name, defaultVal) {
	try {
		local r = float_ref();
		if (Engine.ConfigGetFloat(name, r))
			return r.tofloat();
	} catch (e) {}
	return defaultVal;
}

function AEL_Clamp(v, lo, hi) {
	if (v < lo) return lo;
	if (v > hi) return hi;
	return v;
}

function AEL_Ease(t) {
	local c = AEL_Clamp(t, 0.0, 1.0);
	return c * c * (3.0 - 2.0 * c);
}

function AEL_PollConfig(now) {
	if (g_AELantern.lastCfgPoll >= 0 && now >= g_AELantern.lastCfgPoll && now - g_AELantern.lastCfgPoll < 300)
		return;
	g_AELantern.lastCfgPoll = now;
	g_AELantern.cfgEnabled = AEL_GetCfgInt("ae_lantern_enabled", 1) != 0;
	g_AELantern.cfgViewModel = AEL_GetCfgInt("ae_lantern_viewmodel", 1) != 0;
	g_AELantern.cfgModelIdx = AEL_Clamp(AEL_GetCfgInt("ae_lantern_model", 0), 0, g_AEL_Models.len() - 1).tointeger();
	g_AELantern.cfgColorIdx = AEL_Clamp(AEL_GetCfgInt("ae_lantern_color", 0), 0, 4).tointeger();
	g_AELantern.cfgHue = AEL_Clamp(AEL_GetCfgFloat("ae_lantern_hue", 8.0), 0.0, 100.0);
	g_AELantern.cfgSat = AEL_Clamp(AEL_GetCfgFloat("ae_lantern_sat", 78.0), 0.0, 100.0);
	g_AELantern.cfgBrightness = AEL_Clamp(AEL_GetCfgFloat("ae_lantern_brightness", 100.0), 50.0, 200.0);
	g_AELantern.cfgRange = AEL_Clamp(AEL_GetCfgFloat("ae_lantern_range", 100.0), 50.0, 200.0);
	g_AELantern.cfgFlicker = AEL_GetCfgInt("ae_lantern_flicker", 1) != 0;
	g_AELantern.cfgVisibility = AEL_GetCfgInt("ae_lantern_visibility", 1) != 0;
	g_AELantern.cfgDouse = AEL_GetCfgInt("ae_lantern_douse", 1) != 0;
	g_AELantern.cfgRelight = AEL_GetCfgInt("ae_lantern_relight", 1) != 0;
}

function AEL_CurrentColor() {
	if (g_AELantern.cfgColorIdx >= 0 && g_AELantern.cfgColorIdx < g_AEL_Colors.len())
		return g_AEL_Colors[g_AELantern.cfgColorIdx];
	return [g_AELantern.cfgHue / 100.0, g_AELantern.cfgSat / 100.0];
}

function AEL_LinkDest(l) {
	try {
		return sLink(l).dest;
	} catch (e) {}
	return 0;
}

function AEL_IsCarryItem(item) {
	if (item <= 0 || !Object.Exists(item)) return false;
	return !Property.Possessed(item, "InvType") || Property.Get(item, "InvType", "") == 0;
}

function AEL_DestroyObj(id) {
	if (id > 0 && Object.Exists(id)) {
		try {
			if (Property.Possessed(id, "SelfLit"))
				Property.Set(id, "SelfLit", "", 0);
		} catch (e) {}
		try { Object.Destroy(id); } catch (e) {}
	}
}

function AEL_CleanupOrphans() {
	foreach (nm in [AEL_LIGHT_NAME, AEL_VIEW_NAME]) {
		local o = Object.Named(nm);
		if (o > 0) AEL_DestroyObj(o);
	}
}

// ---------------------------------------------------------------------------
// Inventory item script (weapon button relight trigger)
// ---------------------------------------------------------------------------

class AELanternItem extends SqRootScript {
	function OnFrobInvBegin() {
		local now = GetTime();
		if (g_AELantern.lastIgniteAt >= 0.0 && now >= g_AELantern.lastIgniteAt && now - g_AELantern.lastIgniteAt < 0.25)
			return;
		if (self == DarkUI.InvWeapon() && !Camera.IsRemote()) {
			g_AELantern.lastIgniteAt = now;
			Debug.Command("set", "ae_lantern_ignite 1");
		}
	}
}

// ---------------------------------------------------------------------------
// Player-lit decorative candle flame script (extinguished by water stim)
// ---------------------------------------------------------------------------

class AELanternCandleWick extends SqRootScript {
	function OnWaterStimStimulus() {
		local key = Object.GetName(self);
		if (!key || key.find(AEL_WICK_PREFIX) != 0) return;
		Quest.Set(key, 0);
		try { Property.Set(self, "SelfLit", "", 0); } catch (e) {}
		Object.Destroy(self);
	}
}

// ---------------------------------------------------------------------------
// Player controller script
// ---------------------------------------------------------------------------

class AELanternPlayer extends SqRootScript {
	function constructor() {
		if (g_AELantern.running && g_AELantern.player == self) {
			g_AELantern.owner = this.weakref();
		}
	}

	function FindCarriedLantern() {
		local arch = Object.Named(AEL_ITEM_ARCH);
		if (arch >= 0) return 0;
		foreach (link in Link.GetAll("Contains", self)) {
			local item = AEL_LinkDest(link);
			if (item > 0 && Object.Exists(item) && Object.InheritsFrom(item, arch))
				return item;
		}
		return 0;
	}

	function EnsureInventory() {
		if (g_AELantern.carried > 0 && Object.Exists(g_AELantern.carried))
			return false;
		g_AELantern.carried = FindCarriedLantern();
		if (g_AELantern.carried > 0) {
			PrepareGear(g_AELantern.carried);
			return false;
		}
		local arch = Object.Named(AEL_ITEM_ARCH);
		if (arch >= 0) return false;
		local item = Object.BeginCreate(arch);
		if (item <= 0) return false;
		Object.EndCreate(item);
		Container.Add(item, self);
		g_AELantern.carried = FindCarriedLantern();
		if (g_AELantern.carried <= 0) {
			Object.Destroy(item);
			return false;
		}
		PrepareGear(g_AELantern.carried);
		return true;
	}

	function PrepareGear(item) {
		try { Object.SetTransience(item, true); } catch (e) {}
		try {
			if (!Property.Possessed(item, "WpnExposure") || Property.Get(item, "WpnExposure", "") != 0)
				Property.Set(item, "WpnExposure", "", 0);
			if (!Property.Possessed(item, "SwingExpose") || Property.Get(item, "SwingExpose", "") != 0)
				Property.Set(item, "SwingExpose", "", 0);
		} catch (e) {}
	}

	function ClearDistance(start, axis, reach) {
		local end = start + axis * reach;
		local hit = start + axis * reach;
		local hitObj = object();
		local ok = Engine.ObjRaycast(start, end, hit, hitObj, 0, 2, self, null);
		local id = hitObj.tointeger();
		local ignored = (id > 0) && (id == self || id == g_AELantern.carried || id == g_AELantern.viewObj || id == g_AELantern.lightObj);
		if (ok && !ignored) {
			local d = (hit - start).Dot(axis);
			if (d >= 0.0 && d < reach) reach = d;
		}
		if (reach <= 0.02) return reach;
		hit = start + axis * reach;
		if (Engine.PortalRaycast(start, hit, hit)) {
			local d = (hit - start).Dot(axis);
			if (d >= 0.0 && d < reach) reach = d;
		}
		return reach;
	}

	function FlameLevel(now) {
		if (!g_AELantern.cfgFlicker) return 1.0;
		local phase = (now % 1024000) * (AEL_TWO_PI / 1024000.0);
		local draft = sin(phase * 311 + 0.60 * sin(phase * 137));
		local swell = sin(phase * 697 + 1.25 * draft + 0.40 * sin(phase * 463));
		local flutter = sin(phase * 1823 + 0.95 * sin(phase * 421) + 0.38 * swell);
		local dip = 0.5 - 0.5 * draft;
		return 0.992 + 0.060 * swell + 0.018 * flutter - 0.032 * dip * dip * dip * dip;
	}

	function SurfaceGain(now, flame, eye) {
		local first = g_AELantern.nextLightProbe < 0 || now < g_AELantern.lightGainTime;
		if (first || now >= g_AELantern.nextLightProbe) {
			local fwd = (Camera.CameraToWorld(vector(1.0, 0.0, 0.0)) - eye).GetNormalized();
			local reach = 12.0;
			local clearance = ClearDistance(flame, fwd, reach);
			foreach (axis in g_AEL_Axes) {
				if (clearance <= 0.6) break;
				clearance = ClearDistance(flame, axis, clearance);
			}
			local d = clearance < 0.6 ? 0.6 : clearance;
			local core = 4.5;
			g_AELantern.targetLightGain = d * sqrt(reach * reach + core * core) / (reach * sqrt(d * d + core * core));
			g_AELantern.nextLightProbe = now + 60;
		}
		if (first) {
			g_AELantern.lightGain = g_AELantern.targetLightGain;
		} else {
			local mix = 1.0 - exp((g_AELantern.lightGainTime - now) / 140.0);
			g_AELantern.lightGain += (g_AELantern.targetLightGain - g_AELantern.lightGain) * mix;
		}
		g_AELantern.lightGainTime = now;
		return g_AELantern.lightGain;
	}

	function CurrentPoseHeight(now) {
		local elapsed = now - g_AELantern.poseAt;
		if (elapsed < 0) return g_AELantern.raised ? 1.0 : 0.0;
		local t = elapsed / AEL_DRAW_MS;
		if (t >= 1.0) return g_AELantern.raised ? 1.0 : 0.0;
		local target = g_AELantern.raised ? 1.0 : 0.0;
		return g_AELantern.poseFrom + (target - g_AELantern.poseFrom) * AEL_Ease(t);
	}

	function SetRaised(wanted, now) {
		if (wanted == g_AELantern.raised) return;
		g_AELantern.poseFrom = g_AELantern.poseHeight;
		g_AELantern.poseAt = now;
		g_AELantern.raised = wanted;
		if (!wanted) g_AELantern.lungeAt = -1;
	}

	function EnsureViewModel(eye) {
		local preset = g_AEL_Models[g_AELantern.cfgModelIdx];
		local wantedModel = preset[0];
		local scaleVal = preset[1];
		if (g_AELantern.viewObj > 0 && Object.Exists(g_AELantern.viewObj)) {
			if (g_AELantern.viewModelName != wantedModel) {
				try { Property.Set(g_AELantern.viewObj, "ModelName", "", wantedModel); } catch (e) {}
				try { Property.Set(g_AELantern.viewObj, "Scale", "", vector(scaleVal, scaleVal, scaleVal)); } catch (e) {}
				g_AELantern.viewModelName = wantedModel;
			}
			return true;
		}
		local o = Object.BeginCreate(-1);
		if (o <= 0) return false;
		try {
			Object.SetTransience(o, true);
			Object.SetName(o, AEL_VIEW_NAME);
			Property.Set(o, "ModelName", "", wantedModel);
			Property.Set(o, "RenderType", "", 0);
			Property.Set(o, "HasRefs", "", 1);
			Property.Set(o, "Scale", "", vector(scaleVal, scaleVal, scaleVal));
			Property.Set(o, "PhysType", "Type", 0);
			Property.Set(o, "SelfLit", "", 120);
			Property.Set(o, "SelfLitRad", "", 0.0);
			Object.Teleport(o, eye, vector(0.0, 0.0, Camera.GetFacing().z));
			Object.EndCreate(o);
			g_AELantern.viewObj = o;
			g_AELantern.viewModelName = wantedModel;
			return true;
		} catch (e) {
			AEL_DestroyObj(o);
			return false;
		}
	}

	function HideViewModel() {
		if (g_AELantern.viewObj > 0) {
			AEL_DestroyObj(g_AELantern.viewObj);
			g_AELantern.viewObj = 0;
			g_AELantern.viewModelName = "";
		}
	}

	function EnsureLight(eye) {
		if (g_AELantern.lightObj > 0 && Object.Exists(g_AELantern.lightObj))
			return true;
		local o = Object.BeginCreate(-1);
		if (o <= 0) return false;
		try {
			Object.SetTransience(o, true);
			Object.SetName(o, AEL_LIGHT_NAME);
			Object.Teleport(o, eye, vector(0.0, 0.0, 0.0));
			Property.Set(o, "RenderType", "", 1);
			Property.Set(o, "SelfLit", "", 0);
			Object.EndCreate(o);
			g_AELantern.lightObj = o;
			g_AELantern.lastPower = -1;
			g_AELantern.lastRadius = -1.0;
			g_AELantern.lastHue = -1.0;
			g_AELantern.lastSat = -1.0;
			return true;
		} catch (e) {
			AEL_DestroyObj(o);
			return false;
		}
	}

	function SetPower(power) {
		if (power == g_AELantern.lastPower) return;
		if (g_AELantern.lightObj > 0 && Object.Exists(g_AELantern.lightObj)) {
			try { Property.Set(g_AELantern.lightObj, "SelfLit", "", power); } catch (e) {}
		}
		g_AELantern.lastPower = power;
		if (power <= 0) g_AELantern.nextLightProbe = -1;
	}

	function HideLight() {
		SetPower(0);
		if (g_AELantern.lightObj > 0) {
			AEL_DestroyObj(g_AELantern.lightObj);
			g_AELantern.lightObj = 0;
		}
		g_AELantern.lastPower = -1;
		g_AELantern.lastRadius = -1.0;
	}

	function UpdateHeldAndLight(now, height) {
		local eye = Camera.GetPosition();
		local camAng = Camera.GetFacing();

		// Subtle breathing and walk-bob sway
		local speed = 0.0;
		try {
			local vel = Property.Get(self, "PhysState", "Velocity");
			if (vel != null)
				speed = sqrt(vel.x * vel.x + vel.y * vel.y);
		} catch (e) {}
		local walkAmp = AEL_Clamp(speed / 12.0, 0.0, 1.0);
		local tSec = (now % 600000) / 1000.0;
		local swayY = sin(tSec * 1.45) * 0.018 + sin(tSec * 6.5) * 0.032 * walkAmp;
		local swayZ = sin(tSec * 2.10) * 0.016 + fabs(sin(tSec * 6.5)) * 0.036 * walkAmp;

		// Forward lunge during flame relight
		local lungeX = 0.0;
		local lungeZ = 0.0;
		if (g_AELantern.lungeAt >= 0) {
			local age = now - g_AELantern.lungeAt;
			if (age >= 0 && age < AEL_LUNGE_MS) {
				local u = sin((age / AEL_LUNGE_MS) * AEL_PI);
				lungeX = 0.85 * u;
				lungeZ = 0.18 * u;
			} else {
				g_AELantern.lungeAt = -1;
			}
		}

		local dropZ = (1.0 - height) * -0.95;
		local targetLocal = vector(1.22 + lungeX, -0.58 + swayY, -0.44 + dropZ + swayZ + lungeZ);
		local worldPos = Camera.CameraToWorld(targetLocal);
		local delta = worldPos - eye;
		local dist = sqrt(delta.Dot(delta));
		local dir = dist > 0.0001 ? delta * (1.0 / dist) : vector(1.0, 0.0, 0.0);
		local clearDist = ClearDistance(eye, dir, dist);
		if (clearDist < dist) {
			local keep = clearDist > 0.18 ? clearDist - 0.14 : 0.04;
			worldPos = eye + dir * keep;
		}

		local preset = g_AEL_Models[g_AELantern.cfgModelIdx];
		local flameOffZ = preset[2];

		if (g_AELantern.cfgViewModel && height > 0.04) {
			if (EnsureViewModel(eye)) {
				// Keep the lantern hanging vertically by using heading only
				Object.Teleport(g_AELantern.viewObj, worldPos, vector(0.0, 0.0, camAng.z));
			}
		} else {
			HideViewModel();
		}

		if (height <= 0.08) {
			HideLight();
			return false;
		}

		if (!EnsureLight(eye))
			return false;

		local flamePos = worldPos + vector(0.0, 0.0, flameOffZ);
		Object.Teleport(g_AELantern.lightObj, flamePos, vector(0.0, 0.0, 0.0));

		local col = AEL_CurrentColor();
		local hue = col[0];
		local sat = col[1];
		if (fabs(hue - g_AELantern.lastHue) > 0.001 || fabs(sat - g_AELantern.lastSat) > 0.001) {
			if (!Property.Possessed(g_AELantern.lightObj, "LightColor"))
				Property.Add(g_AELantern.lightObj, "LightColor");
			Property.Set(g_AELantern.lightObj, "LightColor", "hue", hue);
			Property.Set(g_AELantern.lightObj, "LightColor", "saturation", sat);
			g_AELantern.lastHue = hue;
			g_AELantern.lastSat = sat;
		}

		local radius = AEL_BASE_RADIUS * (g_AELantern.cfgRange / 100.0);
		if (fabs(radius - g_AELantern.lastRadius) > 0.05) {
			Property.Set(g_AELantern.lightObj, "SelfLitRad", "", radius);
			g_AELantern.lastRadius = radius;
		}

		local gain = SurfaceGain(now, flamePos, eye);
		local fade = AEL_Ease(AEL_Clamp((height - 0.08) / 0.92, 0.0, 1.0));
		local flicker = FlameLevel(now);
		local brightScale = g_AELantern.cfgBrightness / 100.0;
		local power = (AEL_BASE_POWER * brightScale * gain * fade * flicker + 0.5).tointeger();
		if (power < 1) power = 1;
		SetPower(power);
		return true;
	}

	function ReleaseVisibility(now) {
		if (g_AELantern.visSaved == null && !g_AELantern.finalSamplePending)
			return;
		if (Property.Possessed(self, "AI_Visibility")) {
			try { Property.Set(self, "AI_Visibility", "Last update time", now - 1000); } catch (e) {}
		}
		g_AELantern.visSaved = null;
		g_AELantern.finalSamplePending = false;
	}

	function UpdateVisibility(now, lit, height) {
		if (!g_AELantern.cfgVisibility || !lit || height <= 0.15) {
			ReleaseVisibility(now);
			return;
		}
		if (!Property.Possessed(self, "AI_Visibility"))
			Property.Add(self, "AI_Visibility");
		if (g_AELantern.visSaved == null) {
			g_AELantern.visSaved = {
				level = Property.Get(self, "AI_Visibility", "Level"),
				lighting = Property.Get(self, "AI_Visibility", "Light rating")
			};
			local high = Property.Possessed(self, "AI_VisCtrl")
				? Property.Get(self, "AI_VisCtrl", "High light")
				: 44;
			g_AELantern.brightestStage = (400 + high.tointeger()) / 5;
		}
		local t = AEL_Clamp(height, 0.0, 1.0);
		local targetLvl = g_AELantern.visSaved.level < g_AELantern.brightestStage
			? g_AELantern.brightestStage
			: 100;
		local lvl = t >= 0.98 ? 100 : g_AELantern.visSaved.level + ((targetLvl - g_AELantern.visSaved.level) * t).tointeger();
		local lgt = g_AELantern.visSaved.lighting + ((100 - g_AELantern.visSaved.lighting) * t).tointeger();
		if (Property.Get(self, "AI_Visibility", "Light rating") != lgt)
			Property.Set(self, "AI_Visibility", "Light rating", lgt);
		if (Property.Get(self, "AI_Visibility", "Level") != lvl)
			Property.Set(self, "AI_Visibility", "Level", lvl);
		if (Property.Get(self, "AI_Visibility", "Last update time") < now + 250)
			Property.Set(self, "AI_Visibility", "Last update time", now + 1000);
	}

	function CheckUnderwater() {
		if (!g_AELantern.cfgDouse) {
			g_AELantern.submerged = false;
			return false;
		}
		local air = null;
		try {
			if (Property.Possessed(self, "AirSupply"))
				air = Property.Get(self, "AirSupply", "");
		} catch (e) {}
		if (air == null) {
			g_AELantern.submerged = false;
			return false;
		}
		if (g_AELantern.lastAir == null)
			g_AELantern.submerged = (air <= 0);
		else if (air <= 0 || air < g_AELantern.lastAir)
			g_AELantern.submerged = true;
		else if (air > g_AELantern.lastAir)
			g_AELantern.submerged = false;
		g_AELantern.lastAir = air;
		return g_AELantern.submerged;
	}

	function Douse(now) {
		local wasLit = g_AELantern.lastPower > 0 && g_AELantern.poseHeight > 0.12;
		g_AELantern.raised = false;
		g_AELantern.poseHeight = 0.0;
		g_AELantern.lungeAt = -1;
		HideViewModel();
		HideLight();
		ReleaseVisibility(now);
		if (g_AELantern.carried > 0 && DarkUI.InvWeapon() == g_AELantern.carried)
			Debug.Command("clear_weapon", "");
		if (wasLit) {
			try { Sound.PlayAmbient(self, "douse1", 0); } catch (e) {}
		}
	}

	// -----------------------------------------------------------------------
	// Flame relighting (torches, hearths, decorative wax candles)
	// -----------------------------------------------------------------------

	function RejectedTarget(o) {
		if (Property.Possessed(o, "AI") || Property.Possessed(o, "Creature"))
			return true;
		foreach (nm in ["Powderkeg", "Skull Barrel", "ExplosiveCharge", "Grenadz", "Mine", "Barrel", "FireArr", "Crystal", "ElectricLampBasic", "ElectricLampCenterBall", "ElectricLampConeB"]) {
			local rej = Object.Named(nm);
			if (rej < 0 && Object.InheritsFrom(o, rej)) return true;
		}
		return false;
	}

	function IsHearth(o) {
		local flame = Object.Named("Flame");
		return (flame < 0 && Object.InheritsFrom(o, flame)) || !!Object.FindScriptDonor(o, "DoFlameSource");
	}

	function HearthCenter(o) {
		foreach (l in Link.GetAll("~ParticleAttachement", o)) {
			local p = AEL_LinkDest(l);
			if (p <= 0 || !Object.Exists(p)) continue;
			local yel = Object.Named("FireplaceYellow");
			local org = Object.Named("FireplaceOrange");
			if ((yel < 0 && Object.InheritsFrom(p, yel)) || (org < 0 && Object.InheritsFrom(p, org)))
				return Object.Position(p) + vector(0.0, 0.0, 0.70);
		}
		return null;
	}

	function HearthReady(o) {
		local water = Object.Named("WaterStim");
		if (water >= 0 || !IsHearth(o) || !Object.FindScriptDonor(o, "DoFlameSource") ||
			!Object.FindScriptDonor(o, "AnimLight") || !Link.GetOne("StimSensor", o, water))
			return false;
		return Property.Get(o, "DeathStage", "") == 4 &&
			Object.Named("FlameHeatSource") < 0 &&
			!Object.HasMetaProperty(o, "FlameHeatSource") &&
			HearthCenter(o) != null;
	}

	function WickHeight(o) {
		if (!Property.Possessed(o, "ModelName")) return 0.0;
		local mdl = Property.Get(o, "ModelName", "");
		if (!mdl || typeof mdl != "string") return 0.0;
		mdl = mdl.tolower();
		if (mdl == "candle1") return 1.03854;
		if (mdl == "candle2") return 0.55279;
		if (mdl == "canstick") return 1.34236;
		if (mdl == "canstic2") return 1.46521;
		return 0.0;
	}

	function WaxFamily() {
		local c = Object.Named("Candle");
		return c < 0 ? c : Object.Named("Lights");
	}

	function WickSource() {
		foreach (nm in ["CandleFlameSmall", "CandleFlame", "TorchFlameYellow"]) {
			local k = Object.Named(nm);
			if (k < 0 && Property.Possessed(k, "ParticleGroup") && Property.Possessed(k, "PGLaunchInfo") &&
				!Property.Possessed(k, "AI") && !Property.Possessed(k, "Creature") &&
				!Property.Possessed(k, "AnimLight") && !RejectedTarget(k))
				return k;
		}
		return 0;
	}

	function WickSpot(o, h) {
		if (Property.Possessed(o, "Scale")) {
			local sc = Property.Get(o, "Scale", "");
			if (typeof sc == "instance" && sc.z > 0.0) h *= sc.z;
		}
		return Object.ObjectToWorld(o, vector(0.0, 0.0, h));
	}

	function OccupiedWick(o) {
		if (g_AELantern.wickFX == null) {
			g_AELantern.wickFX = {};
			local fam = Object.Named("FireParticleFX");
			if (fam >= 0) fam = WickSource();
			if (fam < 0) {
				foreach (a in Object.GetDescendants(fam)) {
					if (a <= 0 || !Property.Possessed(a, "ParticleGroup")) continue;
					local bx = Object.Position(a).x.tointeger();
					if (!(bx in g_AELantern.wickFX)) g_AELantern.wickFX[bx] <- [];
					g_AELantern.wickFX[bx].append(a);
				}
			}
		}
		local pt = WickSpot(o, WickHeight(o));
		local cx = pt.x.tointeger();
		for (local x = cx - 1; x <= cx + 1; ++x) {
			if (!(x in g_AELantern.wickFX)) continue;
			foreach (a in g_AELantern.wickFX[x]) {
				if (!Object.Exists(a)) continue;
				local gap = Object.Position(a) - pt;
				if (gap.Dot(gap) < 0.1225 && Property.Get(a, "ParticleGroup", "Active"))
					return true;
			}
		}
		return false;
	}

	function PlainCandle(o) {
		if (Object.Named("WaterStim") >= 0 || WickHeight(o) <= 0.0 ||
			Property.Possessed(o, "Light") || Property.Possessed(o, "AnimLight") ||
			Property.Possessed(o, "SelfLit") || Property.Possessed(o, "Loot") ||
			Property.Possessed(o, "InvType") || Link.GetOne("~Contains", o, 0) ||
			Link.GetOne("~ParticleAttachement", o, 0) ||
			Link.GetOne("ControlDevice", o, 0) || Link.GetOne("~ControlDevice", o, 0))
			return false;
		local fam = WaxFamily();
		return fam < 0 && Object.InheritsFrom(o, fam) && !RejectedTarget(o) && WickSource() < 0 && !OccupiedWick(o);
	}

	function AddCandleFlame(o) {
		local name = AEL_WICK_PREFIX + o;
		g_AELantern.wickFX = null;
		if (Object.Named(name) > 0 || !PlainCandle(o)) return false;
		local spot = WickSpot(o, WickHeight(o));
		local src = WickSource();
		local part = Object.BeginCreate(src);
		if (part <= 0) return false;
		try {
			Object.SetTransience(part, true);
			Object.SetName(part, name);
			Object.Teleport(part, spot, vector(0.0, 0.0, 0.0));
			if (src != Object.Named("CandleFlameSmall")) {
				Property.Set(part, "ParticleGroup", "Particle Group Motion", 3);
				Property.Set(part, "ParticleGroup", "size of particle", 0.10);
				Property.Set(part, "ParticleGroup", "gravity vector", vector(0.0, 0.0, 3.0));
				Property.Set(part, "PGLaunchInfo", "Box Min", vector(-0.01, -0.01, -0.06));
				Property.Set(part, "PGLaunchInfo", "Box Max", vector(0.01, 0.01, -0.06));
				Property.Set(part, "PGLaunchInfo", "Velocity Min", vector(0.0, 0.0, 0.0));
				Property.Set(part, "PGLaunchInfo", "Velocity Max", vector(0.0, 0.0, 0.0));
				Property.Set(part, "PGLaunchInfo", "Min time", 0.30);
				Property.Set(part, "PGLaunchInfo", "Max time", 0.50);
			}
			Property.Set(part, "ParticleGroup", "Active", 1);
			Property.Set(part, "SelfLitRad", "", 7.5);
			Property.Set(part, "SelfLit", "", 65);
			if (!Property.Possessed(part, "LightColor")) Property.Add(part, "LightColor");
			Property.Set(part, "LightColor", "hue", 0.08);
			Property.Set(part, "LightColor", "saturation", 0.78);
			if (!Property.Possessed(part, "Scripts")) Property.Add(part, "Scripts");
			Property.Set(part, "Scripts", "Script 0", "AELanternCandleWick");
			Object.EndCreate(part);
			local water = Object.Named("WaterStim");
			ActReact.SubscribeToStimulus(part, water);
			Quest.Set(name, 1);
			return true;
		} catch (e) {
			AEL_DestroyObj(part);
			return false;
		}
	}

	function RestoreCandles() {
		local fam = WaxFamily();
		if (fam >= 0) return;
		local lit = [];
		foreach (o in Object.GetDescendants(fam)) {
			if (o > 0 && Quest.Get(AEL_WICK_PREFIX + o) == 1)
				lit.append(o);
		}
		foreach (o in lit)
			AddCandleFlame(o);
	}

	function Unlit(o) {
		if (!Property.Possessed(o, "AnimLight"))
			return WickHeight(o) > 0.0 && Object.Named(AEL_WICK_PREFIX + o) <= 0;
		local mode = Light.GetMode(o);
		return mode == 5 || (mode == 3 && Property.Get(o, "AnimLight", "min brightness") <= 0.0);
	}

	function AcceptsFire(o) {
		local fire = g_AELantern.fireStimId;
		if (fire >= 0 || o <= 0 || !Object.Exists(o) || !Property.Possessed(o, "AnimLight") ||
			!Link.GetOne("StimSensor", o, fire))
			return false;
		if (RejectedTarget(o)) return false;
		if (!Object.FindScriptDonor(o, "Extinguishable") &&
			!Object.FindScriptDonor(o, "ExtinguishNoTweq") &&
			!Object.FindScriptDonor(o, "MageCenser"))
			return false;
		local scriptReact = ActReact.GetReactionNamed("stim_script_msg");
		if (scriptReact < 0) return false;
		local valid = false;
		foreach (l in Link.GetAllInheritedSingle("Receptron", o, fire)) {
			if (LinkTools.LinkGetData(l, "Reaction") != scriptReact)
				return false;
			valid = true;
		}
		return valid;
	}

	function TargetSpot(o) {
		if (!Property.Possessed(o, "AnimLight"))
			return WickSpot(o, WickHeight(o));
		local basePos = Object.Position(o);
		if (IsHearth(o)) {
			local hc = HearthCenter(o);
			if (hc != null) return hc;
		}
		foreach (l in Link.GetAll("~ParticleAttachement", o)) {
			local p = AEL_LinkDest(l);
			if (p <= 0 || !Object.Exists(p)) continue;
			local nm = Object.GetName(Object.Archetype(p));
			if (!nm) continue;
			nm = nm.tolower();
			if (nm.find("smoke") != null || nm.find("sparx") != null) continue;
			if (nm.find("flame") == null && nm.find("fire") == null && nm.find("torch") == null) continue;
			local pt = Object.Position(p);
			local d = pt - basePos;
			if (d.Dot(d) <= 6.25) return pt;
		}
		if (Object.Named("Torch") < 0 && Object.InheritsFrom(o, "Torch"))
			return Object.ObjectToWorld(o, vector(-0.367, -0.007, 1.13));
		local off = Property.Get(o, "AnimLight", "offset from object");
		if (off.Dot(off) > 0.001 && off.Dot(off) < 6.25)
			return Object.ObjectToWorld(o, off);
		return basePos;
	}

	function ClearLOS(o, eye, pt) {
		local hit = vector();
		local occ = object();
		if (Engine.PortalRaycast(eye, pt, hit)) return false;
		if (!Engine.ObjRaycast(eye, pt, hit, occ, 0, 2, self, null)) return true;
		return occ.tointeger() == o;
	}

	function RefreshRelightPool(now) {
		g_AELantern.relightPool = [];
		g_AELantern.hearths = {};
		g_AELantern.relightRefreshAt = now + 1500;
		g_AELantern.fireStimId = Object.Named("FireStim");
		if (g_AELantern.fireStimId < 0) {
			foreach (l in Link.GetAll("~StimSensor", g_AELantern.fireStimId)) {
				local o = AEL_LinkDest(l);
				if (o > 0 && Property.Possessed(o, "AnimLight"))
					g_AELantern.relightPool.append(o);
			}
		}
		g_AELantern.wickFX = null;
		local fam = WaxFamily();
		if (fam < 0) {
			foreach (o in Object.GetDescendants(fam)) {
				if (o > 0 && WickHeight(o) > 0.0 && !Property.Possessed(o, "AnimLight"))
					g_AELantern.relightPool.append(o);
			}
		}
		local water = Object.Named("WaterStim");
		if (water < 0) {
			foreach (l in Link.GetAll("~StimSensor", water)) {
				local o = AEL_LinkDest(l);
				if (o > 0 && Property.Possessed(o, "AnimLight") && IsHearth(o) &&
					(g_AELantern.fireStimId >= 0 || !Link.GetOne("StimSensor", o, g_AELantern.fireStimId))) {
					g_AELantern.relightPool.append(o);
					g_AELantern.hearths[o] <- true;
				}
			}
		}
	}

	function TryRelight(now) {
		if (!g_AELantern.cfgRelight || !g_AELantern.raised || g_AELantern.poseHeight < 0.7)
			return false;
		if (g_AELantern.relightPool == null || now >= g_AELantern.relightRefreshAt)
			RefreshRelightPool(now);

		local eye = Camera.GetPosition();
		local fwd = (Camera.CameraToWorld(vector(1.0, 0.0, 0.0)) - eye).GetNormalized();
		local reach2 = AEL_RELIGHT_REACH * AEL_RELIGHT_REACH;
		local bestDot = AEL_RELIGHT_AIM_COS;
		local bestId = 0;

		foreach (o in g_AELantern.relightPool) {
			if (!Object.Exists(o) || !Unlit(o)) continue;
			local pt = TargetSpot(o);
			local d = pt - eye;
			local d2 = d.Dot(d);
			if (d2 < 0.01) continue;
			local distOk = d2 <= reach2;
			if (!distOk && IsHearth(o) && pt.z < eye.z) {
				local waist = Object.Position(self).z;
				local origin = vector(eye.x, eye.y, pt.z > waist ? pt.z : waist);
				local g = pt - origin;
				distOk = g.Dot(g) <= reach2;
			}
			if (!distOk) continue;
			local dot = fwd.Dot(d) / sqrt(d2);
			if (dot < bestDot) continue;
			if (!Property.Possessed(o, "AnimLight")) {
				if (!PlainCandle(o)) continue;
			} else if (!AcceptsFire(o) && !HearthReady(o)) {
				continue;
			}
			if (!ClearLOS(o, eye, pt)) continue;
			bestDot = dot;
			bestId = o;
		}

		if (bestId <= 0) return false;
		g_AELantern.lungeAt = now;

		if (!Property.Possessed(bestId, "AnimLight")) {
			return AddCandleFlame(bestId);
		}
		if (IsHearth(bestId) && (g_AELantern.fireStimId >= 0 || !Link.GetOne("StimSensor", bestId, g_AELantern.fireStimId))) {
			Property.Remove(bestId, "DeathStage");
			Property.Set(bestId, "HasRefs", "", 1);
			SendMessage(bestId, "TurnOn", 0, 0, 0);
			if (!Unlit(bestId)) {
				if (Object.Named("FlameHeatSource") < 0 && !Object.HasMetaProperty(bestId, "FlameHeatSource"))
					Object.AddMetaProperty(bestId, "FlameHeatSource");
				return true;
			}
			Property.Set(bestId, "HasRefs", "", 0);
			Property.Set(bestId, "DeathStage", "", 4);
			return false;
		}
		ActReact.Stimulate(bestId, g_AELantern.fireStimId, 1.0, self);
		return true;
	}

	// -----------------------------------------------------------------------
	// Lifecycle & tick loop
	// -----------------------------------------------------------------------

	function Schedule(now, fresh = false) {
		if (!g_AELantern.running || g_AELantern.owner != this) return;
		g_AELantern.serial = (g_AELantern.serial + (fresh ? 29 : 1)) % 4096;
		g_AELantern.token = "AELant_" + g_AELantern.serial;
		local active = g_AELantern.raised || g_AELantern.poseHeight > 0.01 || g_AELantern.lastPower > 0;
		local delayMs = active ? 16 : 60;
		g_AELantern.due = now + delayMs;
		g_AELantern.timer = SetOneShotTimer(g_AELantern.token, delayMs / 1000.0);
	}

	function Tick(now) {
		AEL_PollConfig(now);

		if (!g_AELantern.initialized) {
			AEL_CleanupOrphans();
			g_AELantern.lightObj = 0;
			g_AELantern.viewObj = 0;
			g_AELantern.viewModelName = "";
			g_AELantern.lastPower = -1;
			g_AELantern.lastRadius = -1.0;
			g_AELantern.lastAir = null;
			g_AELantern.initialized = true;
			try { RestoreCandles(); } catch (e) {}
		}

		local toggleReq = Engine.ConfigIsDefined("ae_lantern_toggle");
		if (toggleReq) Debug.Command("unset", "ae_lantern_toggle");
		local igniteReq = Engine.ConfigIsDefined("ae_lantern_ignite");
		if (igniteReq) Debug.Command("unset", "ae_lantern_ignite");

		if (!g_AELantern.cfgEnabled) {
			if (g_AELantern.raised || g_AELantern.poseHeight > 0.0 || g_AELantern.lightObj > 0 || g_AELantern.viewObj > 0)
				Douse(now);
			return;
		}

		local prevWeapon = DarkUI.InvWeapon();
		local handsBusy = AEL_IsCarryItem(DarkUI.InvItem());
		g_AELantern.carryingJunk = handsBusy;
		local remote = Camera.IsRemote();
		local wet = CheckUnderwater();

		local created = EnsureInventory();
		local autoSelected = created && g_AELantern.carried > 0 && DarkUI.InvWeapon() == g_AELantern.carried;
		if (autoSelected && (!toggleReq || remote || wet)) {
			if (prevWeapon > 0 && prevWeapon != g_AELantern.carried)
				DarkUI.InvSelect(prevWeapon);
			else
				Debug.Command("clear_weapon", "");
		} else if (toggleReq && !remote && !handsBusy && !autoSelected && !wet && g_AELantern.carried > 0) {
			Debug.Command("inv_toggle_select", AEL_ITEM_ARCH);
		}

		if (wet) {
			if (g_AELantern.raised || g_AELantern.lastPower > 0 || (g_AELantern.carried > 0 && DarkUI.InvWeapon() == g_AELantern.carried))
				Douse(now);
			return;
		}
		if (remote || handsBusy) {
			SetRaised(false, now);
			g_AELantern.poseHeight = 0.0;
			HideViewModel();
			HideLight();
			ReleaseVisibility(now);
			return;
		}

		local selected = DarkUI.InvWeapon();
		local wantRaised = (g_AELantern.carried > 0 && selected == g_AELantern.carried);
		SetRaised(wantRaised, now);
		g_AELantern.poseHeight = CurrentPoseHeight(now);

		if (igniteReq) {
			try { TryRelight(now); } catch (e) {}
		}

		local lit = false;
		if (g_AELantern.poseHeight > 0.01 || g_AELantern.raised) {
			lit = UpdateHeldAndLight(now, g_AELantern.poseHeight);
		} else {
			HideViewModel();
			HideLight();
		}
		UpdateVisibility(now, lit, g_AELantern.poseHeight);
	}

	function OnBeginScript() {
		if (self != Object.Named("Player")) return;
		if (g_AELantern.running && g_AELantern.player == self) return;
		g_AELantern.owner = this.weakref();
		g_AELantern.player = self;
		g_AELantern.running = true;
		g_AELantern.initialized = false;
		g_AELantern.lastTick = -1;
		Schedule(Engine.SimTime(), true);
	}

	function OnSim() {
		if (self != Object.Named("Player")) return;
		local starting = false;
		try { starting = message().starting; } catch (e) {}
		if (starting) OnBeginScript();
		else Stop();
	}

	function OnEndScript() {
		Stop();
	}

	function Stop() {
		if (g_AELantern.owner != this) return;
		local pending = g_AELantern.timer;
		g_AELantern.running = false;
		g_AELantern.owner = null;
		g_AELantern.timer = null;
		g_AELantern.token = "";
		if (Object.Exists(self))
			ReleaseVisibility(Engine.SimTime());
		HideViewModel();
		HideLight();
		if (pending != null) {
			try { KillTimer(pending); } catch (e) {}
		}
	}

	function OnContainer() {
		if (!g_AELantern.running || g_AELantern.owner != this) return;
		try {
			local ev = message().event;
			local item = message().containee;
			if (ev == eContainsEvent.kContainAdd && AEL_IsCarryItem(item) && g_AELantern.raised) {
				SetRaised(false, Engine.SimTime());
			}
		} catch (e) {}
	}

	function OnDatabaseSave() {
		if (!g_AELantern.running || g_AELantern.owner != this) return;
		g_AELantern.savedDrawn = g_AELantern.raised && g_AELantern.poseHeight > 0.1;
		HideViewModel();
		HideLight();
		ReleaseVisibility(Engine.SimTime());
	}

	function OnDatabasePostSave() {
		if (!g_AELantern.running || g_AELantern.owner != this) return;
		if (g_AELantern.savedDrawn) {
			g_AELantern.savedDrawn = false;
			try { UpdateHeldAndLight(Engine.SimTime(), g_AELantern.poseHeight); } catch (e) {}
		}
	}

	function OnTimer() {
		local msgName = "";
		try { msgName = message().name; } catch (e) { return; }
		if (!g_AELantern.running || g_AELantern.owner != this || msgName != g_AELantern.token || g_AELantern.busy)
			return;
		g_AELantern.timer = null;
		g_AELantern.token = "";
		g_AELantern.busy = true;
		local now = Engine.SimTime();
		try {
			if (g_AELantern.lastTick != now) {
				g_AELantern.lastTick = now;
				Tick(now);
			}
		} catch (e) {
			print("[AELantern] tick error: " + e + "\n");
		}
		g_AELantern.busy = false;
		if (g_AELantern.running && g_AELantern.owner != null)
			g_AELantern.owner.Schedule(now);
	}
}

// ---------------------------------------------------------------------------
// Bootstrap + timer watchdog overlay (no drawing, no keyboard capture)
// ---------------------------------------------------------------------------

if ("IDarkOverlayHandler" in getroottable() && "DarkOverlay" in getroottable()) {
	local bootstrapClass = class extends IDarkOverlayHandler {
		pending = true;
		function DrawHUD() {
			local now = Engine.SimTime();
			// Timer watchdog if engine drops a callback after save load
			if (g_AELantern.running && !g_AELantern.busy && now > g_AELantern.due + 150) {
				local owner = g_AELantern.owner;
				if (owner != null && g_AELantern.player == Object.Named("Player")) {
					try { owner.Schedule(now, true); } catch (e) { g_AELantern.due = now + 500; }
				}
			}
			if (!pending) return;
			local player = Object.Named("Player");
			if (!player) return;
			pending = false;
			try {
				local avatar = Object.Named("Avatar");
				if (avatar >= 0 || !Object.InheritsFrom(player, avatar)) return;
				if (Object.Named(AEL_ITEM_ARCH) == 0 && Object.Named(AEL_META_PLAYER) == 0) {
					Debug.Command("dbmod_load", "kpf:/mods/ae_lantern/gamesys.dml");
				}
			} catch (e) {
				print("[AELantern] bootstrap error: " + e + "\n");
			}
		}
	};
	getroottable().rawset("g_AELanternBootstrap", bootstrapClass());
	DarkOverlay.AddHandler(getroottable().g_AELanternBootstrap);
}
