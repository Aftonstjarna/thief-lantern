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

const AEL_PI = 3.141592653589793;
const AEL_TWO_PI = 6.283185307179586;
const AEL_DRAW_MS = 280.0;
const AEL_HAND_SWAP_MS = 220.0;
const AEL_LUNGE_MS = 420.0;
const AEL_RELIGHT_REACH = 6.0;        // ~1.83 m in Dark Engine feet
const AEL_RELIGHT_AIM_COS = 0.85;     // ~31.8 deg aim cone
const AEL_BASE_RADIUS = 32.0;
const AEL_BASE_POWER = 165.0;
const AEL_ITEM_ARCH = "AE_LanternItem";
const AEL_META_PLAYER = "M-AE_LanternPlayer";
const AEL_QUEST_MANUAL_LIT = "AE_LanternManualLit";
const AEL_QUEST_BELT_LIT = "AE_LanternBeltLit";
const AEL_QUEST_WORLD_LIT = "AE_LanternWorldLit";
const AEL_LIGHT_NAME = "AE_LanternLight";
const AEL_VIEW_NAME = "AE_LanternView";
const AEL_FLAME_NAME = "AE_LanternFlame";
const AEL_ARM_NAME = "AE_LanternArmObj";
const AEL_WICK_PREFIX = "AE_LantWick_";
const AEL_HLAMP_WICK_Z = -0.445;
const AEL_ARM_MODEL = "armbh";
const AEL_ATTACH_JOINT = 12;          // Right Fingers
const AEL_DET_TYPE_JOINT = 2;         // DetailAttachement.Type = Joint
const AEL_DET_FLAGS = 3;              // No Auto-Delete (1) | No Joint Rot (2)

// Handheld model presets: [standaloneModel, heldAttachedModel, standaloneScale, attachedScale, standaloneFlameZ, attachedFlameZ, attachRelZ, attachYawOffset, worldScale, worldFlameZ, worldSizeVec, worldOffsetVec]
g_AEL_Models <- [
	["aelant",  "aelanth", 0.58, 1.08, -0.011, -0.734,  0.000,  0.0, 0.78, -0.015, vector(0.33, 0.33, 0.99), vector(0.0, 0.0, 0.216)],
	["lantern", "lantern", 0.42, 0.78, -0.108, -0.201, -0.406, 90.0, 0.60, -0.154, vector(0.50, 0.50, 0.85), vector(0.0, 0.0, 0.0)],
	["roblant", "roblant", 0.36, 0.67, -0.167, -0.311, -0.295,  0.0, 0.50, -0.232, vector(0.44, 0.43, 0.99), vector(0.0, 0.0, 0.0)],
	["hlamp",   "hlamp",   0.19, 0.34, -0.072, -0.129, -0.510, 45.0, 0.28, -0.106, vector(0.29, 0.29, 0.88), vector(0.0, 0.0, 0.0)]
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
	playerScript = null,
	player = 0,
	initialized = false,
	dbmodTried = false,
	lastSimTime = -1,
	lastCfgPoll = -1,
	lastError = "",

	// Live config
	cfgEnabled = true,
	cfgViewModel = true,
	cfgArm = true,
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
	cfgDebug = false,
	cfgMode = 0,
	cfgDroppable = true,
	prevMode = -1,
	prevDroppable = null,

	// Runtime objects & state
	carried = 0,
	carriedModelName = "",
	worldLantern = 0,
	worldLit = false,
	worldModelName = "",
	worldScale = 0.0,
	worldPhysReady = false,
	pendingDrop = 0,
	pendingPickup = 0,
	manualLit = false,
	beltLit = false,
	viewObj = 0,
	viewModelName = "",
	viewScale = 0.0,
	flameObj = 0,
	flameScale = 0.0,
	plyrArmOwned = false,
	plyrArm = 0,
	attachLink = 0,
	armAttached = false,
	armAttachedAt = -1,
	armDiagLogged = false,
	lightObj = 0,
	raised = false,
	carryingJunk = false,
	poseHeight = 0.0,
	poseFrom = 0.0,
	poseAt = 0,
	sideY = -0.46,
	sideFrom = -0.46,
	sideTarget = -0.46,
	sideAt = 0,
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
	lastUseAt = -1,
	lastIgniteAt = -1,
	relightPool = null,
	relightRefreshAt = 0,
	fireStimId = 0,
	hearths = null,
	wickFX = null,

	// Save snapshot
	savedDrawn = false,
	savedWorldLit = false
};

function AEL_ObjId(v) {
	if (v == null) return 0;
	if (typeof v == "integer") return v;
	try {
		return v.tointeger();
	} catch (e) {}
	return 0;
}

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
	g_AELantern.cfgArm = AEL_GetCfgInt("ae_lantern_arm", 1) != 0;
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
	g_AELantern.cfgDebug = AEL_GetCfgInt("ae_lantern_debug", 0) != 0;
	g_AELantern.cfgMode = AEL_Clamp(AEL_GetCfgInt("ae_lantern_mode", 0), 0, 1).tointeger();
	g_AELantern.cfgDroppable = AEL_GetCfgInt("ae_lantern_droppable", 1) != 0;
	if (g_AELantern.prevMode >= 0 && g_AELantern.cfgMode != g_AELantern.prevMode) {
		if (g_AELantern.prevMode == 0 && g_AELantern.cfgMode == 1 && g_AELantern.raised) {
			g_AELantern.manualLit = true;
			try { Quest.Set(AEL_QUEST_MANUAL_LIT, 1); } catch (e) {}
		}
	}
	g_AELantern.prevMode = g_AELantern.cfgMode;
}

function AEL_CurrentColor() {
	if (g_AELantern.cfgColorIdx >= 0 && g_AELantern.cfgColorIdx < g_AEL_Colors.len())
		return g_AEL_Colors[g_AELantern.cfgColorIdx];
	return [g_AELantern.cfgHue / 100.0, g_AELantern.cfgSat / 100.0];
}

function AEL_LinkDest(l) {
	try {
		return AEL_ObjId(sLink(l).dest);
	} catch (e) {}
	return 0;
}

function AEL_IsCarryItem(item) {
	local id = AEL_ObjId(item);
	if (id <= 0 || !Object.Exists(id)) return false;
	return !Property.Possessed(id, "InvType") || Property.Get(id, "InvType", "") == 0;
}

function AEL_DestroyObj(rawId) {
	local id = AEL_ObjId(rawId);
	if (id > 0 && Object.Exists(id)) {
		try {
			if (Property.Possessed(id, "SelfLit"))
				Property.Set(id, "SelfLit", "", 0);
		} catch (e) {}
		try { Object.Destroy(id); } catch (e) {}
	}
}

function AEL_CleanupOrphans() {
	foreach (nm in [AEL_LIGHT_NAME, AEL_VIEW_NAME, AEL_ARM_NAME, AEL_FLAME_NAME]) {
		local o = AEL_ObjId(Object.Named(nm));
		if (o > 0) AEL_DestroyObj(o);
	}
}

function AEL_HasFistAddon() {
	try {
		local rt = getroottable();
		return ("g_AELanternFistInstalled" in rt) && rt.g_AELanternFistInstalled == true;
	} catch (e) {}
	return false;
}

function AEL_IsOurPlyrArm(id) {
	if (id <= 0 || !Object.Exists(id) || !Property.Possessed(id, "Creature"))
		return false;
	try {
		local mdl = Property.Get(id, "ModelName", "");
		if (mdl == null) return false;
		return mdl.tostring().tolower() == AEL_ARM_MODEL;
	} catch (e) {}
	return false;
}

function AEL_FindOurPlyrArm() {
	if (AEL_IsOurPlyrArm(g_AELantern.plyrArm))
		return g_AELantern.plyrArm;
	local named = AEL_ObjId(Object.Named("PlyrArm"));
	if (AEL_IsOurPlyrArm(named))
		return named;
	return 0;
}

function AEL_DetachViewFromArm() {
	if (g_AELantern.attachLink != 0) {
		try { Link.Destroy(g_AELantern.attachLink); } catch (e) {}
		g_AELantern.attachLink = 0;
	}
	if (g_AELantern.viewObj > 0 && Object.Exists(g_AELantern.viewObj)) {
		try {
			foreach (l in Link.GetAll("DetailAttachement", g_AELantern.viewObj)) {
				try { Link.Destroy(l); } catch (e) {}
			}
		} catch (e) {}
		try { Property.Set(g_AELantern.viewObj, "HasRefs", "", 1); } catch (e) {}
	}
	g_AELantern.armAttached = false;
	g_AELantern.armAttachedAt = -1;
	g_AELantern.armDiagLogged = false;
}

function AEL_ReleasePlyrArm(player, handoffWeapon = 0, unequipItem = 0) {
	AEL_DetachViewFromArm();
	local eqItem = unequipItem > 0 ? unequipItem : (g_AELantern.carried > 0 ? g_AELantern.carried : g_AELantern.worldLantern);
	local isEquipped = false;
	if (eqItem > 0 && Object.Exists(eqItem) && player > 0 && Object.Exists(player)) {
		try { isEquipped = Weapon.IsEquipped(player, eqItem); } catch (e) {}
	}
	local ourArm = AEL_FindOurPlyrArm();
	local hadOurs = g_AELantern.plyrArmOwned || isEquipped || ourArm > 0;
	g_AELantern.plyrArmOwned = false;
	g_AELantern.plyrArm = 0;
	if (hadOurs && eqItem > 0 && Object.Exists(eqItem)) {
		try { Weapon.UnEquip(eqItem); } catch (e) {}
	}
	if (hadOurs && AEL_FindOurPlyrArm() > 0 && AEL_ObjId(DarkUI.InvWeapon()) <= 0) {
		try { Debug.Command("clear_weapon", ""); } catch (e) {}
	}
	if (handoffWeapon > 0 && Object.Exists(handoffWeapon) && AEL_ObjId(DarkUI.InvWeapon()) == handoffWeapon) {
		local wepEquipped = false;
		try { wepEquipped = Weapon.IsEquipped(player, handoffWeapon); } catch (e) {}
		if (!wepEquipped || AEL_FindOurPlyrArm() > 0) {
			try { Debug.Command("clear_weapon", ""); } catch (e) {}
			try { DarkUI.InvSelect(handoffWeapon); } catch (e) {}
		}
	}
}

function AEL_HideFlameFX() {
	if (g_AELantern.flameObj > 0) {
		AEL_DestroyObj(g_AELantern.flameObj);
		g_AELantern.flameObj = 0;
		g_AELantern.flameScale = 0.0;
	}
}

function AEL_HideViewModel(player = 0, unequipItem = 0) {
	local p = player > 0 ? player : g_AELantern.player;
	AEL_HideFlameFX();
	AEL_ReleasePlyrArm(p, 0, unequipItem);
	if (g_AELantern.viewObj > 0) {
		AEL_DestroyObj(g_AELantern.viewObj);
		g_AELantern.viewObj = 0;
		g_AELantern.viewModelName = "";
		g_AELantern.viewScale = 0.0;
		g_AELantern.sideAt = 0;
	}
}

function AEL_SetPower(power) {
	if (power == g_AELantern.lastPower) return;
	if (g_AELantern.lightObj > 0 && Object.Exists(g_AELantern.lightObj)) {
		try { Property.Set(g_AELantern.lightObj, "SelfLit", "", power); } catch (e) {}
	}
	g_AELantern.lastPower = power;
	if (power <= 0) g_AELantern.nextLightProbe = -1;
}

function AEL_HideLight() {
	AEL_SetPower(0);
	if (g_AELantern.lightObj > 0) {
		AEL_DestroyObj(g_AELantern.lightObj);
		g_AELantern.lightObj = 0;
	}
	g_AELantern.lastPower = -1;
	g_AELantern.lastRadius = -1.0;
}

function AEL_ReleaseVisibility(player, now) {
	if (g_AELantern.visSaved == null && !g_AELantern.finalSamplePending)
		return;
	if (player > 0 && Object.Exists(player) && Property.Possessed(player, "AI_Visibility")) {
		try { Property.Set(player, "AI_Visibility", "Last update time", now - 1000); } catch (e) {}
	}
	g_AELantern.visSaved = null;
	g_AELantern.finalSamplePending = false;
}

function AEL_SyncDropSetting(force = false) {
	if (!force && g_AELantern.prevDroppable == g_AELantern.cfgDroppable)
		return;
	local noDrop = g_AELantern.cfgDroppable ? 0 : 1;
	local targets = [];
	local arch = AEL_ObjId(Object.Named(AEL_ITEM_ARCH));
	if (arch < 0) targets.append(arch);
	if (g_AELantern.carried > 0 && Object.Exists(g_AELantern.carried))
		targets.append(g_AELantern.carried);
	if (g_AELantern.worldLantern > 0 && Object.Exists(g_AELantern.worldLantern))
		targets.append(g_AELantern.worldLantern);
	foreach (obj in targets) {
		try {
			if (!Property.Possessed(obj, "NoDrop") || Property.Get(obj, "NoDrop", "") != noDrop)
				Property.Set(obj, "NoDrop", "", noDrop);
		} catch (e) {}
	}
	g_AELantern.prevDroppable = g_AELantern.cfgDroppable;
}

function AEL_IsContainedBy(item, holder) {
	if (item <= 0 || holder <= 0 || !Object.Exists(item) || !Object.Exists(holder))
		return false;
	try {
		return !!Link.GetOne("Contains", holder, item);
	} catch (e) {}
	return false;
}

function AEL_FindWorldLantern(player) {
	local arch = AEL_ObjId(Object.Named(AEL_ITEM_ARCH));
	if (arch >= 0) return 0;
	try {
		foreach (rawId in Object.GetDescendants(arch)) {
			local id = AEL_ObjId(rawId);
			if (id > 0 && Object.Exists(id) && !AEL_IsContainedBy(id, player))
				return id;
		}
	} catch (e) {}
	return 0;
}

function AEL_ApplyFrobAndCollisionProps(item) {
	if (item == 0 || (item > 0 && !Object.Exists(item)))
		return;
	try {
		if (!Property.Possessed(item, "CollisionType") || Property.Get(item, "CollisionType", "") != 1)
			Property.Set(item, "CollisionType", "", 1);
	} catch (e) {}
	try {
		if (!Property.Possessed(item, "PickDist") || fabs(Property.Get(item, "PickDist", "") - 7.5) > 0.01)
			Property.Set(item, "PickDist", "", 7.5);
	} catch (e) {}
	try {
		if (!Property.Possessed(item, "PickBias") || fabs(Property.Get(item, "PickBias", "") - 2.0) > 0.01)
			Property.Set(item, "PickBias", "", 2.0);
	} catch (e) {}
	try {
		if (!Property.Possessed(item, "FrobInfo"))
			Property.Add(item, "FrobInfo");
		Property.Set(item, "FrobInfo", "World Action", 1);
		Property.Set(item, "FrobInfo", "Inv Action", 18);
	} catch (e) {}
}

function AEL_ApplyWorldPhysics(item, modelIdx) {
	if (item <= 0 || !Object.Exists(item))
		return;
	local preset = g_AEL_Models[modelIdx];
	AEL_ApplyFrobAndCollisionProps(item);
	try {
		if (!Property.Possessed(item, "PhysDims"))
			Property.Add(item, "PhysDims");
		Property.Set(item, "PhysDims", "Size", preset[10]);
		Property.Set(item, "PhysDims", "Offset 1", preset[11]);
	} catch (e) {}
	try {
		if (!Property.Possessed(item, "PhysAttr"))
			Property.Add(item, "PhysAttr");
		Property.Set(item, "PhysAttr", "Gravity %", 100.0);
		Property.Set(item, "PhysAttr", "Mass", 8.0);
		Property.Set(item, "PhysAttr", "Density", 2.0);
		Property.Set(item, "PhysAttr", "Elasticity", 0.05);
		Property.Set(item, "PhysAttr", "Base Friction", 0.95);
		Property.Set(item, "PhysAttr", "Rotation Axes", 4);
		Property.Set(item, "PhysAttr", "Rest Axes", 4);
	} catch (e) {}
	try {
		if (!Property.Possessed(item, "PhysType"))
			Property.Add(item, "PhysType");
		Property.Set(item, "PhysType", "Type", 0);
		Property.Set(item, "PhysType", "# Submodels", 6);
		Property.Set(item, "PhysType", "Remove on Sleep", 0);
	} catch (e) {}
}

function AEL_PrepareGear(item) {
	try { Object.SetTransience(item, true); } catch (e) {}
	try {
		if (!Property.Possessed(item, "InvType") || Property.Get(item, "InvType", "") != 1)
			Property.Set(item, "InvType", "", 1);
	} catch (e) {}
	try {
		if (!Property.Possessed(item, "InvLimbModel") || Property.Get(item, "InvLimbModel", "") != AEL_ARM_MODEL)
			Property.Set(item, "InvLimbModel", "", AEL_ARM_MODEL);
	} catch (e) {}
	foreach (p in ["WpnExposure", "SwingExpose"]) {
		try {
			if (!Property.Possessed(item, p) || Property.Get(item, p, "") != 0)
				Property.Set(item, p, "", 0);
		} catch (e) {}
	}
	AEL_ApplyFrobAndCollisionProps(item);
	try { if (Physics.HasPhysics(item)) Physics.DeregisterModel(item); } catch (e) {}
	g_AELantern.carriedModelName = "";
	AEL_SyncDropSetting(true);
}

function AEL_FindCarriedLantern(player) {
	local arch = AEL_ObjId(Object.Named(AEL_ITEM_ARCH));
	if (arch >= 0) return 0;
	foreach (link in Link.GetAll("Contains", player)) {
		local item = AEL_LinkDest(link);
		if (item > 0 && Object.Exists(item) && Object.InheritsFrom(item, arch))
			return item;
	}
	return 0;
}

function AEL_EnsureInventory(player) {
	if (g_AELantern.carried > 0 && Object.Exists(g_AELantern.carried) && AEL_IsContainedBy(g_AELantern.carried, player))
		return false;
	local existing = AEL_FindCarriedLantern(player);
	if (existing > 0) {
		g_AELantern.carried = existing;
		AEL_PrepareGear(existing);
		return false;
	}
	if (g_AELantern.worldLantern > 0 && Object.Exists(g_AELantern.worldLantern) && !AEL_IsContainedBy(g_AELantern.worldLantern, player)) {
		g_AELantern.carried = 0;
		return false;
	}
	local worldExisting = AEL_FindWorldLantern(player);
	if (worldExisting > 0) {
		g_AELantern.worldLantern = worldExisting;
		g_AELantern.carried = 0;
		return false;
	}
	local arch = AEL_ObjId(Object.Named(AEL_ITEM_ARCH));
	if (arch >= 0) return false;
	local item = AEL_ObjId(Object.BeginCreate(arch));
	if (item <= 0) return false;
	Object.EndCreate(item);
	Container.Add(item, player);
	if (!Object.Exists(item)) return false;
	g_AELantern.carried = item;
	AEL_PrepareGear(item);
	return true;
}

function AEL_ApplyLightParams(lightObj, power, radius, col) {
	local hue = col[0];
	local sat = col[1];
	if (fabs(hue - g_AELantern.lastHue) > 0.001 || fabs(sat - g_AELantern.lastSat) > 0.001) {
		if (!Property.Possessed(lightObj, "LightColor"))
			Property.Add(lightObj, "LightColor");
		Property.Set(lightObj, "LightColor", "hue", hue);
		Property.Set(lightObj, "LightColor", "saturation", sat);
		g_AELantern.lastHue = hue;
		g_AELantern.lastSat = sat;
	}
	if (fabs(radius - g_AELantern.lastRadius) > 0.05) {
		Property.Set(lightObj, "SelfLitRad", "", radius);
		g_AELantern.lastRadius = radius;
	}
	if (power < 1) power = 1;
	AEL_SetPower(power);
}

function AEL_ConfigureWorldLantern(item, lit, isFreshDrop, player = 0) {
	if (item <= 0 || !Object.Exists(item)) return;
	local preset = g_AEL_Models[g_AELantern.cfgModelIdx];
	local wantModel = preset[0];
	local wantScale = preset[8];
	local wantSelfLit = lit ? 120 : 0;
	try {
		if (!Property.Possessed(item, "SelfLit") || Property.Get(item, "SelfLit", "") != wantSelfLit)
			Property.Set(item, "SelfLit", "", wantSelfLit);
	} catch (e) {}

	local modelChanged = g_AELantern.worldModelName != "" && g_AELantern.worldModelName != wantModel;
	local needPhysSetup = isFreshDrop || !g_AELantern.worldPhysReady || modelChanged;

	if (needPhysSetup) {
		local savedVel = null;
		if (modelChanged) {
			try {
				if (Property.Possessed(item, "PhysState")) {
					local v = Property.Get(item, "PhysState", "Velocity");
					if (v != null && v.Dot(v) > 0.0001) savedVel = v;
				}
			} catch (e) {}
		}

		// Deregister before modifying Scale/PhysDims/PhysType so Dark Engine registers the body once.
		try { if (Physics.HasPhysics(item)) Physics.DeregisterModel(item); } catch (e) {}

		local targetPos = Object.Position(item);
		local targetYaw = Object.Facing(item).z;
		local dropVel = vector(0.0, 0.0, 0.0);
		if (isFreshDrop && player > 0 && Object.Exists(player)) {
			local yawDeg = Camera.GetFacing().z;
			local yawRad = yawDeg * (AEL_PI / 180.0);
			local flatFwd = vector(cos(yawRad), sin(yawRad), 0.0);
			local eye = Camera.GetPosition();
			local clearFwd = AEL_ClearDistance(player, eye, flatFwd, 2.2);
			local dropDist = clearFwd > 1.8 ? 1.65 : (clearFwd > 0.65 ? clearFwd - 0.30 : 0.35);
			local ahead = vector(eye.x + flatFwd.x * dropDist, eye.y + flatFwd.y * dropDist, eye.z);
			local clearDown = AEL_ClearDistance(player, ahead, vector(0.0, 0.0, -1.0), 3.0);
			local dropZ = eye.z - (clearDown > 1.3 ? 1.1 : (clearDown > 0.45 ? clearDown - 0.25 : 0.2));
			targetPos = vector(ahead.x, ahead.y, dropZ);
			targetYaw = yawDeg;
			dropVel = clearFwd > 1.2 ? (flatFwd * 2.2) : vector(0.0, 0.0, 0.0);
		}

		try { Object.SetTransience(item, false); } catch (e) {}
		try {
			if (!Property.Possessed(item, "ModelName") || Property.Get(item, "ModelName", "") != wantModel)
				Property.Set(item, "ModelName", "", wantModel);
		} catch (e) {}
		try {
			if (!Property.Possessed(item, "RenderType") || Property.Get(item, "RenderType", "") != 0)
				Property.Set(item, "RenderType", "", 0);
		} catch (e) {}
		try {
			if (!Property.Possessed(item, "HasRefs") || Property.Get(item, "HasRefs", "") != 1)
				Property.Set(item, "HasRefs", "", 1);
		} catch (e) {}
		try {
			if (!Property.Possessed(item, "SelfLit") || Property.Get(item, "SelfLit", "") != wantSelfLit)
				Property.Set(item, "SelfLit", "", wantSelfLit);
		} catch (e) {}
		try {
			if (!Property.Possessed(item, "SelfLitRad") || Property.Get(item, "SelfLitRad", "") != 0.0)
				Property.Set(item, "SelfLitRad", "", 0.0);
		} catch (e) {}
		try {
			Property.Set(item, "Scale", "", vector(wantScale, wantScale, wantScale));
		} catch (e) {}
		try {
			Object.Teleport(item, targetPos, vector(0.0, 0.0, targetYaw));
		} catch (e) {}

		// Apply PhysDims/PhysAttr/PhysType last so physics registers cleanly with final scale and pose.
		AEL_ApplyWorldPhysics(item, g_AELantern.cfgModelIdx);

		if (isFreshDrop) {
			try { Property.Set(item, "PhysState", "Velocity", dropVel); } catch (e) {}
		} else if (savedVel != null) {
			try { Property.Set(item, "PhysState", "Velocity", savedVel); } catch (e) {}
		}

		g_AELantern.worldModelName = wantModel;
		g_AELantern.worldScale = wantScale;
		g_AELantern.worldPhysReady = true;
		try {
			local water = AEL_ObjId(Object.Named("WaterStim"));
			if (water < 0)
				ActReact.SubscribeToStimulus(item, water);
		} catch (e) {}
		try {
			local finalPhys = false;
			try { finalPhys = Physics.HasPhysics(item); } catch (e) {}
			print("[AELantern] WorldLantern id=" + item + " pos=" + Object.Position(item) + " hasPhys=" + (finalPhys ? "1" : "0") + " lit=" + (lit ? "1" : "0") + "\n");
		} catch (e) {}
	}
}

function AEL_OnLanternDropped(player, item, now) {
	if (item <= 0) return;
	if (g_AELantern.worldLantern == item && g_AELantern.carried == 0)
		return;
	local wasLit = g_AELantern.cfgMode == 1
		? (g_AELantern.manualLit || g_AELantern.beltLit || g_AELantern.raised || g_AELantern.poseHeight > 0.08)
		: (g_AELantern.beltLit || g_AELantern.raised || g_AELantern.poseHeight > 0.08);
	// Release PlyrArm before clearing carried so Weapon.UnEquip receives the dropped item id.
	AEL_HideViewModel(player, item);
	AEL_ReleaseVisibility(player, now);
	g_AELantern.worldLantern = item;
	g_AELantern.carried = 0;
	g_AELantern.pendingDrop = 0;
	g_AELantern.pendingPickup = 0;
	g_AELantern.worldModelName = "";
	g_AELantern.worldScale = 0.0;
	g_AELantern.worldPhysReady = false;
	g_AELantern.worldLit = wasLit && g_AELantern.cfgEnabled && !g_AELantern.submerged;
	try { Quest.Set(AEL_QUEST_WORLD_LIT, g_AELantern.worldLit ? 1 : 0); } catch (e) {}
	g_AELantern.manualLit = false;
	try { Quest.Set(AEL_QUEST_MANUAL_LIT, 0); } catch (e) {}
	g_AELantern.beltLit = false;
	try { Quest.Set(AEL_QUEST_BELT_LIT, 0); } catch (e) {}
	g_AELantern.raised = false;
	g_AELantern.poseHeight = 0.0;
	g_AELantern.sideAt = 0;
	g_AELantern.lungeAt = -1;
	AEL_ConfigureWorldLantern(item, g_AELantern.worldLit && g_AELantern.cfgEnabled, true, player);
	if (!g_AELantern.worldLit) {
		AEL_HideFlameFX();
		AEL_HideLight();
	}
}

function AEL_OnLanternPickedUp(player, item, now) {
	if (item <= 0) return;
	local wasWorldLit = g_AELantern.worldLit;
	g_AELantern.worldLantern = 0;
	g_AELantern.pendingDrop = 0;
	g_AELantern.pendingPickup = 0;
	g_AELantern.worldLit = false;
	g_AELantern.worldModelName = "";
	g_AELantern.worldScale = 0.0;
	g_AELantern.worldPhysReady = false;
	try { Quest.Set(AEL_QUEST_WORLD_LIT, 0); } catch (e) {}
	g_AELantern.carried = item;
	try { Object.SetTransience(item, true); } catch (e) {}
	try {
		if (Property.Possessed(item, "SelfLit"))
			Property.Set(item, "SelfLit", "", 0);
	} catch (e) {}
	try {
		if (Property.Possessed(item, "Scale"))
			Property.Remove(item, "Scale");
	} catch (e) {}
	AEL_PrepareGear(item);
	local restoreLit = wasWorldLit && g_AELantern.cfgEnabled && !g_AELantern.submerged;
	if (g_AELantern.cfgMode == 1) {
		g_AELantern.manualLit = restoreLit;
		try { Quest.Set(AEL_QUEST_MANUAL_LIT, restoreLit ? 1 : 0); } catch (e) {}
		if (restoreLit) {
			try { DarkUI.InvSelect(item); } catch (e) {}
		}
	} else {
		if (restoreLit) {
			try { DarkUI.InvSelect(item); } catch (e) {}
		}
	}
}

function AEL_DouseWorldLantern(item) {
	if (item <= 0 || item != g_AELantern.worldLantern || !g_AELantern.worldLit)
		return;
	g_AELantern.worldLit = false;
	try { Quest.Set(AEL_QUEST_WORLD_LIT, 0); } catch (e) {}
	try { Property.Set(item, "SelfLit", "", 0); } catch (e) {}
	AEL_HideFlameFX();
	AEL_HideLight();
	try { Sound.PlayAtObject(item, "douse1", item, 0); } catch (e) {}
}

function AEL_UpdateWorldLantern(player, now) {
	local w = g_AELantern.worldLantern;
	if (w <= 0 || !Object.Exists(w) || AEL_IsContainedBy(w, player))
		return;
	AEL_ConfigureWorldLantern(w, g_AELantern.worldLit && g_AELantern.cfgEnabled, false, player);
	if (g_AELantern.viewObj > 0 || g_AELantern.plyrArmOwned || AEL_FindOurPlyrArm() > 0)
		AEL_HideViewModel(player, w);
	AEL_ReleaseVisibility(player, now);
	if (!g_AELantern.worldLit || !g_AELantern.cfgEnabled) {
		AEL_HideFlameFX();
		AEL_HideLight();
		return;
	}
	local preset = g_AEL_Models[g_AELantern.cfgModelIdx];
	local wpos = Object.Position(w);
	if (!AEL_EnsureLight(wpos))
		return;
	local flamePos = wpos + vector(0.0, 0.0, preset[9]);
	Object.Teleport(g_AELantern.lightObj, flamePos, vector(0.0, 0.0, 0.0));
	if (preset[0] == "hlamp") {
		local wickPos = wpos + vector(0.0, 0.0, AEL_HLAMP_WICK_Z * preset[8]);
		if (AEL_EnsureFlameFX(wickPos, preset[8]))
			Object.Teleport(g_AELantern.flameObj, wickPos, vector(0.0, 0.0, 0.0));
	} else {
		AEL_HideFlameFX();
	}
	local col = AEL_CurrentColor();
	local radius = AEL_BASE_RADIUS * (g_AELantern.cfgRange / 100.0);
	local flicker = AEL_FlameLevel(now);
	local brightScale = g_AELantern.cfgBrightness / 100.0;
	local power = (AEL_BASE_POWER * brightScale * 0.90 * flicker + 0.5).tointeger();
	AEL_ApplyLightParams(g_AELantern.lightObj, power, radius, col);
}

function AEL_SyncCarriedModel() {
	local invModel = g_AEL_Models[g_AELantern.cfgModelIdx][0];
	if (g_AELantern.carried <= 0 || !Object.Exists(g_AELantern.carried))
		return;
	if (g_AELantern.carriedModelName == invModel)
		return;
	local targets = [g_AELantern.carried];
	local arch = AEL_ObjId(Object.Named(AEL_ITEM_ARCH));
	if (arch < 0)
		targets.insert(0, arch);
	foreach (obj in targets) {
		try {
			if (!Property.Possessed(obj, "ModelName") || Property.Get(obj, "ModelName", "") != invModel)
				Property.Set(obj, "ModelName", "", invModel);
		} catch (e) {}
		try {
			if (Property.Possessed(obj, "InvRendType"))
				Property.Remove(obj, "InvRendType");
		} catch (e) {}
		try {
			if (Property.Possessed(obj, "InvRendType")) {
				Property.Set(obj, "InvRendType", "Type", 0);
				Property.Set(obj, "InvRendType", "Resource", invModel);
			}
		} catch (e) {}
		AEL_ApplyFrobAndCollisionProps(obj);
	}
	g_AELantern.carriedModelName = invModel;
}

function AEL_UpdateBeltLight(player, now) {
	AEL_HideViewModel(player);
	local eye = Camera.GetPosition();
	local beltPos = Camera.CameraToWorld(vector(0.55, 0.0, -0.35));
	local delta = beltPos - eye;
	local dist = sqrt(delta.Dot(delta));
	if (dist > 0.0001) {
		local dir = delta * (1.0 / dist);
		local clearDist = AEL_ClearDistance(player, eye, dir, dist);
		if (clearDist < dist) {
			local keep = clearDist > 0.16 ? clearDist - 0.12 : 0.04;
			beltPos = eye + dir * keep;
		}
	}
	if (!AEL_EnsureLight(beltPos)) {
		AEL_UpdateVisibility(player, now, false, 0.0);
		return false;
	}
	Object.Teleport(g_AELantern.lightObj, beltPos, vector(0.0, 0.0, 0.0));
	local col = AEL_CurrentColor();
	local radius = AEL_BASE_RADIUS * (g_AELantern.cfgRange / 100.0);
	local gain = AEL_SurfaceGain(player, now, beltPos, eye);
	local flicker = AEL_FlameLevel(now);
	local brightScale = g_AELantern.cfgBrightness / 100.0;
	local power = (AEL_BASE_POWER * brightScale * gain * flicker + 0.5).tointeger();
	AEL_ApplyLightParams(g_AELantern.lightObj, power, radius, col);
	AEL_UpdateVisibility(player, now, true, 1.0);
	return true;
}

function AEL_ClearDistance(player, start, axis, reach) {
	local end = start + axis * reach;
	local hit = start + axis * reach;
	local hitObj = object();
	local ok = Engine.ObjRaycast(start, end, hit, hitObj, 0, 2, player, null);
	local id = AEL_ObjId(hitObj);
	local ignored = (id > 0) && (id == player || id == g_AELantern.carried || id == g_AELantern.worldLantern || id == g_AELantern.viewObj || id == g_AELantern.lightObj || id == g_AELantern.flameObj);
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

function AEL_FlameLevel(now) {
	if (!g_AELantern.cfgFlicker) return 1.0;
	local phase = (now % 1024000) * (AEL_TWO_PI / 1024000.0);
	local draft = sin(phase * 311 + 0.60 * sin(phase * 137));
	local swell = sin(phase * 697 + 1.25 * draft + 0.40 * sin(phase * 463));
	local flutter = sin(phase * 1823 + 0.95 * sin(phase * 421) + 0.38 * swell);
	local dip = 0.5 - 0.5 * draft;
	return 0.992 + 0.060 * swell + 0.018 * flutter - 0.032 * dip * dip * dip * dip;
}

function AEL_SurfaceGain(player, now, flame, eye) {
	local first = g_AELantern.nextLightProbe < 0 || now < g_AELantern.lightGainTime;
	if (first || now >= g_AELantern.nextLightProbe) {
		local fwd = (Camera.CameraToWorld(vector(1.0, 0.0, 0.0)) - eye).GetNormalized();
		local reach = 12.0;
		local clearance = AEL_ClearDistance(player, flame, fwd, reach);
		foreach (axis in g_AEL_Axes) {
			if (clearance <= 0.6) break;
			clearance = AEL_ClearDistance(player, flame, axis, clearance);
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

function AEL_CurrentPoseHeight(now) {
	local elapsed = now - g_AELantern.poseAt;
	if (elapsed < 0) return g_AELantern.raised ? 1.0 : 0.0;
	local t = elapsed / AEL_DRAW_MS;
	if (t >= 1.0) return g_AELantern.raised ? 1.0 : 0.0;
	local target = g_AELantern.raised ? 1.0 : 0.0;
	return g_AELantern.poseFrom + (target - g_AELantern.poseFrom) * AEL_Ease(t);
}

function AEL_SetRaised(wanted, now) {
	if (wanted == g_AELantern.raised) return;
	g_AELantern.poseFrom = g_AELantern.poseHeight;
	g_AELantern.poseAt = now;
	g_AELantern.raised = wanted;
	if (!wanted) {
		g_AELantern.lungeAt = -1;
		if (g_AELantern.plyrArmOwned && AEL_ObjId(DarkUI.InvWeapon()) <= 0) {
			if (g_AELantern.carried > 0 && Object.Exists(g_AELantern.carried)) {
				try { Weapon.UnEquip(g_AELantern.carried); } catch (e) {}
			}
			g_AELantern.plyrArmOwned = false;
		}
	}
}

function AEL_EnsurePlyrArm(player) {
	if (g_AELantern.carried <= 0 || !Object.Exists(g_AELantern.carried))
		return 0;
	if (!g_AELantern.plyrArmOwned) {
		local existing = AEL_ObjId(Object.Named("PlyrArm"));
		if (existing > 0 && Object.Exists(existing) && !AEL_IsOurPlyrArm(existing))
			return 0;
		try {
			if (!Property.Possessed(g_AELantern.carried, "InvLimbModel") ||
				Property.Get(g_AELantern.carried, "InvLimbModel", "") != AEL_ARM_MODEL)
				Property.Set(g_AELantern.carried, "InvLimbModel", "", AEL_ARM_MODEL);
		} catch (e) {}
		try {
			Weapon.Equip(g_AELantern.carried, 1);
			g_AELantern.plyrArmOwned = true;
			print("[AELantern] Equipped native PlyrArm via carried=" + g_AELantern.carried + "\n");
		} catch (e) {
			g_AELantern.lastError = "equip:" + e;
			return 0;
		}
	}
	local arm = AEL_FindOurPlyrArm();
	if (arm > 0) {
		g_AELantern.plyrArm = arm;
		return arm;
	}
	return 0;
}

function AEL_EnsureDetailAttach(arm, lungeX, lungeZ, yawDeg, now, relZ, yawOffset) {
	if (arm <= 0 || g_AELantern.viewObj <= 0 ||
		!Object.Exists(arm) || !Object.Exists(g_AELantern.viewObj))
		return false;
	try {
		if (!Property.Possessed(g_AELantern.viewObj, "HasRefs") ||
			Property.Get(g_AELantern.viewObj, "HasRefs", "") != 0)
			Property.Set(g_AELantern.viewObj, "HasRefs", "", 0);
	} catch (e) {}
	local yawRad = yawDeg * (AEL_PI / 180.0);
	local rpos = vector(cos(yawRad) * lungeX * 0.45, sin(yawRad) * lungeX * 0.45, relZ + lungeZ * 0.45);
	local rrot = vector(0.0, 0.0, yawDeg + yawOffset);
	local l = 0;
	try {
		l = Link.GetOne("DetailAttachement", g_AELantern.viewObj, arm);
	} catch (e) {}
	if (!l) {
		try {
			foreach (old in Link.GetAll("DetailAttachement", g_AELantern.viewObj)) {
				try { Link.Destroy(old); } catch (e) {}
			}
		} catch (e) {}
		try {
			l = Link.Create("DetailAttachement", g_AELantern.viewObj, arm);
			if (!l) return false;
			LinkTools.LinkSetData(l, "Type", AEL_DET_TYPE_JOINT);
			LinkTools.LinkSetData(l, "joint", AEL_ATTACH_JOINT);
			LinkTools.LinkSetData(l, "rel pos", rpos);
			LinkTools.LinkSetData(l, "rel rot", rrot);
			LinkTools.LinkSetData(l, "Flags", AEL_DET_FLAGS);
			g_AELantern.attachLink = l;
			g_AELantern.armAttached = true;
			g_AELantern.armAttachedAt = now;
			print("[AELantern] DetailAttached view=" + g_AELantern.viewObj + " -> PlyrArm=" + arm + " joint=" + AEL_ATTACH_JOINT + " flags=" + AEL_DET_FLAGS + "\n");
		} catch (e) {
			g_AELantern.lastError = "att:" + e;
			return false;
		}
	} else {
		g_AELantern.attachLink = l;
		if (!g_AELantern.armAttached)
			g_AELantern.armAttachedAt = now;
		g_AELantern.armAttached = true;
	}
	try {
		LinkTools.LinkSetData(l, "rel pos", rpos);
	} catch (e) {}
	try {
		LinkTools.LinkSetData(l, "rel rot", rrot);
	} catch (e) {}
	return true;
}

function AEL_EnsureViewModel(eye, useArm) {
	local preset = g_AEL_Models[g_AELantern.cfgModelIdx];
	local wantedModel = useArm ? preset[1] : preset[0];
	local scaleVal = useArm ? preset[3] : preset[2];
	local wantRefs = useArm ? 0 : 1;
	if (g_AELantern.viewObj > 0 && Object.Exists(g_AELantern.viewObj)) {
		if (g_AELantern.viewModelName != wantedModel) {
			try { Property.Set(g_AELantern.viewObj, "ModelName", "", wantedModel); } catch (e) {}
			g_AELantern.viewModelName = wantedModel;
		}
		if (fabs(g_AELantern.viewScale - scaleVal) > 0.001) {
			try { Property.Set(g_AELantern.viewObj, "Scale", "", vector(scaleVal, scaleVal, scaleVal)); } catch (e) {}
			g_AELantern.viewScale = scaleVal;
		}
		try {
			if (!Property.Possessed(g_AELantern.viewObj, "HasRefs") ||
				Property.Get(g_AELantern.viewObj, "HasRefs", "") != wantRefs)
				Property.Set(g_AELantern.viewObj, "HasRefs", "", wantRefs);
		} catch (e) {}
		return true;
	}
	local o = AEL_ObjId(Object.BeginCreate(-1));
	if (o <= 0) return false;
	try {
		Object.SetTransience(o, true);
		Object.SetName(o, AEL_VIEW_NAME);
		Property.Set(o, "ModelName", "", wantedModel);
		Property.Set(o, "RenderType", "", 0);
		Property.Set(o, "HasRefs", "", wantRefs);
		Property.Set(o, "Scale", "", vector(scaleVal, scaleVal, scaleVal));
		Property.Set(o, "SelfLit", "", 120);
		Property.Set(o, "SelfLitRad", "", 0.0);
		Object.Teleport(o, eye, vector(0.0, 0.0, Camera.GetFacing().z));
		Object.EndCreate(o);
		g_AELantern.viewObj = o;
		g_AELantern.viewModelName = wantedModel;
		g_AELantern.viewScale = scaleVal;
		return true;
	} catch (e) {
		AEL_DestroyObj(o);
		return false;
	}
}

function AEL_EnsureFlameFX(wickPos, scaleVal) {
	local pSize = scaleVal * 0.205;
	local pGrav = scaleVal * 6.5;
	if (g_AELantern.flameObj > 0 && Object.Exists(g_AELantern.flameObj)) {
		if (fabs(g_AELantern.flameScale - scaleVal) > 0.001) {
			try {
				Property.Set(g_AELantern.flameObj, "ParticleGroup", "size of particle", pSize);
				Property.Set(g_AELantern.flameObj, "ParticleGroup", "gravity vector", vector(0.0, 0.0, pGrav));
			} catch (e) {}
			g_AELantern.flameScale = scaleVal;
		}
		return true;
	}
	local src = AEL_WickSource();
	if (src >= 0) return false;
	local part = AEL_ObjId(Object.BeginCreate(src));
	if (part <= 0) return false;
	try {
		Object.SetTransience(part, true);
		Object.SetName(part, AEL_FLAME_NAME);
		Object.Teleport(part, wickPos, vector(0.0, 0.0, 0.0));
		Property.Set(part, "ParticleGroup", "Particle Group Motion", 4);
		Property.Set(part, "ParticleGroup", "size of particle", pSize);
		Property.Set(part, "ParticleGroup", "gravity vector", vector(0.0, 0.0, pGrav));
		Property.Set(part, "ParticleGroup", "always simulate (slow)", 1);
		Property.Set(part, "ParticleGroup", "always simulate group", 1);
		Property.Set(part, "ParticleGroup", "particles start launched", 1);
		Property.Set(part, "ParticleGroup", "Active", 1);
		Property.Set(part, "PGLaunchInfo", "Box Min", vector(-0.004, -0.004, 0.0));
		Property.Set(part, "PGLaunchInfo", "Box Max", vector(0.004, 0.004, 0.0));
		Property.Set(part, "PGLaunchInfo", "Velocity Min", vector(0.0, 0.0, 0.0));
		Property.Set(part, "PGLaunchInfo", "Velocity Max", vector(0.0, 0.0, 0.0));
		Property.Set(part, "PGLaunchInfo", "Min time", 0.16);
		Property.Set(part, "PGLaunchInfo", "Max time", 0.26);
		if (Property.Possessed(part, "SelfLit"))
			Property.Set(part, "SelfLit", "", 0);
		if (Property.Possessed(part, "SelfLitRad"))
			Property.Set(part, "SelfLitRad", "", 0.0);
		Object.EndCreate(part);
		g_AELantern.flameObj = part;
		g_AELantern.flameScale = scaleVal;
		return true;
	} catch (e) {
		AEL_DestroyObj(part);
		return false;
	}
}

function AEL_EnsureLight(eye) {
	if (g_AELantern.lightObj > 0 && Object.Exists(g_AELantern.lightObj))
		return true;
	local o = AEL_ObjId(Object.BeginCreate(-1));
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

function AEL_UpdateHeldAndLight(player, now, height) {
	local eye = Camera.GetPosition();
	local camAng = Camera.GetFacing();

	local speed = 0.0;
	try {
		local vel = Property.Get(player, "PhysState", "Velocity");
		if (vel != null)
			speed = sqrt(vel.x * vel.x + vel.y * vel.y);
	} catch (e) {}
	local walkAmp = AEL_Clamp(speed / 12.0, 0.0, 1.0);
	local tSec = (now % 600000) / 1000.0;
	local swayY = sin(tSec * 1.45) * 0.018 + sin(tSec * 6.5) * 0.032 * walkAmp;
	local swayZ = sin(tSec * 2.10) * 0.016 + fabs(sin(tSec * 6.5)) * 0.036 * walkAmp;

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

	local curWeapon = AEL_ObjId(DarkUI.InvWeapon());
	local weaponDrawn = curWeapon > 0;
	local targetSideY = weaponDrawn ? 0.56 : -0.46;
	if (g_AELantern.sideAt == 0) {
		g_AELantern.sideY = targetSideY;
		g_AELantern.sideFrom = targetSideY;
		g_AELantern.sideTarget = targetSideY;
		g_AELantern.sideAt = now;
	} else if (fabs(targetSideY - g_AELantern.sideTarget) > 0.01) {
		g_AELantern.sideFrom = g_AELantern.sideY;
		g_AELantern.sideTarget = targetSideY;
		g_AELantern.sideAt = now;
	}
	local sideT = AEL_Clamp((now - g_AELantern.sideAt) / AEL_HAND_SWAP_MS, 0.0, 1.0);
	local sideY = g_AELantern.sideFrom + (g_AELantern.sideTarget - g_AELantern.sideFrom) * AEL_Ease(sideT);
	g_AELantern.sideY = sideY;
	local swapDip = (sideT > 0.0 && sideT < 1.0) ? (-0.10 * sin(sideT * AEL_PI)) : 0.0;
	local dropZ = (1.0 - height) * -0.95;
	local baseZ = weaponDrawn ? -0.44 : -0.46;
	local targetLocal = vector(1.22 + lungeX, sideY + swayY, baseZ + dropZ + swapDip + swayZ + lungeZ);
	local worldPos = Camera.CameraToWorld(targetLocal);
	local delta = worldPos - eye;
	local dist = sqrt(delta.Dot(delta));
	local dir = dist > 0.0001 ? delta * (1.0 / dist) : vector(1.0, 0.0, 0.0);
	local clearDist = AEL_ClearDistance(player, eye, dir, dist);
	if (clearDist < dist) {
		local keep = clearDist > 0.18 ? clearDist - 0.14 : 0.04;
		worldPos = eye + dir * keep;
	}

	local preset = g_AEL_Models[g_AELantern.cfgModelIdx];
	local usingArm = false;
	local wantArm = g_AELantern.cfgViewModel && g_AELantern.cfgArm && AEL_HasFistAddon() && !weaponDrawn && g_AELantern.raised;

	if (weaponDrawn) {
		AEL_ReleasePlyrArm(player, curWeapon);
	} else if (wantArm) {
		local arm = AEL_EnsurePlyrArm(player);
		if (arm > 0 && AEL_EnsureViewModel(eye, true) && AEL_EnsureDetailAttach(arm, lungeX, lungeZ, camAng.z, now, preset[6], preset[7])) {
			usingArm = true;
			if (!g_AELantern.armDiagLogged && g_AELantern.armAttachedAt >= 0 && now >= g_AELantern.armAttachedAt + 2200) {
				g_AELantern.armDiagLogged = true;
				try {
					print("[AELantern] Pose eye=" + eye
						+ " arm=" + arm
						+ " armPos=" + Object.Position(arm)
						+ " viewPos=" + Object.Position(g_AELantern.viewObj)
						+ " mdl=" + g_AELantern.viewModelName
						+ " refs=" + Property.Get(g_AELantern.viewObj, "HasRefs", "")
						+ " camAng=" + camAng + "\n");
				} catch (e) {}
			}
		} else if (g_AELantern.plyrArmOwned) {
			usingArm = true;
		}
	} else {
		if (!g_AELantern.cfgArm || !g_AELantern.cfgViewModel) {
			AEL_ReleasePlyrArm(player, 0);
		} else if (g_AELantern.armAttached && AEL_FindOurPlyrArm() > 0 && height > 0.04) {
			usingArm = true;
		} else {
			AEL_ReleasePlyrArm(player, 0);
		}
	}

	if (!usingArm) {
		if (g_AELantern.cfgViewModel && height > 0.04) {
			if (AEL_EnsureViewModel(eye, false)) {
				// Keep the lantern hanging vertically by using heading only
				Object.Teleport(g_AELantern.viewObj, worldPos, vector(0.0, 0.0, camAng.z + preset[7]));
			}
		} else {
			AEL_HideViewModel(player);
		}
	}

	if (height <= 0.08) {
		AEL_HideFlameFX();
		AEL_HideLight();
		return false;
	}

	if (!AEL_EnsureLight(eye))
		return false;

	local flamePos = worldPos + vector(0.0, 0.0, preset[4]);
	local hasVpos = false;
	local armVpos = null;
	if (usingArm && g_AELantern.armAttached && g_AELantern.viewObj > 0 && Object.Exists(g_AELantern.viewObj)) {
		try {
			local vpos = Object.Position(g_AELantern.viewObj);
			local vd = vpos - eye;
			local vd2 = vd.Dot(vd);
			if (vd2 > 0.01 && vd2 < 25.0) {
				hasVpos = true;
				armVpos = vpos;
				local cand = vpos + vector(0.0, 0.0, preset[5]);
				local fd = cand - eye;
				local fLen = sqrt(fd.Dot(fd));
				if (fLen > 0.0001) {
					local fDir = fd * (1.0 / fLen);
					local fClear = AEL_ClearDistance(player, eye, fDir, fLen);
					if (fClear < fLen) {
						local fKeep = fClear > 0.16 ? fClear - 0.12 : 0.04;
						cand = eye + fDir * fKeep;
					}
				}
				flamePos = cand;
			}
		} catch (e) {}
	}
	Object.Teleport(g_AELantern.lightObj, flamePos, vector(0.0, 0.0, 0.0));

	if (preset[0] == "hlamp" && g_AELantern.cfgViewModel && height > 0.08) {
		local wickScale = usingArm ? preset[3] : preset[2];
		local wickPos = worldPos + vector(0.0, 0.0, AEL_HLAMP_WICK_Z * preset[2]);
		if (hasVpos && armVpos != null) {
			local wcand = armVpos + vector(0.0, 0.0, AEL_HLAMP_WICK_Z * preset[3]);
			local wd = wcand - eye;
			local wLen = sqrt(wd.Dot(wd));
			if (wLen > 0.0001) {
				local wDir = wd * (1.0 / wLen);
				local wClear = AEL_ClearDistance(player, eye, wDir, wLen);
				if (wClear < wLen) {
					local wKeep = wClear > 0.16 ? wClear - 0.12 : 0.04;
					wcand = eye + wDir * wKeep;
				}
			}
			wickPos = wcand;
		}
		if (AEL_EnsureFlameFX(wickPos, wickScale))
			Object.Teleport(g_AELantern.flameObj, wickPos, vector(0.0, 0.0, 0.0));
	} else {
		AEL_HideFlameFX();
	}

	local col = AEL_CurrentColor();
	local radius = AEL_BASE_RADIUS * (g_AELantern.cfgRange / 100.0);
	local gain = AEL_SurfaceGain(player, now, flamePos, eye);
	local fade = AEL_Ease(AEL_Clamp((height - 0.08) / 0.92, 0.0, 1.0));
	local flicker = AEL_FlameLevel(now);
	local brightScale = g_AELantern.cfgBrightness / 100.0;
	local power = (AEL_BASE_POWER * brightScale * gain * fade * flicker + 0.5).tointeger();
	AEL_ApplyLightParams(g_AELantern.lightObj, power, radius, col);
	return true;
}

function AEL_UpdateVisibility(player, now, lit, height) {
	if (!g_AELantern.cfgVisibility || !lit || height <= 0.15) {
		AEL_ReleaseVisibility(player, now);
		return;
	}
	if (!Property.Possessed(player, "AI_Visibility"))
		Property.Add(player, "AI_Visibility");
	if (g_AELantern.visSaved == null) {
		g_AELantern.visSaved = {
			level = Property.Get(player, "AI_Visibility", "Level"),
			lighting = Property.Get(player, "AI_Visibility", "Light rating")
		};
		local high = Property.Possessed(player, "AI_VisCtrl")
			? Property.Get(player, "AI_VisCtrl", "High light")
			: 44;
		g_AELantern.brightestStage = (400 + high.tointeger()) / 5;
	}
	local t = AEL_Clamp(height, 0.0, 1.0);
	local targetLvl = g_AELantern.visSaved.level < g_AELantern.brightestStage
		? g_AELantern.brightestStage
		: 100;
	local lvl = t >= 0.98 ? 100 : g_AELantern.visSaved.level + ((targetLvl - g_AELantern.visSaved.level) * t).tointeger();
	local lgt = g_AELantern.visSaved.lighting + ((100 - g_AELantern.visSaved.lighting) * t).tointeger();
	if (Property.Get(player, "AI_Visibility", "Light rating") != lgt)
		Property.Set(player, "AI_Visibility", "Light rating", lgt);
	if (Property.Get(player, "AI_Visibility", "Level") != lvl)
		Property.Set(player, "AI_Visibility", "Level", lvl);
	if (Property.Get(player, "AI_Visibility", "Last update time") < now + 250)
		Property.Set(player, "AI_Visibility", "Last update time", now + 1000);
}

function AEL_CheckUnderwater(player) {
	if (!g_AELantern.cfgDouse) {
		g_AELantern.submerged = false;
		return false;
	}
	local air = null;
	try {
		if (Property.Possessed(player, "AirSupply"))
			air = Property.Get(player, "AirSupply", "");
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

function AEL_Douse(player, now) {
	local wasLit = (g_AELantern.lastPower > 0 && g_AELantern.poseHeight > 0.12) || g_AELantern.beltLit;
	g_AELantern.manualLit = false;
	try { Quest.Set(AEL_QUEST_MANUAL_LIT, 0); } catch (e) {}
	g_AELantern.beltLit = false;
	try { Quest.Set(AEL_QUEST_BELT_LIT, 0); } catch (e) {}
	g_AELantern.raised = false;
	g_AELantern.poseHeight = 0.0;
	g_AELantern.sideAt = 0;
	g_AELantern.lungeAt = -1;
	AEL_HideViewModel(player);
	AEL_HideLight();
	AEL_ReleaseVisibility(player, now);
	local curItem = AEL_ObjId(DarkUI.InvItem());
	if (g_AELantern.carried > 0 && curItem == g_AELantern.carried)
		Debug.Command("clear_item", "");
	if (wasLit) {
		try { Sound.PlayAmbient(player, "douse1", 0); } catch (e) {}
	}
}

// ---------------------------------------------------------------------------
// Flame relighting (torches, hearths, decorative wax candles)
// ---------------------------------------------------------------------------

function AEL_RejectedTarget(o) {
	if (Property.Possessed(o, "AI") || Property.Possessed(o, "Creature"))
		return true;
	foreach (nm in ["Powderkeg", "Skull Barrel", "ExplosiveCharge", "Grenadz", "Mine", "Barrel", "FireArr", "Crystal", "ElectricLampBasic", "ElectricLampCenterBall", "ElectricLampConeB"]) {
		local rej = AEL_ObjId(Object.Named(nm));
		if (rej < 0 && Object.InheritsFrom(o, rej)) return true;
	}
	return false;
}

function AEL_IsHearth(o) {
	local flame = AEL_ObjId(Object.Named("Flame"));
	return (flame < 0 && Object.InheritsFrom(o, flame)) || !!Object.FindScriptDonor(o, "DoFlameSource");
}

function AEL_HearthCenter(o) {
	foreach (l in Link.GetAll("~ParticleAttachement", o)) {
		local p = AEL_LinkDest(l);
		if (p <= 0 || !Object.Exists(p)) continue;
		local yel = AEL_ObjId(Object.Named("FireplaceYellow"));
		local org = AEL_ObjId(Object.Named("FireplaceOrange"));
		if ((yel < 0 && Object.InheritsFrom(p, yel)) || (org < 0 && Object.InheritsFrom(p, org)))
			return Object.Position(p) + vector(0.0, 0.0, 0.70);
	}
	return null;
}

function AEL_HearthReady(o) {
	local water = AEL_ObjId(Object.Named("WaterStim"));
	if (water >= 0 || !AEL_IsHearth(o) || !Object.FindScriptDonor(o, "DoFlameSource") ||
		!Object.FindScriptDonor(o, "AnimLight") || !Link.GetOne("StimSensor", o, water))
		return false;
	return Property.Get(o, "DeathStage", "") == 4 &&
		AEL_ObjId(Object.Named("FlameHeatSource")) < 0 &&
		!Object.HasMetaProperty(o, "FlameHeatSource") &&
		AEL_HearthCenter(o) != null;
}

function AEL_WickHeight(o) {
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

function AEL_WaxFamily() {
	local c = AEL_ObjId(Object.Named("Candle"));
	return c < 0 ? c : AEL_ObjId(Object.Named("Lights"));
}

function AEL_WickSource() {
	foreach (nm in ["CandleFlameSmall", "CandleFlame", "TorchFlameYellow"]) {
		local k = AEL_ObjId(Object.Named(nm));
		if (k < 0 && Property.Possessed(k, "ParticleGroup") && Property.Possessed(k, "PGLaunchInfo") &&
			!Property.Possessed(k, "AI") && !Property.Possessed(k, "Creature") &&
			!Property.Possessed(k, "AnimLight") && !AEL_RejectedTarget(k))
			return k;
	}
	return 0;
}

function AEL_WickSpot(o, h) {
	if (Property.Possessed(o, "Scale")) {
		local sc = Property.Get(o, "Scale", "");
		if (typeof sc == "instance" && sc.z > 0.0) h *= sc.z;
	}
	return Object.ObjectToWorld(o, vector(0.0, 0.0, h));
}

function AEL_OccupiedWick(o) {
	if (g_AELantern.wickFX == null) {
		g_AELantern.wickFX = {};
		local fam = AEL_ObjId(Object.Named("FireParticleFX"));
		if (fam >= 0) fam = AEL_WickSource();
		if (fam < 0) {
			foreach (rawA in Object.GetDescendants(fam)) {
				local a = AEL_ObjId(rawA);
				if (a <= 0 || a == g_AELantern.flameObj || !Property.Possessed(a, "ParticleGroup")) continue;
				local bx = Object.Position(a).x.tointeger();
				if (!(bx in g_AELantern.wickFX)) g_AELantern.wickFX[bx] <- [];
				g_AELantern.wickFX[bx].append(a);
			}
		}
	}
	local pt = AEL_WickSpot(o, AEL_WickHeight(o));
	local cx = pt.x.tointeger();
	for (local x = cx - 1; x <= cx + 1; ++x) {
		if (!(x in g_AELantern.wickFX)) continue;
		foreach (a in g_AELantern.wickFX[x]) {
			if (a == g_AELantern.flameObj || !Object.Exists(a)) continue;
			local gap = Object.Position(a) - pt;
			if (gap.Dot(gap) < 0.1225 && Property.Get(a, "ParticleGroup", "Active"))
				return true;
		}
	}
	return false;
}

function AEL_PlainCandle(o) {
	if (AEL_ObjId(Object.Named("WaterStim")) >= 0 || AEL_WickHeight(o) <= 0.0 ||
		Property.Possessed(o, "Light") || Property.Possessed(o, "AnimLight") ||
		Property.Possessed(o, "SelfLit") || Property.Possessed(o, "Loot") ||
		Property.Possessed(o, "InvType") || Link.GetOne("~Contains", o, 0) ||
		Link.GetOne("~ParticleAttachement", o, 0) ||
		Link.GetOne("ControlDevice", o, 0) || Link.GetOne("~ControlDevice", o, 0))
		return false;
	local fam = AEL_WaxFamily();
	return fam < 0 && Object.InheritsFrom(o, fam) && !AEL_RejectedTarget(o) && AEL_WickSource() < 0 && !AEL_OccupiedWick(o);
}

function AEL_AddCandleFlame(o) {
	local name = AEL_WICK_PREFIX + o;
	g_AELantern.wickFX = null;
	if (AEL_ObjId(Object.Named(name)) > 0 || !AEL_PlainCandle(o)) return false;
	local spot = AEL_WickSpot(o, AEL_WickHeight(o));
	local src = AEL_WickSource();
	local part = AEL_ObjId(Object.BeginCreate(src));
	if (part <= 0) return false;
	try {
		Object.SetTransience(part, true);
		Object.SetName(part, name);
		Object.Teleport(part, spot, vector(0.0, 0.0, 0.0));
		if (src != AEL_ObjId(Object.Named("CandleFlameSmall"))) {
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
		local water = AEL_ObjId(Object.Named("WaterStim"));
		ActReact.SubscribeToStimulus(part, water);
		Quest.Set(name, 1);
		return true;
	} catch (e) {
		AEL_DestroyObj(part);
		return false;
	}
}

function AEL_RestoreCandles() {
	local fam = AEL_WaxFamily();
	if (fam >= 0) return;
	local lit = [];
	foreach (rawO in Object.GetDescendants(fam)) {
		local o = AEL_ObjId(rawO);
		if (o > 0 && Quest.Get(AEL_WICK_PREFIX + o) == 1)
			lit.append(o);
	}
	foreach (o in lit)
		AEL_AddCandleFlame(o);
}

function AEL_Unlit(o) {
	if (!Property.Possessed(o, "AnimLight"))
		return AEL_WickHeight(o) > 0.0 && AEL_ObjId(Object.Named(AEL_WICK_PREFIX + o)) <= 0;
	local mode = Light.GetMode(o);
	return mode == 5 || (mode == 3 && Property.Get(o, "AnimLight", "min brightness") <= 0.0);
}

function AEL_AcceptsFire(o) {
	local fire = g_AELantern.fireStimId;
	if (fire >= 0 || o <= 0 || !Object.Exists(o) || !Property.Possessed(o, "AnimLight") ||
		!Link.GetOne("StimSensor", o, fire))
		return false;
	if (AEL_RejectedTarget(o)) return false;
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

function AEL_TargetSpot(o) {
	if (!Property.Possessed(o, "AnimLight"))
		return AEL_WickSpot(o, AEL_WickHeight(o));
	local basePos = Object.Position(o);
	if (AEL_IsHearth(o)) {
		local hc = AEL_HearthCenter(o);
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
	local torchArch = AEL_ObjId(Object.Named("Torch"));
	if (torchArch < 0 && Object.InheritsFrom(o, torchArch))
		return Object.ObjectToWorld(o, vector(-0.367, -0.007, 1.13));
	local off = Property.Get(o, "AnimLight", "offset from object");
	if (off.Dot(off) > 0.001 && off.Dot(off) < 6.25)
		return Object.ObjectToWorld(o, off);
	return basePos;
}

function AEL_ClearLOS(player, o, eye, pt) {
	local hit = vector();
	local occ = object();
	if (Engine.PortalRaycast(eye, pt, hit)) return false;
	if (!Engine.ObjRaycast(eye, pt, hit, occ, 0, 2, player, null)) return true;
	local occId = AEL_ObjId(occ);
	return occId == o
		|| occId == g_AELantern.viewObj
		|| occId == g_AELantern.lightObj
		|| occId == g_AELantern.flameObj
		|| occId == g_AELantern.carried
		|| occId == g_AELantern.worldLantern
		|| occId == g_AELantern.plyrArm;
}

function AEL_RefreshRelightPool(now) {
	g_AELantern.relightPool = [];
	g_AELantern.hearths = {};
	g_AELantern.relightRefreshAt = now + 1500;
	g_AELantern.fireStimId = AEL_ObjId(Object.Named("FireStim"));
	if (g_AELantern.fireStimId < 0) {
		foreach (l in Link.GetAll("~StimSensor", g_AELantern.fireStimId)) {
			local o = AEL_LinkDest(l);
			if (o > 0 && Property.Possessed(o, "AnimLight"))
				g_AELantern.relightPool.append(o);
		}
	}
	g_AELantern.wickFX = null;
	local fam = AEL_WaxFamily();
	if (fam < 0) {
		foreach (rawO in Object.GetDescendants(fam)) {
			local o = AEL_ObjId(rawO);
			if (o > 0 && AEL_WickHeight(o) > 0.0 && !Property.Possessed(o, "AnimLight"))
				g_AELantern.relightPool.append(o);
		}
	}
	local water = AEL_ObjId(Object.Named("WaterStim"));
	if (water < 0) {
		foreach (l in Link.GetAll("~StimSensor", water)) {
			local o = AEL_LinkDest(l);
			if (o > 0 && Property.Possessed(o, "AnimLight") && AEL_IsHearth(o) &&
				(g_AELantern.fireStimId >= 0 || !Link.GetOne("StimSensor", o, g_AELantern.fireStimId))) {
				g_AELantern.relightPool.append(o);
				g_AELantern.hearths[o] <- true;
			}
		}
	}
}

function AEL_TryRelight(player, now) {
	if (!g_AELantern.cfgRelight || !g_AELantern.raised || g_AELantern.poseHeight < 0.7) {
		print("[AELantern] Relight skip cfg=" + (g_AELantern.cfgRelight ? "1" : "0") + " raised=" + (g_AELantern.raised ? "1" : "0") + " h=" + g_AELantern.poseHeight + "\n");
		return false;
	}
	if (g_AELantern.relightPool == null || now >= g_AELantern.relightRefreshAt)
		AEL_RefreshRelightPool(now);

	local eye = Camera.GetPosition();
	local fwd = (Camera.CameraToWorld(vector(1.0, 0.0, 0.0)) - eye).GetNormalized();
	local reach2 = AEL_RELIGHT_REACH * AEL_RELIGHT_REACH;
	local bestDot = AEL_RELIGHT_AIM_COS;
	local bestId = 0;
	local unlitCount = 0;
	local nearId = 0;
	local nearD2 = 1.0e9;
	local nearDot = -2.0;
	local nearReason = "none";

	foreach (o in g_AELantern.relightPool) {
		if (!Object.Exists(o) || !AEL_Unlit(o)) continue;
		unlitCount++;
		local pt = AEL_TargetSpot(o);
		local d = pt - eye;
		local d2 = d.Dot(d);
		if (d2 < 0.01) continue;
		local dot = fwd.Dot(d) / sqrt(d2);
		local distOk = d2 <= reach2;
		if (!distOk && AEL_IsHearth(o) && pt.z < eye.z) {
			local waist = Object.Position(player).z;
			local origin = vector(eye.x, eye.y, pt.z > waist ? pt.z : waist);
			local g = pt - origin;
			distOk = g.Dot(g) <= reach2;
		}
		if (!distOk && d.z > 0.0) {
			local torchArch = AEL_ObjId(Object.Named("Torch"));
			if (torchArch < 0 && Object.InheritsFrom(o, torchArch)) {
				local foot = Object.ObjectToWorld(o, vector(0.0, 0.0, -1.20)) - eye;
				distOk = foot.Dot(foot) <= reach2;
			}
		}
		if (!distOk) {
			if (d2 < nearD2) { nearId = o; nearD2 = d2; nearDot = dot; nearReason = "dist"; }
			continue;
		}
		if (dot < bestDot) {
			if (d2 < nearD2) { nearId = o; nearD2 = d2; nearDot = dot; nearReason = "aim"; }
			continue;
		}
		if (!Property.Possessed(o, "AnimLight")) {
			if (!AEL_PlainCandle(o)) {
				if (d2 < nearD2) { nearId = o; nearD2 = d2; nearDot = dot; nearReason = "candle"; }
				continue;
			}
		} else if (!AEL_AcceptsFire(o) && !AEL_HearthReady(o)) {
			if (d2 < nearD2) { nearId = o; nearD2 = d2; nearDot = dot; nearReason = "fire"; }
			continue;
		}
		if (!AEL_ClearLOS(player, o, eye, pt)) {
			if (d2 < nearD2) { nearId = o; nearD2 = d2; nearDot = dot; nearReason = "los"; }
			continue;
		}
		bestDot = dot;
		bestId = o;
	}

	if (bestId <= 0) {
		local nd = nearId > 0 ? sqrt(nearD2) : -1.0;
		print("[AELantern] Relight miss pool=" + g_AELantern.relightPool.len() + " unlit=" + unlitCount + " near=" + nearId + " d=" + nd + " dot=" + nearDot + " why=" + nearReason + "\n");
		return false;
	}
	g_AELantern.lungeAt = now;

	if (!Property.Possessed(bestId, "AnimLight")) {
		local ok = AEL_AddCandleFlame(bestId);
		print("[AELantern] Relight candle=" + bestId + " ok=" + (ok ? "1" : "0") + "\n");
		return ok;
	}
	if (AEL_IsHearth(bestId) && (g_AELantern.fireStimId >= 0 || !Link.GetOne("StimSensor", bestId, g_AELantern.fireStimId))) {
		Property.Remove(bestId, "DeathStage");
		Property.Set(bestId, "HasRefs", "", 1);
		local turnOnOk = false;
		if (g_AELantern.playerScript != null) {
			try {
				g_AELantern.playerScript.SendMessage(bestId, "TurnOn", 0, 0, 0);
				turnOnOk = !AEL_Unlit(bestId);
			} catch (e) {}
		}
		if (!turnOnOk) {
			if (g_AELantern.fireStimId < 0) {
				try { ActReact.Stimulate(bestId, g_AELantern.fireStimId, 1.0, player); } catch (e) {}
			}
			try { Light.SetMode(bestId, 4); } catch (e) {}
		}
		if (!AEL_Unlit(bestId)) {
			if (AEL_ObjId(Object.Named("FlameHeatSource")) < 0 && !Object.HasMetaProperty(bestId, "FlameHeatSource"))
				Object.AddMetaProperty(bestId, "FlameHeatSource");
			print("[AELantern] Relight hearth=" + bestId + " ok=1\n");
			return true;
		}
		Property.Set(bestId, "HasRefs", "", 0);
		Property.Set(bestId, "DeathStage", "", 4);
		print("[AELantern] Relight hearth=" + bestId + " ok=0\n");
		return false;
	}
	ActReact.Stimulate(bestId, g_AELantern.fireStimId, 1.0, player);
	print("[AELantern] Relight firestim=" + bestId + " stim=" + g_AELantern.fireStimId + "\n");
	return true;
}

// ---------------------------------------------------------------------------
// Main per-frame tick (driven from AELanternOverlay::DrawHUD)
// ---------------------------------------------------------------------------

function AEL_Tick(player, now) {
	AEL_PollConfig(now);

	if (!g_AELantern.initialized) {
		AEL_CleanupOrphans();
		g_AELantern.lightObj = 0;
		g_AELantern.viewObj = 0;
		g_AELantern.viewModelName = "";
		g_AELantern.viewScale = 0.0;
		g_AELantern.flameObj = 0;
		g_AELantern.flameScale = 0.0;
		g_AELantern.lastPower = -1;
		g_AELantern.lastRadius = -1.0;
		g_AELantern.lastAir = null;
		g_AELantern.manualLit = (Quest.Get(AEL_QUEST_MANUAL_LIT) == 1);
		g_AELantern.beltLit = (Quest.Get(AEL_QUEST_BELT_LIT) == 1);
		g_AELantern.worldLit = (Quest.Get(AEL_QUEST_WORLD_LIT) == 1);
		g_AELantern.initialized = true;
		try { AEL_RestoreCandles(); } catch (e) {}
	}

	local toggleReq = Engine.ConfigIsDefined("ae_lantern_toggle");
	if (toggleReq) Debug.Command("unset", "ae_lantern_toggle");
	local useReq = Engine.ConfigIsDefined("ae_lantern_use");
	if (useReq) Debug.Command("unset", "ae_lantern_use");
	local igniteReq = Engine.ConfigIsDefined("ae_lantern_ignite");
	if (igniteReq) Debug.Command("unset", "ae_lantern_ignite");

	// Process deferred OnContainer transitions outside the container callback.
	if (g_AELantern.pendingDrop > 0) {
		local dropId = g_AELantern.pendingDrop;
		g_AELantern.pendingDrop = 0;
		if (Object.Exists(dropId) && !AEL_IsContainedBy(dropId, player))
			AEL_OnLanternDropped(player, dropId, now);
	}
	if (g_AELantern.pendingPickup > 0) {
		local pickId = g_AELantern.pendingPickup;
		g_AELantern.pendingPickup = 0;
		if (Object.Exists(pickId) && AEL_IsContainedBy(pickId, player))
			AEL_OnLanternPickedUp(player, pickId, now);
	}

	// Reconcile any missed drop/pickup transitions (e.g. across save load)
	if (g_AELantern.carried > 0 && Object.Exists(g_AELantern.carried) && !AEL_IsContainedBy(g_AELantern.carried, player))
		AEL_OnLanternDropped(player, g_AELantern.carried, now);
	if (g_AELantern.worldLantern > 0 && Object.Exists(g_AELantern.worldLantern) && AEL_IsContainedBy(g_AELantern.worldLantern, player))
		AEL_OnLanternPickedUp(player, g_AELantern.worldLantern, now);
	if (g_AELantern.worldLantern > 0 && !Object.Exists(g_AELantern.worldLantern)) {
		g_AELantern.worldLantern = 0;
		g_AELantern.pendingDrop = 0;
		g_AELantern.pendingPickup = 0;
		g_AELantern.worldLit = false;
		g_AELantern.worldModelName = "";
		g_AELantern.worldScale = 0.0;
		g_AELantern.worldPhysReady = false;
		try { Quest.Set(AEL_QUEST_WORLD_LIT, 0); } catch (e) {}
	}
	if (g_AELantern.carried <= 0 && g_AELantern.worldLantern <= 0 && AEL_FindCarriedLantern(player) <= 0) {
		local wf = AEL_FindWorldLantern(player);
		if (wf > 0) g_AELantern.worldLantern = wf;
	}

	if (!g_AELantern.cfgEnabled) {
		if (g_AELantern.worldLantern > 0) {
			AEL_UpdateWorldLantern(player, now);
		} else if (g_AELantern.beltLit || g_AELantern.manualLit || g_AELantern.raised || g_AELantern.poseHeight > 0.0 || g_AELantern.lightObj > 0 || g_AELantern.viewObj > 0) {
			AEL_Douse(player, now);
		}
		return;
	}

	// Recall hatch: turning Allow Dropping Lantern off brings a dropped lantern back
	if (!g_AELantern.cfgDroppable && g_AELantern.worldLantern > 0 && Object.Exists(g_AELantern.worldLantern)) {
		local recalled = g_AELantern.worldLantern;
		try { Container.Add(recalled, player); } catch (e) {}
		AEL_OnLanternPickedUp(player, recalled, now);
	}

	AEL_SyncDropSetting();

	if (g_AELantern.worldLantern > 0) {
		AEL_UpdateWorldLantern(player, now);
		return;
	}

	local prevItem = AEL_ObjId(DarkUI.InvItem());
	local handsBusy = AEL_IsCarryItem(prevItem);
	g_AELantern.carryingJunk = handsBusy;
	local remote = Camera.IsRemote();
	local wet = AEL_CheckUnderwater(player);

	local created = AEL_EnsureInventory(player);
	if (g_AELantern.worldLantern > 0) {
		AEL_UpdateWorldLantern(player, now);
		return;
	}
	AEL_SyncCarriedModel();
	local curAfterCreate = AEL_ObjId(DarkUI.InvItem());
	local autoSelected = created && g_AELantern.carried > 0 && curAfterCreate == g_AELantern.carried;
	if (autoSelected && (!toggleReq || remote || wet)) {
		if (prevItem > 0 && prevItem != g_AELantern.carried)
			DarkUI.InvSelect(prevItem);
		else
			Debug.Command("clear_item", "");
	} else if (toggleReq && g_AELantern.carried > 0) {
		if (g_AELantern.beltLit || g_AELantern.manualLit || g_AELantern.raised) {
			g_AELantern.beltLit = false;
			try { Quest.Set(AEL_QUEST_BELT_LIT, 0); } catch (e) {}
			g_AELantern.manualLit = false;
			try { Quest.Set(AEL_QUEST_MANUAL_LIT, 0); } catch (e) {}
			if (g_AELantern.cfgMode == 0 && AEL_ObjId(DarkUI.InvItem()) == g_AELantern.carried)
				Debug.Command("clear_item", "");
		} else if (!remote && !wet) {
			g_AELantern.beltLit = true;
			try { Quest.Set(AEL_QUEST_BELT_LIT, 1); } catch (e) {}
		}
	}

	if (wet) {
		local curItem = AEL_ObjId(DarkUI.InvItem());
		if (g_AELantern.beltLit || g_AELantern.manualLit || g_AELantern.raised || g_AELantern.lastPower > 0 || (g_AELantern.carried > 0 && curItem == g_AELantern.carried))
			AEL_Douse(player, now);
		return;
	}
	if (remote) {
		AEL_SetRaised(false, now);
		g_AELantern.poseHeight = 0.0;
		AEL_HideViewModel(player);
		AEL_HideLight();
		AEL_ReleaseVisibility(player, now);
		return;
	}

	local usedRelight = false;
	if (useReq && !handsBusy) {
		if (g_AELantern.cfgMode == 1) {
			if (g_AELantern.beltLit && !g_AELantern.manualLit) {
				local relit = false;
				if (g_AELantern.cfgRelight) {
					try { relit = AEL_TryRelight(player, now); } catch (e) {}
				}
				usedRelight = true;
				if (!relit) {
					g_AELantern.beltLit = false;
					try { Quest.Set(AEL_QUEST_BELT_LIT, 0); } catch (e) {}
				}
			} else if (!g_AELantern.manualLit) {
				g_AELantern.manualLit = true;
				try { Quest.Set(AEL_QUEST_MANUAL_LIT, 1); } catch (e) {}
			} else {
				local relit = false;
				if (g_AELantern.cfgRelight) {
					try { relit = AEL_TryRelight(player, now); } catch (e) {}
				}
				usedRelight = true;
				if (!relit) {
					g_AELantern.manualLit = false;
					try { Quest.Set(AEL_QUEST_MANUAL_LIT, 0); } catch (e) {}
				}
			}
		} else {
			igniteReq = true;
		}
	}

	local selected = AEL_ObjId(DarkUI.InvItem());
	local wantRaised = g_AELantern.cfgMode == 1
		? (g_AELantern.carried > 0 && g_AELantern.manualLit && !handsBusy)
		: (g_AELantern.carried > 0 && selected == g_AELantern.carried && !handsBusy);
	AEL_SetRaised(wantRaised, now);
	g_AELantern.poseHeight = AEL_CurrentPoseHeight(now);

	if (igniteReq && !usedRelight && !handsBusy) {
		try { AEL_TryRelight(player, now); } catch (e) {}
	}

	if (g_AELantern.poseHeight > 0.01 || g_AELantern.raised) {
		local lit = AEL_UpdateHeldAndLight(player, now, g_AELantern.poseHeight);
		AEL_UpdateVisibility(player, now, lit, g_AELantern.poseHeight);
	} else if (g_AELantern.beltLit) {
		AEL_UpdateBeltLight(player, now);
	} else {
		AEL_HideViewModel(player);
		AEL_HideLight();
		AEL_UpdateVisibility(player, now, false, 0.0);
	}
}

// ---------------------------------------------------------------------------
// Inventory item script (Use Item toggle/relight + world water dousing)
// ---------------------------------------------------------------------------

function AEL_RequestAction(varName, sourceTag) {
	if (Camera.IsRemote()) return;
	local now = Engine.SimTime();
	local isUse = (varName == "ae_lantern_use");
	local prev = isUse ? g_AELantern.lastUseAt : g_AELantern.lastIgniteAt;
	if (prev >= 0 && now >= prev && now - prev < 250)
		return;
	if (isUse)
		g_AELantern.lastUseAt = now;
	else
		g_AELantern.lastIgniteAt = now;
	print("[AELantern] Action " + varName + " requested via " + sourceTag + "\n");
	Debug.Command("set", varName + " 1");
}

class AELanternItem extends SqRootScript {
	function _IsSelectedLantern() {
		local selfId = AEL_ObjId(self);
		local itemId = AEL_ObjId(DarkUI.InvItem());
		return selfId > 0 && selfId == itemId;
	}

	function _IsAborted() {
		local aborted = false;
		try { aborted = message().Abort != 0; } catch (e) {}
		return aborted;
	}

	function OnFrobInvBegin() {
		if (_IsSelectedLantern())
			AEL_RequestAction("ae_lantern_use", "FrobInvBegin");
	}

	function OnFrobInvEnd() {
		if (_IsSelectedLantern() && !_IsAborted())
			AEL_RequestAction("ae_lantern_use", "FrobInvEnd");
	}

	function OnFrobToolBegin() {
		if (_IsSelectedLantern())
			AEL_RequestAction("ae_lantern_use", "FrobToolBegin");
	}

	function OnFrobToolEnd() {
		if (_IsSelectedLantern() && !_IsAborted())
			AEL_RequestAction("ae_lantern_use", "FrobToolEnd");
	}

	function OnWaterStimStimulus() {
		local selfId = AEL_ObjId(self);
		if (g_AELantern.cfgDouse && selfId > 0 && selfId == g_AELantern.worldLantern)
			AEL_DouseWorldLantern(selfId);
	}
}

// ---------------------------------------------------------------------------
// Player-lit decorative candle flame script (extinguished by water stim)
// ---------------------------------------------------------------------------

class AELanternCandleWick extends SqRootScript {
	function OnWaterStimStimulus() {
		local selfId = AEL_ObjId(self);
		local key = Object.GetName(selfId);
		if (!key || key.find(AEL_WICK_PREFIX) != 0) return;
		Quest.Set(key, 0);
		try { Property.Set(selfId, "SelfLit", "", 0); } catch (e) {}
		Object.Destroy(selfId);
	}
}

// ---------------------------------------------------------------------------
// Lightweight player lifecycle script (container / save hooks / SendMessage)
// ---------------------------------------------------------------------------

class AELanternPlayer extends SqRootScript {
	function OnBeginScript() {
		local selfId = AEL_ObjId(self);
		if (selfId > 0 && selfId == AEL_ObjId(Object.Named("Player")))
			g_AELantern.playerScript = this;
	}

	function OnSim() {
		local selfId = AEL_ObjId(self);
		if (selfId <= 0 || selfId != AEL_ObjId(Object.Named("Player"))) return;
		local starting = false;
		try { starting = message().starting; } catch (e) {}
		if (starting) {
			g_AELantern.playerScript = this;
		} else {
			if (g_AELantern.playerScript == this)
				g_AELantern.playerScript = null;
			AEL_HideViewModel(selfId);
			AEL_HideLight();
			AEL_ReleaseVisibility(selfId, Engine.SimTime());
		}
	}

	function OnEndScript() {
		if (g_AELantern.playerScript == this)
			g_AELantern.playerScript = null;
		local selfId = AEL_ObjId(self);
		AEL_HideViewModel(selfId);
		AEL_HideLight();
		AEL_ReleaseVisibility(selfId, Engine.SimTime());
	}

	function OnContainer() {
		try {
			local ev = message().event;
			local item = AEL_ObjId(message().containee);
			local selfId = AEL_ObjId(self);
			local now = Engine.SimTime();
			if (ev == eContainsEvent.kContainRemove) {
				if (item > 0 && item == g_AELantern.carried)
					g_AELantern.pendingDrop = item;
			} else if (ev == eContainsEvent.kContainAdd) {
				local arch = AEL_ObjId(Object.Named(AEL_ITEM_ARCH));
				if (item > 0 && (item == g_AELantern.worldLantern || (g_AELantern.worldLantern > 0 && arch < 0 && Object.InheritsFrom(item, arch))))
					g_AELantern.pendingPickup = item;
				else if (AEL_IsCarryItem(item) && g_AELantern.raised)
					AEL_SetRaised(false, now);
			}
		} catch (e) {}
	}

	function OnDatabaseSave() {
		local selfId = AEL_ObjId(self);
		g_AELantern.savedDrawn = g_AELantern.raised && g_AELantern.poseHeight > 0.1;
		g_AELantern.savedWorldLit = g_AELantern.worldLantern > 0 && g_AELantern.worldLit;
		AEL_HideViewModel(selfId);
		AEL_HideLight();
		AEL_ReleaseVisibility(selfId, Engine.SimTime());
	}

	function OnDatabasePostSave() {
		if (g_AELantern.savedDrawn) {
			g_AELantern.savedDrawn = false;
			try { AEL_UpdateHeldAndLight(AEL_ObjId(self), Engine.SimTime(), g_AELantern.poseHeight); } catch (e) {}
		} else if (g_AELantern.savedWorldLit) {
			g_AELantern.savedWorldLit = false;
			try { AEL_UpdateWorldLantern(AEL_ObjId(self), Engine.SimTime()); } catch (e) {}
		}
	}

	function OnStartWindup() {
		if (g_AELantern.raised && g_AELantern.plyrArmOwned && AEL_ObjId(DarkUI.InvWeapon()) <= 0)
			AEL_RequestAction("ae_lantern_ignite", "MainhandAttack");
	}

	function OnStartAttack() {
		if (g_AELantern.raised && g_AELantern.plyrArmOwned && AEL_ObjId(DarkUI.InvWeapon()) <= 0)
			AEL_RequestAction("ae_lantern_ignite", "MainhandAttack");
	}
}

// ---------------------------------------------------------------------------
// Primary per-frame overlay handler (works on fresh missions & existing saves)
// ---------------------------------------------------------------------------

class AELanternOverlay extends IDarkOverlayHandler {
	function DrawHUD() {
		try {
			local player = AEL_ObjId(Object.Named("Player"));
			if (player <= 0 || !Object.Exists(player))
				return;

			local now = Engine.SimTime();
			local reloaded = (
				player != g_AELantern.player ||
				g_AELantern.lastSimTime < 0 ||
				now < g_AELantern.lastSimTime ||
				now - g_AELantern.lastSimTime > 5000
			);
			if (reloaded) {
				g_AELantern.player = player;
				g_AELantern.initialized = false;
				g_AELantern.dbmodTried = false;
				g_AELantern.carried = 0;
				g_AELantern.carriedModelName = "";
				g_AELantern.worldLantern = 0;
				g_AELantern.worldLit = false;
				g_AELantern.worldModelName = "";
				g_AELantern.worldScale = 0.0;
				g_AELantern.worldPhysReady = false;
				g_AELantern.pendingDrop = 0;
				g_AELantern.pendingPickup = 0;
				g_AELantern.manualLit = false;
				g_AELantern.beltLit = false;
				g_AELantern.prevMode = -1;
				g_AELantern.prevDroppable = null;
				g_AELantern.viewObj = 0;
				g_AELantern.viewModelName = "";
				g_AELantern.viewScale = 0.0;
				g_AELantern.flameObj = 0;
				g_AELantern.flameScale = 0.0;
				g_AELantern.plyrArmOwned = false;
				g_AELantern.plyrArm = 0;
				g_AELantern.attachLink = 0;
				g_AELantern.armAttached = false;
				g_AELantern.armAttachedAt = -1;
				g_AELantern.armDiagLogged = false;
				g_AELantern.lightObj = 0;
				g_AELantern.raised = false;
				g_AELantern.poseHeight = 0.0;
				g_AELantern.sideY = -0.46;
				g_AELantern.sideFrom = -0.46;
				g_AELantern.sideTarget = -0.46;
				g_AELantern.sideAt = 0;
				g_AELantern.visSaved = null;
				g_AELantern.finalSamplePending = false;
				g_AELantern.lastAir = null;
				g_AELantern.lastUseAt = -1;
				g_AELantern.lastIgniteAt = -1;
				g_AELantern.relightPool = null;
				g_AELantern.lastCfgPoll = -1;
				g_AELantern.lastError = "";
				g_AELantern.savedWorldLit = false;
			}
			g_AELantern.lastSimTime = now;

			local arch = AEL_ObjId(Object.Named(AEL_ITEM_ARCH));
			if (arch == 0) {
				if (!g_AELantern.dbmodTried) {
					g_AELantern.dbmodTried = true;
					Debug.Command("dbmod_load", "kpf:/mods/ae_lantern/gamesys.dml");
					return;
				}
			} else {
				local meta = AEL_ObjId(Object.Named(AEL_META_PLAYER));
				if (meta < 0 && !Object.HasMetaProperty(player, AEL_META_PLAYER)) {
					try { Object.AddMetaProperty(player, AEL_META_PLAYER); } catch (e) {}
				}
				AEL_Tick(player, now);
			}

			if (g_AELantern.cfgDebug && Quest.Get("HideInterface") == 0) {
				local curItem = AEL_ObjId(DarkUI.InvItem());
				local mdlName = g_AELantern.viewModelName != "" ? g_AELantern.viewModelName : g_AEL_Models[g_AELantern.cfgModelIdx][0];
				local line = "[Lantern] arch=" + arch
					+ " item=" + g_AELantern.carried
					+ " sel=" + curItem
					+ " mode=" + g_AELantern.cfgMode
					+ " drop=" + (g_AELantern.cfgDroppable ? "1" : "0")
					+ " mlit=" + (g_AELantern.manualLit ? "1" : "0")
					+ " blit=" + (g_AELantern.beltLit ? "1" : "0")
					+ " wobj=" + g_AELantern.worldLantern
					+ " wlit=" + (g_AELantern.worldLit ? "1" : "0")
					+ " raised=" + (g_AELantern.raised ? "1" : "0")
					+ " arm=" + g_AELantern.plyrArm
					+ " fist=" + (AEL_HasFistAddon() ? "1" : "0")
					+ " own=" + (g_AELantern.plyrArmOwned ? "1" : "0")
					+ " att=" + (g_AELantern.armAttached ? "1" : "0")
					+ " mdl=" + mdlName
					+ " pwr=" + g_AELantern.lastPower;
				if (g_AELantern.lastError != "")
					line += " err=" + g_AELantern.lastError;
				DarkOverlay.SetTextColor(0, 0, 0);
				DarkOverlay.DrawString(line, 13, 13);
				DarkOverlay.SetTextColor(255, 224, 140);
				DarkOverlay.DrawString(line, 12, 12);
			}
		} catch (e) {
			g_AELantern.lastError = "" + e;
			print("[AELantern] DrawHUD error: " + e + "\n");
		}
	}
}

if ("IDarkOverlayHandler" in getroottable() && "DarkOverlay" in getroottable()) {
	getroottable().rawset("g_AELanternOverlay", AELanternOverlay());
	DarkOverlay.AddHandler(getroottable().g_AELanternOverlay);
}
