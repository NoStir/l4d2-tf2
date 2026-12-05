/**
 * TF2 Classes for L4D2 — Engineer (prototype)
 *
 * Metal, and the three buildings: Sentry Gun, Dispenser and Teleporters.
 * Hit your own building with a melee weapon (your "wrench"), or press USE
 * while looking at it, to repair it, restock it and upgrade it to level 3.
 *
 * Commands (Engineer only):
 *   sm_build   / !build   [1-4]   Build menu, or build directly (bindable)
 *   sm_destroy / !destroy [1-4]   Destroy one of your buildings
 *
 * Requires tf2classes.smx.
 *
 * With tf2c_assets.vpk the buildings follow TF2's own flow (Valve's
 * source-sdk-2013, src/game/server/tf/tf_obj*.cpp): a build model plays its
 * assembling animation, the finished model goes in when it's done, each upgrade
 * plays the upgrade model for 1.5 s, the dispenser gets its metal meter screens
 * and heal beams, and teleporters spin up, blur and point at their exit.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <tf2classes>

#define PLUGIN_VERSION  "0.7.1"
#define TEAM_SURVIVOR   2
#define TEAM_INFECTED   3
#define MAX_EDICTS      2048

enum
{
	BLD_SENTRY = 0,
	BLD_DISPENSER,
	BLD_TELE_ENTRANCE,
	BLD_TELE_EXIT,
	BLD_COUNT
};

static const char g_sBldName[BLD_COUNT][] = { "Sentry Gun", "Dispenser", "Teleporter Entrance", "Teleporter Exit" };
static const char g_sBldShort[BLD_COUNT][] = { "Sentry", "Dispenser", "Tele In", "Tele Out" };
static const int g_iBldCost[BLD_COUNT] = { 130, 100, 50, 50 };
static const float g_fBuildTime[BLD_COUNT] = { 5.0, 4.0, 3.0, 3.0 };

// Stock L4D2 stand-ins, used when the server doesn't have tf2c_assets.vpk.
static const char g_sBldModel[BLD_COUNT][] =
{
	"models/w_models/weapons/w_minigun.mdl",      // mounted minigun, barrel along +X
	"models/props/terror/ammo_stack.mdl",
	"models/props_street/manhole_cover.mdl",
	"models/props_street/manhole_cover.mdl"
};

// TF2 models from tf2c_assets.vpk, as tf_obj_sentrygun.h / tf_obj_dispenser.h /
// tf_obj_teleporter.h use them: a building model (assembling animation), a finished
// model per level, and an upgrading model per level.
static const char g_sTF2BuildModel[BLD_COUNT][] =
{
	"models/buildables/sentry1_heavy.mdl",
	"models/buildables/dispenser.mdl",
	"models/buildables/teleporter.mdl",
	"models/buildables/teleporter.mdl"
};
static const char g_sTF2LevelModel[BLD_COUNT][3][44] =
{
	{ "models/buildables/sentry1.mdl", "models/buildables/sentry2.mdl", "models/buildables/sentry3.mdl" },
	{ "models/buildables/dispenser_light.mdl", "models/buildables/dispenser_lvl2_light.mdl", "models/buildables/dispenser_lvl3_light.mdl" },
	{ "models/buildables/teleporter_light.mdl", "models/buildables/teleporter_light.mdl", "models/buildables/teleporter_light.mdl" },
	{ "models/buildables/teleporter_light.mdl", "models/buildables/teleporter_light.mdl", "models/buildables/teleporter_light.mdl" }
};
static const char g_sTF2UpgradeModel[BLD_COUNT][3][44] =
{
	{ "", "models/buildables/sentry2_heavy.mdl", "models/buildables/sentry3_heavy.mdl" },
	{ "", "models/buildables/dispenser_lvl2.mdl", "models/buildables/dispenser_lvl3.mdl" },
	{ "", "", "" },
	{ "", "", "" }
};
// Animation lengths, so they can be stretched to this mod's times.
static const float g_fBuildAnimLength[BLD_COUNT]   = { 5.0, 10.0, 10.0, 10.0 };   // "build"
static const float g_fUpgradeAnimLength[BLD_COUNT] = { 1.5, 1.2, 0.0, 0.0 };      // "upgrade"
#define TF2_UPGRADE_TIME     1.5    // objects.txt UpgradeDuration; the building is inactive meanwhile
#define TF2_BLUE_SKIN        1
#define DISPENSER_SCREEN_MODEL "models/tf2c/dispenser_screen.mdl"   // built by tools/make_screen_model.py

// teleporter_light bodygroups (m_nBody = blur * 1 + arrow * 2) and its arrow pose parameter
#define TELE_BODY_BLUR       1
#define TELE_BODY_ARROW      2
#define TELE_STATE_IDLE      0      // no partner: spins down
#define TELE_STATE_READY     1      // spins up to full speed
#define TELE_STATE_RECHARGE  2      // just used: spins down to 15% and back up

// Stock L4D2 sounds (fallback)
#define SND_SENTRY_FIRE  "weapons/50cal/50cal_shoot.wav"
#define SND_BLIP         "buttons/blip1.wav"
#define SND_WRENCH       "physics/metal/metal_box_impact_hard1.wav"
#define SND_TELEPORT     "ambient/energy/zap1.wav"
#define BEAM_SPRITE      "materials/sprites/laserbeam.vmt"

// TF2 sounds from tf2c_assets.vpk
static const char g_sTF2Shoot[3][] = { "tf2c/sentry_shoot.wav", "tf2c/sentry_shoot2.wav", "tf2c/sentry_shoot3.wav" };
#define TF2_SND_ROCKET        "tf2c/sentry_rocket.wav"
#define TF2_SND_SPOT          "tf2c/sentry_spot.wav"
#define TF2_SND_EMPTY         "tf2c/sentry_empty.wav"
#define TF2_SND_EXPLODE       "tf2c/sentry_explode.wav"
#define TF2_SND_TELE_EXPLODE  "tf2c/teleporter_explode.wav"
#define TF2_SND_TELE_SEND     "tf2c/teleporter_send.wav"
#define TF2_SND_TELE_RECEIVE  "tf2c/teleporter_receive.wav"
#define TF2_SND_TELE_READY    "tf2c/teleporter_ready.wav"
#define TF2_SND_METAL         "tf2c/dispenser_generate_metal.wav"
#define TF2_SND_WRENCH_OK     "tf2c/wrench_hit_build_success1.wav"
#define TF2_SND_WRENCH_OK2    "tf2c/wrench_hit_build_success2.wav"
#define TF2_SND_WRENCH_FAIL   "tf2c/wrench_hit_build_fail.wav"
#define TF2_SND_BUILT         "tf2c/sentry_finish.wav"          // Building_Sentrygun.Built: built and every upgrade
#define TF2_SND_DISP_IDLE     "tf2c/dispenser_idle.wav"         // looping hum while active
#define TF2_SND_DISP_HEAL     "tf2c/dispenser_heal.wav"         // looping while healing anyone
#define TF2_SND_DISP_EXPLODE  "tf2c/dispenser_explode.wav"
static const char g_sTF2Scan[3][] = { "tf2c/sentry_scan.wav", "tf2c/sentry_scan2.wav", "tf2c/sentry_scan3.wav" };
static const char g_sTF2TeleSpin[3][] = { "tf2c/teleporter_spin.wav", "tf2c/teleporter_spin2.wav", "tf2c/teleporter_spin3.wav" };

// Per level; index 0 is level 1.
static const int   g_iLevelHealth[3]     = { 150, 180, 216 };
static const float g_fSentryInterval[3]  = { 0.25, 0.125, 0.125 };
static const int   g_iSentryMaxAmmo[3]   = { 150, 200, 200 };
static const int   g_iDispenserHeal[3]   = { 2, 3, 4 };          // HP per second
static const float g_fDispenserAmmo[3]   = { 0.05, 0.075, 0.10 }; // share of max reserve per second
static const int   g_iDispenserMetal[3]  = { 40, 50, 60 };       // to an Engineer per second, and stock refill every 6 s (TF2)
static const float g_fTeleRecharge[3]    = { 10.0, 5.0, 3.0 };

#define METAL_MAX            200
#define UPGRADE_METAL        200
#define WRENCH_UPGRADE       25
#define WRENCH_REPAIR_HP     60      // per hit, 3 HP per metal
#define WRENCH_SHELLS        40      // per hit, 1 metal each
#define WRENCH_ROCKETS       8       // per hit, 2 metal each
#define WRENCH_COOLDOWN      0.6
#define SENTRY_MAX_ROCKETS   20
#define SENTRY_RANGE         1100.0
#define SENTRY_HEIGHT        42.0    // placeholder model
#define SENTRY_TRACK_RATE    180.0   // degrees per second while tracking (TF2: base 6 x 30)
#define SENTRY_IDLE_RATE     45.0    // degrees per second while sweeping (TF2: base 6 x 5..10)
#define SENTRY_PITCH_RATE    90.0    // TF2 is 30; faster here because infected close in quickly
#define SENTRY_FIRE_CONE     20.0    // only fires once aimed this close
#define SENTRY_SWEEP         50.0    // idle sweep, degrees either side
#define SENTRY_ROCKET_DELAY  3.0
#define ROCKET_RADIUS        150.0
#define DISPENSER_RANGE      128.0
#define DISPENSER_MAX_METAL  400     // TF2 DISPENSER_MAX_METAL_AMMO
#define DISPENSER_START_METAL 25
#define DISPENSER_REFILL_TIME 6.0
#define BUILD_DISTANCE       64.0
#define USE_RANGE            100.0
#define THINK_INTERVAL       0.1

// Buildings, per owner (entity references).
int   g_iBuilding[MAXPLAYERS + 1][BLD_COUNT];
int   g_iMetal[MAXPLAYERS + 1];
float g_fNextWrench[MAXPLAYERS + 1];
int   g_iLastButtons[MAXPLAYERS + 1];

// Building state, per entity index.
bool  g_bIsBuilding[MAX_EDICTS];
int   g_iBldOwner[MAX_EDICTS];
int   g_iBldType[MAX_EDICTS];
int   g_iBldLevel[MAX_EDICTS];
int   g_iBldHealth[MAX_EDICTS];
int   g_iBldUpgrade[MAX_EDICTS];
bool  g_bBuilt[MAX_EDICTS];
float g_fBuildDone[MAX_EDICTS];
int   g_iSentryAmmo[MAX_EDICTS];
int   g_iSentryRockets[MAX_EDICTS];
int   g_iSentryTarget[MAX_EDICTS];
float g_fNextFire[MAX_EDICTS];
float g_fNextRocket[MAX_EDICTS];
float g_fNextRetarget[MAX_EDICTS];
bool  g_bWarnedAmmo[MAX_EDICTS];
float g_fTeleReady[MAX_EDICTS];
bool  g_bTeleReadySound[MAX_EDICTS];
float g_fNextMetal[MAX_EDICTS];
float g_fBaseYaw[MAX_EDICTS];      // facing when built
float g_fAimYaw[MAX_EDICTS];       // sentry aim, relative to g_fBaseYaw
float g_fAimPitch[MAX_EDICTS];     // sentry aim, degrees up

float g_fUpgradeDone[MAX_EDICTS];  // > now while the upgrade animation plays
bool  g_bSweepLeft[MAX_EDICTS];    // sentry idle sweep direction
int   g_iScreen[MAX_EDICTS];       // dispenser: its metal meter (entity reference)
int   g_iDispMetal[MAX_EDICTS];    // dispenser: metal stock
float g_fNeedle[MAX_EDICTS];       // dispenser: meter needle 0..1, eased toward the stock
float g_fNextRefill[MAX_EDICTS];
int   g_iHealMask[MAX_EDICTS];     // dispenser: clients being healed (bit per client)
int   g_iTeleState[MAX_EDICTS];
float g_fTeleStateTime[MAX_EDICTS];
float g_fTeleSpin[MAX_EDICTS];     // teleporter arm spin (animation playback rate 0..1)
int   g_iSpinSoundLevel[MAX_EDICTS];  // level of the spin loop playing, -1 if none

// SENTRYGUN_EYE_OFFSET_LEVEL_1/2/3 in TF2's tf_shareddefs.h
static const float g_fTF2MuzzleHeight[3] = { 32.0, 40.0, 46.0 };

// Sentry firing, as TF2's CObjectSentrygun::Fire does it: level 1 fires from "muzzle",
// levels 2-3 alternate "muzzle_l" and "muzzle_r", rockets leave from "rocket_l".
// Attachment numbers are 1-based in each model's attachment order.
static const int g_iMuzzleAttach[3][2] = { { 4, 4 }, { 1, 2 }, { 1, 2 } };
// The same muzzles at rest (forward, left, up), read from the models' idle_off pose,
// for the server's bullet traces. Players' games draw tracers and flashes from the
// real, animated attachments.
static const float g_fMuzzleRest[3][3] = { { 18.8, 2.0, 35.2 }, { 28.1, 13.2, 44.6 }, { 34.2, 14.7, 51.2 } };
static const float g_fRocketRest[3] = { -5.8, 0.0, 66.3 };
static const char g_sSentryAnim[3][] = { "idle_off", "tf2c_fire", "tf2c_fire_empty" };   // tf2c_* added by build_assets.py
#define SENTRY_ANIM_IDLE     0
#define SENTRY_ANIM_FIRE     1
#define SENTRY_ANIM_EMPTY    2
#define SENTRY_ANIM_ROCKET   3       // level 3 rocket pod recoil, guns switched by pose parameter
// tf2c_fire_rocket (added by build_assets.py): the TF2 "fire_rocket" recoil over one cycle,
// with the guns' fire loop in each third. idle_off's cycle is 29/30 s (30 frames at 30 fps),
// so this rate makes the cycle 3 s, TF2's fire_rocket length and rocket interval.
#define SENTRY_ROCKET_ANIM      "tf2c_fire_rocket"
#define SENTRY_ROCKET_ANIM_TIME 3.0
#define SENTRY_ROCKET_ANIM_RATE (29.0 / 30.0 / SENTRY_ROCKET_ANIM_TIME)
#define SENTRY_GUNS_POSE        2       // "tf2c_guns": 0 idle, 1 firing, 2 empty (range 0..2)
#define SENTRY_FIRE_HOLD     0.35    // keep the fire animation going this long after the last shot
#define SENTRY_ROCKET_MODEL  "models/buildables/sentry3_rockets.mdl"
#define SENTRY_ROCKET_SPEED  1100.0  // TF2's rocket launch speed
#define PATTACH_ABSORIGIN_FOLLOW  1
#define PATTACH_POINT_FOLLOW      4
#define PARTICLE_DISPATCH_FROM_ENTITY 1

bool  g_bMuzzleAlt[MAX_EDICTS];      // next level 2-3 shot comes from muzzle_r
int   g_iSentryAnim[MAX_EDICTS];     // SENTRY_ANIM_*, -1 while another model/animation is showing
float g_fFireAnimUntil[MAX_EDICTS];
float g_fRocketAnimUntil[MAX_EDICTS];
float g_fNextEmptyClick[MAX_EDICTS];

// Rockets in flight
ArrayList g_hRockets;
float g_fRocketImpact[MAX_EDICTS];
float g_fRocketEnd[MAX_EDICTS][3];
int   g_iRocketOwner[MAX_EDICTS];

// Effect and particle string-table indices (L4D2's own weapon_fx.pcf particles)
int g_iEffectParticle = -1;
int g_iPartFlashRifle = -1;
int g_iPartRocketTrail = -1;

int   g_iBeamSprite;
float g_fNextSecond;
bool  g_bTF2Assets;                // tf2c_assets.vpk is on the server
bool  g_bTF2Sounds;                // sound/tf2c/ is on the server
ConVar g_cvUseTF2Assets;

ConVar g_cvSentryDamage;
ConVar g_cvRocketDamage;
ConVar g_cvHordeDamage;
ConVar g_cvHordeDamageMax;
ConVar g_cvHealthScale;
ConVar g_cvInfectedDamageScale;
ConVar g_cvAmmoPileMetal;
ConVar g_cvHud;
ConVar g_cvPillsDecay;
ConVar g_cvAmmoRifle, g_cvAmmoSmg, g_cvAmmoShotgun, g_cvAmmoAutoShotgun;
ConVar g_cvAmmoHunting, g_cvAmmoSniper, g_cvAmmoGrenade;

public Plugin myinfo =
{
	name        = "TF2 Classes for L4D2: Engineer",
	author      = "TF2 Classes mod team",
	description = "Engineer metal, sentry, dispenser and teleporters",
	version     = PLUGIN_VERSION,
	url         = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	if (GetEngineVersion() != Engine_Left4Dead2)
	{
		strcopy(error, err_max, "This plugin only supports Left 4 Dead 2.");
		return APLRes_SilentFailure;
	}
	return APLRes_Success;
}

public void OnPluginStart()
{
	g_cvSentryDamage  = CreateConVar("tf2c_sentry_damage", "20", "Damage per sentry bullet.", FCVAR_NONE, true, 0.0);
	g_cvRocketDamage  = CreateConVar("tf2c_sentry_rocket_damage", "100", "Level 3 sentry rocket damage at the center of the blast.", FCVAR_NONE, true, 0.0);
	g_cvHordeDamage   = CreateConVar("tf2c_building_horde_damage", "1", "Damage per second each common infected touching a building deals to it.", FCVAR_NONE, true, 0.0);
	g_cvHordeDamageMax = CreateConVar("tf2c_building_horde_damage_max", "6", "Most damage per second the horde can deal to one building, however many are crowding it.", FCVAR_NONE, true, 0.0);
	g_cvHealthScale   = CreateConVar("tf2c_building_health_scale", "2.0", "Multiplier on TF2's building health (150/180/216).", FCVAR_NONE, true, 0.1);
	g_cvInfectedDamageScale = CreateConVar("tf2c_building_infected_damage_scale", "0.5", "Multiplier on damage Special Infected deal to buildings.", FCVAR_NONE, true, 0.0);
	g_cvAmmoPileMetal = CreateConVar("tf2c_engi_ammopile_metal", "200", "Metal an Engineer gets from an ammo pile (200 = full).", FCVAR_NONE, true, 0.0);
	g_cvHud           = CreateConVar("tf2c_engi_hud", "1", "Show the Engineer's metal and building status.", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvUseTF2Assets  = CreateConVar("tf2c_engi_tf2_assets", "1", "Use the TF2 building models and sounds when tf2c_assets.vpk is installed. Takes effect on map change.", FCVAR_NONE, true, 0.0, true, 1.0);

	g_cvPillsDecay      = FindConVar("pain_pills_decay_rate");
	g_cvAmmoRifle       = FindConVar("ammo_assaultrifle_max");
	g_cvAmmoSmg         = FindConVar("ammo_smg_max");
	g_cvAmmoShotgun     = FindConVar("ammo_shotgun_max");
	g_cvAmmoAutoShotgun = FindConVar("ammo_autoshotgun_max");
	g_cvAmmoHunting     = FindConVar("ammo_huntingrifle_max");
	g_cvAmmoSniper      = FindConVar("ammo_sniperrifle_max");
	g_cvAmmoGrenade     = FindConVar("ammo_grenadelauncher_max");

	RegConsoleCmd("sm_build",   Cmd_Build,   "Engineer: build menu, or sm_build <1-4>");
	RegConsoleCmd("sm_destroy", Cmd_Destroy, "Engineer: destroy a building, or sm_destroy <1-4>");

	HookEvent("ammo_pickup", Event_AmmoPickup);
	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);

	ResetAllBuildings();
	for (int i = 1; i <= MaxClients; i++)
		g_iMetal[i] = METAL_MAX;
}

public void OnMapStart()
{
	for (int i = 0; i < BLD_COUNT; i++)
		PrecacheModel(g_sBldModel[i], true);
	g_iBeamSprite = PrecacheModel(BEAM_SPRITE, true);
	PrecacheSound(SND_SENTRY_FIRE, true);
	PrecacheSound(SND_BLIP, true);
	PrecacheSound(SND_WRENCH, true);
	PrecacheSound(SND_TELEPORT, true);

	g_bTF2Assets = g_cvUseTF2Assets.BoolValue && FileExists("models/buildables/sentry1.mdl", true);
	if (g_bTF2Assets)
	{
		for (int t = 0; t < BLD_COUNT; t++)
		{
			PrecacheModel(g_sTF2BuildModel[t], true);
			for (int l = 0; l < 3; l++)
			{
				PrecacheModel(g_sTF2LevelModel[t][l], true);
				if (g_sTF2UpgradeModel[t][l][0])
					PrecacheModel(g_sTF2UpgradeModel[t][l], true);
			}
		}
		PrecacheModel("models/buildables/sentry1_animations.mdl", true);
		PrecacheModel(DISPENSER_SCREEN_MODEL, true);
		PrecacheModel(SENTRY_ROCKET_MODEL, true);
		// The building models list these gibs; precaching them now avoids a hitch the first time each is built.
		char gib[64];
		for (int i = 1; i <= 4; i++)
		{
			FormatEx(gib, sizeof(gib), "models/buildables/gibs/sentry1_gib%d.mdl", i);
			PrecacheModel(gib, true);
			FormatEx(gib, sizeof(gib), "models/buildables/gibs/sentry2_gib%d.mdl", i);
			PrecacheModel(gib, true);
			FormatEx(gib, sizeof(gib), "models/buildables/gibs/teleporter_gib%d.mdl", i);
			PrecacheModel(gib, true);
		}
		for (int i = 1; i <= 5; i++)
		{
			FormatEx(gib, sizeof(gib), "models/buildables/gibs/dispenser_gib%d.mdl", i);
			PrecacheModel(gib, true);
		}
		PrecacheModel("models/buildables/gibs/sentry3_gib1.mdl", true);
	}
	else
	{
		LogMessage("TF2 building models not found (install tf2c_assets.vpk); using stock L4D2 stand-ins.");
	}

	// TF2 sounds are loose files in sound/tf2c/ (L4D2 won't play new sounds from an add-on VPK).
	// The server offers them as downloads so players get them when they join.
	g_bTF2Sounds = g_cvUseTF2Assets.BoolValue && FileExists("sound/tf2c/sentry_shoot.wav", false);
	if (g_bTF2Sounds)
	{
		for (int i = 0; i < 3; i++)
			PrecacheTF2Sound(g_sTF2Shoot[i]);
		PrecacheTF2Sound(TF2_SND_ROCKET);
		PrecacheTF2Sound(TF2_SND_SPOT);
		PrecacheTF2Sound(TF2_SND_EMPTY);
		PrecacheTF2Sound(TF2_SND_EXPLODE);
		PrecacheTF2Sound(TF2_SND_TELE_EXPLODE);
		PrecacheTF2Sound(TF2_SND_TELE_SEND);
		PrecacheTF2Sound(TF2_SND_TELE_RECEIVE);
		PrecacheTF2Sound(TF2_SND_TELE_READY);
		PrecacheTF2Sound(TF2_SND_METAL);
		PrecacheTF2Sound(TF2_SND_WRENCH_OK);
		PrecacheTF2Sound(TF2_SND_WRENCH_OK2);
		PrecacheTF2Sound(TF2_SND_WRENCH_FAIL);
		PrecacheTF2Sound(TF2_SND_BUILT);
		PrecacheTF2Sound(TF2_SND_DISP_IDLE);
		PrecacheTF2Sound(TF2_SND_DISP_HEAL);
		PrecacheTF2Sound(TF2_SND_DISP_EXPLODE);
		for (int i = 0; i < 3; i++)
		{
			PrecacheTF2Sound(g_sTF2Scan[i]);
			PrecacheTF2Sound(g_sTF2TeleSpin[i]);
		}
	}
	else
	{
		LogMessage("TF2 sounds not found in sound/tf2c/ on the server; using stock L4D2 sounds.");
	}

	g_iEffectParticle   = GetStringTableIndex("EffectDispatch", "ParticleEffect");
	// One-shot flash (every emitter in it is instantaneous), like TF2's muzzle_sentry.
	// Not weapon_muzzle_flash_minigun: it emits until stopped, so one per shot piles up.
	g_iPartFlashRifle   = GetStringTableIndex("ParticleEffectNames", "weapon_muzzle_flash_assaultrifle");
	g_iPartRocketTrail  = GetStringTableIndex("ParticleEffectNames", "weapon_grenadelauncher_trail");

	if (g_hRockets == null)
		g_hRockets = new ArrayList();
	g_hRockets.Clear();

	ResetAllBuildings();
	g_fNextSecond = 0.0;
	CreateTimer(THINK_INTERVAL, Timer_Think, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

void ResetAllBuildings()
{
	for (int i = 0; i < MAX_EDICTS; i++)
		g_bIsBuilding[i] = false;
	for (int c = 0; c <= MAXPLAYERS; c++)
		for (int t = 0; t < BLD_COUNT; t++)
			g_iBuilding[c][t] = INVALID_ENT_REFERENCE;
}

public void OnClientPutInServer(int client)
{
	g_iMetal[client] = METAL_MAX;
	g_fNextWrench[client] = 0.0;
	g_iLastButtons[client] = 0;
}

public void OnClientDisconnect(int client)
{
	DestroyAllBuildings(client, false);
}

public void TF2C_OnClassChanged(int client, int oldClass, int newClass)
{
	// Like TF2: changing class takes your buildings down.
	if (oldClass == TF2C_CLASS_ENGINEER && newClass != TF2C_CLASS_ENGINEER)
		DestroyAllBuildings(client, true);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	for (int i = 1; i <= MaxClients; i++)
		g_iMetal[i] = METAL_MAX;
}

public void Event_AmmoPickup(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0 && IsEngineer(client))
		TakeAmmoPileMetal(client);
}

/**
 * The game only fires ammo_pickup when your gun was missing ammo, so pressing
 * USE on an ammo pile is also checked directly (see OnPlayerRunCmd).
 */
void TakeAmmoPileMetal(int client)
{
	if (g_iMetal[client] >= METAL_MAX)
		return;
	AddMetal(client, g_cvAmmoPileMetal.IntValue);
	EmitSoundToClient(client, SND_BLIP);
	PrintHintText(client, "Metal: %d/%d", g_iMetal[client], METAL_MAX);
}

int FindAmmoPileInReach(int client)
{
	float eye[3], eyeAng[3], fwd[3], pos[3], dir[3];
	GetClientEyePosition(client, eye);
	GetClientEyeAngles(client, eyeAng);
	GetAngleVectors(eyeAng, fwd, NULL_VECTOR, NULL_VECTOR);

	int pile = -1;
	while ((pile = FindEntityByClassname(pile, "weapon_ammo_spawn")) != -1)
	{
		GetEntPropVector(pile, Prop_Data, "m_vecAbsOrigin", pos);
		SubtractVectors(pos, eye, dir);
		if (GetVectorLength(dir) > USE_RANGE)
			continue;
		NormalizeVector(dir, dir);
		if (GetVectorDotProduct(dir, fwd) >= 0.7)
			return pile;
	}
	return -1;
}

void PrecacheTF2Sound(const char[] sound)
{
	PrecacheSound(sound, true);
	char path[PLATFORM_MAX_PATH];
	FormatEx(path, sizeof(path), "sound/%s", sound);
	AddFileToDownloadsTable(path);
}

int BuildingMaxHealth(int level)
{
	return RoundToCeil(g_iLevelHealth[level] * g_cvHealthScale.FloatValue);
}

// ---------------------------------------------------------------------------
// Commands and menus
// ---------------------------------------------------------------------------

public Action Cmd_Build(int client, int args)
{
	if (!CheckEngineer(client))
		return Plugin_Handled;

	if (args >= 1)
	{
		int type = GetCmdArgInt(1) - 1;
		if (type >= 0 && type < BLD_COUNT)
			TryBuild(client, type);
		else
			ReplyToCommand(client, "[TF2C] Usage: sm_build <1 Sentry | 2 Dispenser | 3 Tele Entrance | 4 Tele Exit>");
		return Plugin_Handled;
	}

	Menu menu = new Menu(MenuHandler_Build);
	menu.SetTitle("Build  (Metal: %d/%d)", g_iMetal[client], METAL_MAX);
	char info[4], display[64];
	for (int t = 0; t < BLD_COUNT; t++)
	{
		IntToString(t, info, sizeof(info));
		bool built = GetBuilding(client, t) != -1;
		if (built)
			FormatEx(display, sizeof(display), "%s  (built)", g_sBldName[t]);
		else
			FormatEx(display, sizeof(display), "%s  (%d metal)", g_sBldName[t], g_iBldCost[t]);
		menu.AddItem(info, display, (built || g_iMetal[client] < g_iBldCost[t]) ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);
	}
	menu.ExitButton = true;
	menu.Display(client, 20);
	return Plugin_Handled;
}

public int MenuHandler_Build(Menu menu, MenuAction action, int param1, int param2)
{
	if (action == MenuAction_Select)
	{
		char info[4];
		menu.GetItem(param2, info, sizeof(info));
		TryBuild(param1, StringToInt(info));
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

public Action Cmd_Destroy(int client, int args)
{
	if (!CheckEngineer(client))
		return Plugin_Handled;

	if (args >= 1)
	{
		int type = GetCmdArgInt(1) - 1;
		int ent = (type >= 0 && type < BLD_COUNT) ? GetBuilding(client, type) : -1;
		if (ent != -1)
			DestroyBuilding(ent, true);
		else
			ReplyToCommand(client, "[TF2C] You don't have that building.");
		return Plugin_Handled;
	}

	Menu menu = new Menu(MenuHandler_Destroy);
	menu.SetTitle("Destroy a building");
	char info[4];
	for (int t = 0; t < BLD_COUNT; t++)
	{
		IntToString(t, info, sizeof(info));
		menu.AddItem(info, g_sBldName[t], GetBuilding(client, t) != -1 ? ITEMDRAW_DEFAULT : ITEMDRAW_DISABLED);
	}
	menu.ExitButton = true;
	menu.Display(client, 20);
	return Plugin_Handled;
}

public int MenuHandler_Destroy(Menu menu, MenuAction action, int param1, int param2)
{
	if (action == MenuAction_Select)
	{
		char info[4];
		menu.GetItem(param2, info, sizeof(info));
		int ent = GetBuilding(param1, StringToInt(info));
		if (ent != -1)
			DestroyBuilding(ent, true);
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

bool CheckEngineer(int client)
{
	if (client == 0 || !IsClientInGame(client))
		return false;
	if (!IsEngineer(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 Only the \x05Engineer\x01 can build. Type \x05!class\x01 to switch.");
		return false;
	}
	return true;
}

// ---------------------------------------------------------------------------
// Building
// ---------------------------------------------------------------------------

void TryBuild(int client, int type)
{
	if (!IsLiveSurvivor(client) || IsIncapped(client) || IsPinned(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 You can't build right now.");
		return;
	}
	if (GetBuilding(client, type) != -1)
	{
		PrintToChat(client, "\x04[TF2C]\x01 You already have a %s. Use \x05!destroy\x01 to rebuild it.", g_sBldName[type]);
		return;
	}
	if (g_iMetal[client] < g_iBldCost[type])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Not enough metal (%d/%d).", g_iMetal[client], g_iBldCost[type]);
		return;
	}

	float pos[3], ang[3];
	if (!FindBuildSpot(client, pos, ang))
		return;

	if (SpawnBuilding(client, type, pos, ang) != -1)
		g_iMetal[client] -= g_iBldCost[type];
}

/** Finds clear, flat ground just in front of the player. Prints why if not. */
bool FindBuildSpot(int client, float pos[3], float ang[3])
{
	float origin[3], eye[3], fwd[3];
	GetClientAbsOrigin(client, origin);
	GetClientEyeAngles(client, eye);
	ang[0] = 0.0;
	ang[1] = eye[1];
	ang[2] = 0.0;
	GetAngleVectors(ang, fwd, NULL_VECTOR, NULL_VECTOR);

	float from[3], ahead[3];
	from = origin;
	from[2] += 32.0;
	for (int i = 0; i < 2; i++)
		ahead[i] = from[i] + fwd[i] * BUILD_DISTANCE;
	ahead[2] = from[2];

	TR_TraceRayFilter(from, ahead, MASK_PLAYERSOLID, RayType_EndPoint, Filter_WorldAndProps, client);
	if (TR_DidHit())
	{
		PrintToChat(client, "\x04[TF2C]\x01 Not enough room here.");
		return false;
	}

	float below[3];
	below = ahead;
	below[2] -= 96.0;
	TR_TraceRayFilter(ahead, below, MASK_PLAYERSOLID, RayType_EndPoint, Filter_WorldAndProps, client);
	if (!TR_DidHit())
	{
		PrintToChat(client, "\x04[TF2C]\x01 There's no ground there.");
		return false;
	}

	float normal[3];
	TR_GetEndPosition(pos);
	TR_GetPlaneNormal(null, normal);
	if (normal[2] < 0.7)
	{
		PrintToChat(client, "\x04[TF2C]\x01 The ground is too steep.");
		return false;
	}

	// Room for the building itself (blocked by players, props and infected).
	float check[3];
	check = pos;
	check[2] += 10.0;   // clears gentle slopes
	TR_TraceHull(check, check, { -20.0, -20.0, 0.0 }, { 20.0, 20.0, 48.0 }, MASK_PLAYERSOLID);
	if (TR_DidHit() || TR_StartSolid())
	{
		PrintToChat(client, "\x04[TF2C]\x01 Something is in the way.");
		return false;
	}
	return true;
}

int SpawnBuilding(int client, int type, const float pos[3], const float ang[3])
{
	int ent = CreateEntityByName("prop_dynamic_override");
	if (ent == -1 || ent >= MAX_EDICTS)
	{
		if (ent != -1)
			RemoveEntity(ent);
		return -1;
	}

	DispatchKeyValue(ent, "model", g_bTF2Assets ? g_sTF2BuildModel[type] : g_sBldModel[type]);
	DispatchKeyValue(ent, "solid", "6");
	DispatchKeyValue(ent, "disableshadows", "1");
	DispatchKeyValue(ent, "HoldAnimation", "1");   // stop on the last frame of build/upgrade
	if (g_bTF2Assets)
		DispatchKeyValue(ent, "skin", "1");        // BLU team colors
	TeleportEntity(ent, pos, ang, NULL_VECTOR);
	DispatchSpawn(ent);

	SetEntProp(ent, Prop_Data, "m_takedamage", 2);
	SDKHook(ent, SDKHook_OnTakeDamage, Building_OnTakeDamage);
	if (g_bTF2Assets)
	{
		// ACT_OBJ_ASSEMBLING: the toolbox unfolds over the build time.
		PlayAnimation(ent, "build", g_fBuildAnimLength[type] / g_fBuildTime[type]);
	}
	else
	{
		SetEntityRenderMode(ent, RENDER_TRANSCOLOR);
		SetEntityRenderColor(ent, 255, 255, 255, 110);
	}

	float now = GetGameTime();
	g_fBaseYaw[ent]       = ang[1];
	g_fAimYaw[ent]        = 0.0;
	g_fAimPitch[ent]      = 0.0;
	g_bTeleReadySound[ent] = false;
	g_fUpgradeDone[ent]   = 0.0;
	g_bSweepLeft[ent]     = false;
	g_iScreen[ent]        = INVALID_ENT_REFERENCE;
	g_iDispMetal[ent]     = 0;
	g_fNeedle[ent]        = 0.0;
	g_fNextRefill[ent]    = 0.0;
	g_iHealMask[ent]      = 0;
	g_iTeleState[ent]     = TELE_STATE_IDLE;
	g_fTeleStateTime[ent] = 0.0;
	g_fTeleSpin[ent]      = 0.0;
	g_iSpinSoundLevel[ent] = -1;
	g_bMuzzleAlt[ent]     = false;
	g_iSentryAnim[ent]    = -1;
	g_fFireAnimUntil[ent] = 0.0;
	g_fRocketAnimUntil[ent] = 0.0;
	g_fNextEmptyClick[ent] = 0.0;
	g_bIsBuilding[ent]    = true;
	g_iBldOwner[ent]      = client;
	g_iBldType[ent]       = type;
	g_iBldLevel[ent]      = 0;
	g_iBldHealth[ent]     = BuildingMaxHealth(0);
	g_iBldUpgrade[ent]    = 0;
	g_bBuilt[ent]         = false;
	g_fBuildDone[ent]     = now + g_fBuildTime[type];
	g_iSentryAmmo[ent]    = 0;
	g_iSentryRockets[ent] = 0;
	g_iSentryTarget[ent]  = INVALID_ENT_REFERENCE;
	g_fNextFire[ent]      = 0.0;
	g_fNextRocket[ent]    = 0.0;
	g_fNextRetarget[ent]  = 0.0;
	g_bWarnedAmmo[ent]    = false;
	g_fTeleReady[ent]     = 0.0;
	g_fNextMetal[ent]     = now + 5.0;

	g_iBuilding[client][type] = EntIndexToEntRef(ent);
	UpdateGlow(ent);
	EmitSoundToAll(g_bTF2Sounds ? TF2_SND_WRENCH_OK : SND_WRENCH, ent);
	return ent;
}

void FinishConstruction(int ent)
{
	g_bBuilt[ent] = true;
	int type = g_iBldType[ent];
	if (g_bTF2Assets)
	{
		ApplyLevelModel(ent);
	}
	else
	{
		SetEntityRenderColor(ent, 255, 255, 255, 255);
	}
	if (type == BLD_SENTRY)
	{
		g_iSentryAmmo[ent] = g_iSentryMaxAmmo[0];
		SetSentryAim(ent);
		EmitSoundToAll(g_bTF2Sounds ? TF2_SND_BUILT : SND_BLIP, ent);
	}
	else
	{
		EmitSoundToAll(SND_BLIP, ent);
	}

	if (type == BLD_DISPENSER)
	{
		float now = GetGameTime();
		g_iDispMetal[ent]  = DISPENSER_START_METAL;
		g_fNeedle[ent]     = float(DISPENSER_START_METAL) / DISPENSER_MAX_METAL;
		g_fNextRefill[ent] = now + 3.0;    // TF2's first RefillThink
		g_fNextMetal[ent]  = now;
		CreateDispenserScreen(ent);
		if (g_bTF2Sounds)
			EmitSoundToAll(TF2_SND_DISP_IDLE, ent, SNDCHAN_STATIC, SNDLEVEL_NORMAL);
	}
	UpdateGlow(ent);

	int owner = g_iBldOwner[ent];
	if (IsClientInGame(owner))
		PrintToChat(owner, "\x04[TF2C]\x01 %s ready.", g_sBldName[g_iBldType[ent]]);
}

void UpgradeBuilding(int ent)
{
	if (g_iBldLevel[ent] >= 2)
		return;

	int lvl = ++g_iBldLevel[ent];
	g_iBldUpgrade[ent] = 0;
	g_iBldHealth[ent]  = BuildingMaxHealth(lvl);
	if (g_iBldType[ent] == BLD_SENTRY)
	{
		g_iSentryAmmo[ent] = g_iSentryMaxAmmo[lvl];
		g_bWarnedAmmo[ent] = false;
		// TF2's StartUpgrading, level 3: m_iAmmoRockets = SENTRYGUN_MAX_ROCKETS.
		if (lvl == 2)
			g_iSentryRockets[ent] = SENTRY_MAX_ROCKETS;
	}
	StartUpgradeAnimation(ent);
	UpdateGlow(ent);
	EmitSoundToAll(g_bTF2Sounds ? TF2_SND_BUILT : SND_BLIP, ent);

	int owner = g_iBldOwner[ent];
	int type  = g_iBldType[ent];
	if (IsClientInGame(owner))
		PrintToChat(owner, "\x04[TF2C]\x01 %s upgraded to \x05level %d\x01.", g_sBldName[type], lvl + 1);

	// Both teleporter ends share a level, like TF2.
	if (type == BLD_TELE_ENTRANCE || type == BLD_TELE_EXIT)
	{
		int other = GetBuilding(owner, type == BLD_TELE_ENTRANCE ? BLD_TELE_EXIT : BLD_TELE_ENTRANCE);
		if (other != -1 && g_bBuilt[other] && g_iBldLevel[other] < lvl)
		{
			g_iBldLevel[other]   = lvl;
			g_iBldUpgrade[other] = 0;
			g_iBldHealth[other]  = BuildingMaxHealth(lvl);
			StartUpgradeAnimation(other);
			UpdateGlow(other);
		}
	}
}

/**
 * TF2's StartUpgrading: the building is inactive for TF2_UPGRADE_TIME while the
 * upgrading model (sentry2_heavy, dispenser_lvl2, ...) plays its "upgrade"
 * animation; FinishUpgrade then swaps in the finished model.
 */
void StartUpgradeAnimation(int ent)
{
	g_fUpgradeDone[ent] = GetGameTime() + TF2_UPGRADE_TIME;
	if (!g_bTF2Assets)
		return;

	int type = g_iBldType[ent];
	int lvl  = g_iBldLevel[ent];
	if (g_sTF2UpgradeModel[type][lvl][0])
	{
		SetEntityModel(ent, g_sTF2UpgradeModel[type][lvl]);
		g_iSentryAnim[ent] = -1;
		SetEntProp(ent, Prop_Send, "m_nSkin", TF2_BLUE_SKIN);
		SetEntProp(ent, Prop_Send, "m_nBody", 0);
		PlayAnimation(ent, "upgrade", g_fUpgradeAnimLength[type] / TF2_UPGRADE_TIME);
		if (type == BLD_SENTRY)
			SetSentryAim(ent);   // the heavy models aim too; keep the gun where it was
	}
}

void FinishUpgrade(int ent)
{
	g_fUpgradeDone[ent] = 0.0;
	if (g_bTF2Assets)
		ApplyLevelModel(ent);
}

bool IsUpgrading(int ent)
{
	return g_fUpgradeDone[ent] > 0.0;
}

/** TF2's finished model for the building's level, running its ACT_OBJ_RUNNING animation. */
void ApplyLevelModel(int ent)
{
	int type = g_iBldType[ent];
	int lvl  = g_iBldLevel[ent];
	SetEntityModel(ent, g_sTF2LevelModel[type][lvl]);
	SetEntProp(ent, Prop_Send, "m_nSkin", TF2_BLUE_SKIN);
	SetEntProp(ent, Prop_Send, "m_nBody", 0);

	switch (type)
	{
		case BLD_SENTRY:
		{
			PlayAnimation(ent, "idle_off", 1.0);   // its aim layers follow the pose parameters
			g_iSentryAnim[ent] = SENTRY_ANIM_IDLE;
			g_bMuzzleAlt[ent] = false;
			SetSentryAim(ent);
		}
		case BLD_DISPENSER:
		{
			PlayAnimation(ent, "ref", 1.0);
		}
		default:
		{
			// The arms spin by animation speed, which TeleporterThink sets each tick.
			PlayAnimation(ent, "running", g_fTeleSpin[ent]);
		}
	}
}

void PlayAnimation(int ent, const char[] sequence, float rate)
{
	SetVariantString(sequence);
	AcceptEntityInput(ent, "SetAnimation");
	SetEntPropFloat(ent, Prop_Send, "m_flPlaybackRate", rate);
}

void DamageBuilding(int ent, int amount)
{
	if (amount <= 0)
		return;
	g_iBldHealth[ent] -= amount;
	if (g_iBldHealth[ent] <= 0)
		DestroyBuilding(ent, true);
	else
		UpdateGlow(ent);
}

void DestroyBuilding(int ent, bool explode)
{
	int owner = g_iBldOwner[ent];
	int type  = g_iBldType[ent];

	if (explode)
	{
		float pos[3];
		GetEntPropVector(ent, Prop_Data, "m_vecAbsOrigin", pos);
		pos[2] += 16.0;
		ExplosionEffect(pos);
		if (g_bTF2Sounds)
		{
			if (type == BLD_DISPENSER)
				EmitAmbientSound(TF2_SND_DISP_EXPLODE, pos);
			else if (type == BLD_SENTRY)
				EmitAmbientSound(TF2_SND_EXPLODE, pos);
			else
				EmitAmbientSound(TF2_SND_TELE_EXPLODE, pos);
		}
		if (owner > 0 && owner <= MaxClients && IsClientInGame(owner))
			PrintToChat(owner, "\x04[TF2C]\x01 Your %s was destroyed!", g_sBldName[type]);
	}

	StopBuildingSounds(ent);
	ClearBuilding(ent);
	RemoveEntity(ent);
}

void StopBuildingSounds(int ent)
{
	if (!g_bTF2Sounds)
		return;
	if (g_iBldType[ent] == BLD_DISPENSER)
	{
		StopSound(ent, SNDCHAN_STATIC, TF2_SND_DISP_IDLE);
		StopSound(ent, SNDCHAN_WEAPON, TF2_SND_DISP_HEAL);
	}
	else if (g_iSpinSoundLevel[ent] >= 0)
	{
		StopSound(ent, SNDCHAN_WEAPON, g_sTF2TeleSpin[g_iSpinSoundLevel[ent]]);
		g_iSpinSoundLevel[ent] = -1;
	}
}

void DestroyAllBuildings(int client, bool explode)
{
	for (int t = 0; t < BLD_COUNT; t++)
	{
		int ent = GetBuilding(client, t);
		if (ent != -1)
			DestroyBuilding(ent, explode);
	}
}

void ClearBuilding(int ent)
{
	if (!g_bIsBuilding[ent])
		return;
	g_bIsBuilding[ent] = false;

	int screen = EntRefToEntIndex(g_iScreen[ent]);
	if (screen != INVALID_ENT_REFERENCE && screen > 0)
		RemoveEntity(screen);
	g_iScreen[ent] = INVALID_ENT_REFERENCE;
	int owner = g_iBldOwner[ent];
	int type  = g_iBldType[ent];
	if (owner > 0 && owner <= MaxClients && EntRefToEntIndex(g_iBuilding[owner][type]) == ent)
		g_iBuilding[owner][type] = INVALID_ENT_REFERENCE;
}

public void OnEntityDestroyed(int entity)
{
	if (entity > 0 && entity < MAX_EDICTS)
		g_fRocketImpact[entity] = 0.0;
	if (entity > 0 && entity < MAX_EDICTS && g_bIsBuilding[entity])
		ClearBuilding(entity);
}

int GetBuilding(int client, int type)
{
	int ent = EntRefToEntIndex(g_iBuilding[client][type]);
	if (ent == INVALID_ENT_REFERENCE || ent <= 0 || !g_bIsBuilding[ent])
	{
		g_iBuilding[client][type] = INVALID_ENT_REFERENCE;
		return -1;
	}
	return ent;
}

void UpdateGlow(int ent)
{
	if (!HasEntProp(ent, Prop_Send, "m_iGlowType"))
		return;

	int r = 90, g = 160, b = 255;                       // healthy: blue
	if (!g_bBuilt[ent])
	{
		r = 200; g = 200; b = 200;                      // under construction: grey
	}
	else if (g_iBldHealth[ent] * 2 < BuildingMaxHealth(g_iBldLevel[ent]))
	{
		r = 255; g = 70; b = 50;                        // below half: red
	}
	SetEntProp(ent, Prop_Send, "m_iGlowType", 3);
	SetEntProp(ent, Prop_Send, "m_nGlowRange", 1800);
	SetEntProp(ent, Prop_Send, "m_glowColorOverride", r | (g << 8) | (b << 16));
}

// ---------------------------------------------------------------------------
// Damage and the wrench
// ---------------------------------------------------------------------------

public Action Building_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype)
{
	if (!g_bIsBuilding[victim])
		return Plugin_Continue;

	if (attacker >= 1 && attacker <= MaxClients && IsClientInGame(attacker))
	{
		if (attacker == g_iBldOwner[victim] && (damagetype & (DMG_CLUB | DMG_SLASH)) && IsHoldingMelee(attacker))
			WrenchHit(attacker, victim);
		else if (GetClientTeam(attacker) == TEAM_INFECTED)
			DamageBuilding(victim, RoundToCeil(damage * g_cvInfectedDamageScale.FloatValue));
	}
	else if (IsCommonInfected(attacker))
	{
		DamageBuilding(victim, RoundToCeil(damage * g_cvInfectedDamageScale.FloatValue));
	}

	// Health is tracked by the plugin; survivors can't hurt buildings.
	return Plugin_Handled;
}

void WrenchHit(int client, int ent)
{
	float now = GetGameTime();
	if (now < g_fNextWrench[client])
		return;
	g_fNextWrench[client] = now + WRENCH_COOLDOWN;

	if (!g_bBuilt[ent])
	{
		g_fBuildDone[ent] -= 1.0;   // hitting a blueprint speeds it up
		WrenchSound(ent, true);
		return;
	}

	int lvl = g_iBldLevel[ent];
	int metalBefore = g_iMetal[client];

	// 1. Repair
	int missing = BuildingMaxHealth(lvl) - g_iBldHealth[ent];
	if (missing > 0 && g_iMetal[client] > 0)
	{
		int hp = IntMin(IntMin(missing, WRENCH_REPAIR_HP), g_iMetal[client] * 3);
		g_iMetal[client] -= (hp + 2) / 3;
		g_iBldHealth[ent] += hp;
		UpdateGlow(ent);
	}

	// 2. Restock the sentry
	if (g_iBldType[ent] == BLD_SENTRY)
	{
		int shells = IntMin(IntMin(g_iSentryMaxAmmo[lvl] - g_iSentryAmmo[ent], WRENCH_SHELLS), g_iMetal[client]);
		if (shells > 0)
		{
			g_iSentryAmmo[ent] += shells;
			g_iMetal[client] -= shells;
			g_bWarnedAmmo[ent] = false;
		}
		if (lvl == 2)
		{
			int rockets = IntMin(IntMin(SENTRY_MAX_ROCKETS - g_iSentryRockets[ent], WRENCH_ROCKETS), g_iMetal[client] / 2);
			if (rockets > 0)
			{
				g_iSentryRockets[ent] += rockets;
				g_iMetal[client] -= rockets * 2;
			}
		}
	}

	// 3. Upgrade
	if (lvl < 2 && g_iMetal[client] > 0)
	{
		int add = IntMin(IntMin(WRENCH_UPGRADE, g_iMetal[client]), UPGRADE_METAL - g_iBldUpgrade[ent]);
		g_iBldUpgrade[ent] += add;
		g_iMetal[client] -= add;
		if (g_iBldUpgrade[ent] >= UPGRADE_METAL)
			UpgradeBuilding(ent);
	}

	// Building still exists: UpgradeBuilding never removes it.
	WrenchSound(ent, g_iMetal[client] < metalBefore);
}

/** TF2's "clank" when the hit did something, "thunk" when it didn't. */
void WrenchSound(int ent, bool worked)
{
	if (!g_bTF2Sounds)
		EmitSoundToAll(SND_WRENCH, ent);
	else if (!worked)
		EmitSoundToAll(TF2_SND_WRENCH_FAIL, ent);
	else
		EmitSoundToAll(GetRandomInt(0, 1) ? TF2_SND_WRENCH_OK : TF2_SND_WRENCH_OK2, ent);
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	int last = g_iLastButtons[client];
	g_iLastButtons[client] = buttons;

	// USE on your own building works like a wrench hit, so any weapon will do.
	if ((buttons & IN_USE) && !(last & IN_USE) && IsEngineer(client) && IsLiveSurvivor(client) && !IsIncapped(client))
	{
		int ent = FindUsableBuilding(client);
		if (ent != -1)
			WrenchHit(client, ent);
		else if (FindAmmoPileInReach(client) != -1)
			TakeAmmoPileMetal(client);
	}
	return Plugin_Continue;
}

int FindUsableBuilding(int client)
{
	float eye[3], eyeAng[3], fwd[3];
	GetClientEyePosition(client, eye);
	GetClientEyeAngles(client, eyeAng);
	GetAngleVectors(eyeAng, fwd, NULL_VECTOR, NULL_VECTOR);

	int best = -1;
	float bestDist = USE_RANGE;
	for (int t = 0; t < BLD_COUNT; t++)
	{
		int ent = GetBuilding(client, t);
		if (ent == -1)
			continue;

		float pos[3], dir[3];
		GetEntPropVector(ent, Prop_Data, "m_vecAbsOrigin", pos);
		pos[2] += 16.0;
		SubtractVectors(pos, eye, dir);
		float dist = GetVectorLength(dir);
		if (dist >= bestDist)
			continue;
		NormalizeVector(dir, dir);
		if (GetVectorDotProduct(dir, fwd) < 0.6)
			continue;
		best = ent;
		bestDist = dist;
	}
	return best;
}

// ---------------------------------------------------------------------------
// Think
// ---------------------------------------------------------------------------

public Action Timer_Think(Handle timer)
{
	float now = GetGameTime();
	bool secondTick = now >= g_fNextSecond;
	if (secondTick)
		g_fNextSecond = now + 1.0;

	RocketThink(now);

	for (int client = 1; client <= MaxClients; client++)
	{
		for (int t = 0; t < BLD_COUNT; t++)
		{
			int ent = GetBuilding(client, t);
			if (ent == -1)
				continue;

			if (secondTick)
			{
				HordeDamage(ent);
				if (!g_bIsBuilding[ent])
					continue;   // destroyed by the horde
			}

			if (!g_bBuilt[ent])
			{
				if (now >= g_fBuildDone[ent])
					FinishConstruction(ent);
				continue;
			}

			if (IsUpgrading(ent) && now >= g_fUpgradeDone[ent])
				FinishUpgrade(ent);

			switch (t)
			{
				case BLD_SENTRY:    { if (!IsUpgrading(ent)) SentryThink(client, ent, now); }
				case BLD_DISPENSER: DispenserThink(ent, now, secondTick);
				default:            TeleporterThink(client, ent, now);
			}
		}

		if (secondTick && g_cvHud.BoolValue && IsClientInGame(client) && !IsFakeClient(client)
			&& IsEngineer(client) && GetClientTeam(client) == TEAM_SURVIVOR)
		{
			ShowHud(client);
		}
	}
	return Plugin_Continue;
}

/** Common infected crowding a building chip away at it. */
void HordeDamage(int ent)
{
	float amount = g_cvHordeDamage.FloatValue;
	if (amount <= 0.0)
		return;

	float pos[3], other[3];
	GetEntPropVector(ent, Prop_Data, "m_vecAbsOrigin", pos);
	int count = 0;
	int common = -1;
	while ((common = FindEntityByClassname(common, "infected")) != -1)
	{
		if (GetEntProp(common, Prop_Data, "m_iHealth") <= 0)
			continue;
		GetEntPropVector(common, Prop_Data, "m_vecAbsOrigin", other);
		if (GetVectorDistance(pos, other, true) < 56.0 * 56.0)
			count++;
	}
	if (count > 0)
	{
		float total = amount * count;
		float cap = g_cvHordeDamageMax.FloatValue;
		if (cap > 0.0 && total > cap)
			total = cap;
		DamageBuilding(ent, RoundToCeil(total));
	}
}

void ShowHud(int client)
{
	char buf[256];
	FormatEx(buf, sizeof(buf), "Metal: %d/%d", g_iMetal[client], METAL_MAX);

	for (int t = 0; t < BLD_COUNT; t++)
	{
		int ent = GetBuilding(client, t);
		if (ent == -1)
			continue;

		if (!g_bBuilt[ent])
		{
			Format(buf, sizeof(buf), "%s\n%s: building...", buf, g_sBldShort[t]);
			continue;
		}

		int lvl = g_iBldLevel[ent];
		Format(buf, sizeof(buf), "%s\n%s L%d  %d/%d HP", buf, g_sBldShort[t], lvl + 1, g_iBldHealth[ent], BuildingMaxHealth(lvl));
		if (IsUpgrading(ent))
			Format(buf, sizeof(buf), "%s  upgrading...", buf);
		if (t == BLD_DISPENSER)
			Format(buf, sizeof(buf), "%s  %d metal", buf, g_iDispMetal[ent]);
		if (t == BLD_SENTRY)
		{
			Format(buf, sizeof(buf), "%s  %d ammo", buf, g_iSentryAmmo[ent]);
			if (lvl == 2)
				Format(buf, sizeof(buf), "%s  %d rockets", buf, g_iSentryRockets[ent]);
		}
		if (lvl < 2)
			Format(buf, sizeof(buf), "%s  (upgrade %d/%d)", buf, g_iBldUpgrade[ent], UPGRADE_METAL);
	}
	PrintHintText(client, "%s", buf);
}

// ---------------------------------------------------------------------------
// Sentry
// ---------------------------------------------------------------------------

void SentryThink(int owner, int sentry, float now)
{
	float muzzle[3];
	GetSentryMuzzle(sentry, muzzle);

	int target = EntRefToEntIndex(g_iSentryTarget[sentry]);
	if (target != INVALID_ENT_REFERENCE && (!IsValidTarget(target) || !CanSentrySee(sentry, muzzle, target)))
		target = INVALID_ENT_REFERENCE;

	if (target == INVALID_ENT_REFERENCE)
	{
		g_iSentryTarget[sentry] = INVALID_ENT_REFERENCE;
		if (now >= g_fFireAnimUntil[sentry])
			SetSentryAnim(sentry, SENTRY_ANIM_IDLE);
		// Idle: sweep 50 degrees either side and "ping" at each end, like TF2.
		float bound = g_bSweepLeft[sentry] ? SENTRY_SWEEP : -SENTRY_SWEEP;
		TurnSentry(sentry, bound, 0.0, SENTRY_IDLE_RATE);
		if (FloatAbs(NormalizeAngle(bound - g_fAimYaw[sentry])) < 0.5)
		{
			g_bSweepLeft[sentry] = !g_bSweepLeft[sentry];
			if (g_bTF2Sounds)
				EmitSoundToAll(g_sTF2Scan[g_iBldLevel[sentry]], sentry, SNDCHAN_ITEM, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.75);
		}
		if (now < g_fNextRetarget[sentry])
			return;
		g_fNextRetarget[sentry] = now + 0.25;
		target = FindSentryTarget(sentry, muzzle);
		if (target == -1)
			return;
		g_iSentryTarget[sentry] = EntIndexToEntRef(target);
		g_fNextFire[sentry] = now;
		if (g_bTF2Sounds)
			EmitSoundToAll(TF2_SND_SPOT, sentry);
	}

	float wantYaw, wantPitch;
	GetAimAngles(sentry, muzzle, target, wantYaw, wantPitch);
	if (!TurnSentry(sentry, wantYaw, wantPitch, SENTRY_TRACK_RATE))
	{
		if (now >= g_fFireAnimUntil[sentry])
			SetSentryAnim(sentry, SENTRY_ANIM_IDLE);
		return;   // still turning toward the target
	}

	int lvl = g_iBldLevel[sentry];

	// TF2 fires rockets first (every 3 s at level 3), then shells.
	if (lvl == 2 && g_iSentryRockets[sentry] > 0 && now >= g_fNextRocket[sentry])
	{
		SentryRocket(owner, sentry, target);
		g_iSentryRockets[sentry]--;
		g_fNextRocket[sentry] = now + SENTRY_ROCKET_DELAY;
		// TF2: AddGesture(ACT_RANGE_ATTACK2), the pod's recoil, with every rocket.
		StartRocketAnim(sentry, now, g_iSentryAmmo[sentry] > 0 ? SENTRY_ANIM_FIRE : SENTRY_ANIM_EMPTY);
	}

	if (g_iSentryAmmo[sentry] <= 0)
	{
		// TF2: the "fire_empty" animation and a dry click while it has a target.
		SetSentryAnim(sentry, SENTRY_ANIM_EMPTY);
		if (now >= g_fNextEmptyClick[sentry])
		{
			g_fNextEmptyClick[sentry] = now + 0.5;
			if (g_bTF2Sounds)
				EmitSoundToAll(TF2_SND_EMPTY, sentry, SNDCHAN_STATIC);
		}
		if (!g_bWarnedAmmo[sentry])
		{
			if (IsClientInGame(owner))
				PrintToChat(owner, "\x04[TF2C]\x01 Your sentry is \x05out of ammo\x01! Hit it with your wrench.");
			g_bWarnedAmmo[sentry] = true;
		}
		return;
	}

	float interval = g_fSentryInterval[lvl];
	if (g_fNextFire[sentry] < now - interval)
		g_fNextFire[sentry] = now;

	for (int shots = 0; shots < 2 && now >= g_fNextFire[sentry] && g_iSentryAmmo[sentry] > 0; shots++)
	{
		SentryShoot(owner, sentry, target);
		g_iSentryAmmo[sentry]--;
		g_fNextFire[sentry] += interval;
		g_fFireAnimUntil[sentry] = now + SENTRY_FIRE_HOLD;
		SetSentryAnim(sentry, SENTRY_ANIM_FIRE);
	}
}

/**
 * Switches between TF2's aiming idle and the patched aim+fire sequences. While the rocket
 * pod's recoil is playing, the guns are switched by pose parameter instead, so the recoil
 * isn't restarted (players' games run the animation, so its cycle can't be carried over).
 */
void SetSentryAnim(int sentry, int anim)
{
	if (!g_bTF2Assets || g_iSentryAnim[sentry] == -1 || g_iSentryAnim[sentry] == anim)
		return;
	if (anim == SENTRY_ANIM_EMPTY && g_iBldLevel[sentry] == 0)
		anim = SENTRY_ANIM_IDLE;   // sentry1 has no fire_empty animation (TF2 shows nothing either)
	if (g_iSentryAnim[sentry] == SENTRY_ANIM_ROCKET && GetGameTime() < g_fRocketAnimUntil[sentry])
	{
		SetSentryGuns(sentry, anim);
		return;
	}
	if (g_iSentryAnim[sentry] == anim)
		return;
	PlayAnimation(sentry, g_sSentryAnim[anim], 1.0);
	SetSentryAim(sentry);
	g_iSentryAnim[sentry] = anim;
}

/** Plays the level 3 rocket pod recoil for one rocket, with the guns in the given state. */
void StartRocketAnim(int sentry, float now, int guns)
{
	if (!g_bTF2Assets || g_iSentryAnim[sentry] == -1 || g_iBldLevel[sentry] != 2)
		return;
	PlayAnimation(sentry, SENTRY_ROCKET_ANIM, SENTRY_ROCKET_ANIM_RATE);
	SetSentryAim(sentry);
	SetSentryGuns(sentry, guns);
	g_iSentryAnim[sentry] = SENTRY_ANIM_ROCKET;
	g_fRocketAnimUntil[sentry] = now + SENTRY_ROCKET_ANIM_TIME;
}

/** The guns' layer in tf2c_fire_rocket: SENTRY_ANIM_IDLE, _FIRE or _EMPTY. */
void SetSentryGuns(int sentry, int anim)
{
	float pose = 0.0;
	if (anim == SENTRY_ANIM_FIRE)
		pose = 0.5;
	else if (anim == SENTRY_ANIM_EMPTY)
		pose = 1.0;
	SetEntPropFloat(sentry, Prop_Send, "m_flPoseParameter", pose, SENTRY_GUNS_POSE);
}

int FindSentryTarget(int sentry, const float muzzle[3])
{
	int best = -1;
	float bestScore = SENTRY_RANGE * SENTRY_RANGE;
	float pos[3];

	// Special infected count as half as far away, so they're shot first.
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsValidTarget(i))
			continue;
		GetAimPoint(i, pos);
		float distSq = GetVectorDistance(muzzle, pos, true);
		if (distSq > SENTRY_RANGE * SENTRY_RANGE)
			continue;
		float score = distSq * 0.25;
		if (score < bestScore && CanSentrySee(sentry, muzzle, i))
		{
			best = i;
			bestScore = score;
		}
	}

	int common = -1;
	while ((common = FindEntityByClassname(common, "infected")) != -1)
	{
		if (GetEntProp(common, Prop_Data, "m_iHealth") <= 0)
			continue;
		GetAimPoint(common, pos);
		float distSq = GetVectorDistance(muzzle, pos, true);
		if (distSq < bestScore && CanSentrySee(sentry, muzzle, common))
		{
			best = common;
			bestScore = distSq;
		}
	}
	return best;
}

void SentryShoot(int owner, int sentry, int target)
{
	int lvl = g_iBldLevel[sentry];
	bool right = lvl > 0 && g_bMuzzleAlt[sentry];
	g_bMuzzleAlt[sentry] = !right && lvl > 0;

	float src[3];
	GetBarrelPoint(sentry, g_fMuzzleRest[lvl][0], right ? -g_fMuzzleRest[lvl][1] : g_fMuzzleRest[lvl][1], g_fMuzzleRest[lvl][2], src);

	// TF2 sentries have no spread: straight at the target.
	float aim[3], dir[3], to[3], end[3];
	GetAimPoint(target, aim);
	MakeVectorFromPoints(src, aim, dir);
	NormalizeVector(dir, dir);
	for (int i = 0; i < 3; i++)
		to[i] = src[i] + dir[i] * (SENTRY_RANGE + 64.0);

	TR_TraceRayFilter(src, to, MASK_SHOT, RayType_EndPoint, Filter_SentryShot, sentry);
	TR_GetEndPosition(end);
	int hit = TR_DidHit() ? TR_GetEntityIndex() : -1;

	if (hit > 0 && IsValidTarget(hit))
		SDKHooks_TakeDamage(hit, sentry, DamageAttacker(owner, sentry), g_cvSentryDamage.FloatValue, DMG_BULLET, -1, NULL_VECTOR, end);

	if (g_bTF2Assets)
	{
		int attach = g_iMuzzleAttach[lvl][right ? 1 : 0];
		BeamFromAttachment(sentry, attach, src, end, 0.06, 0.8, { 255, 220, 140, 200 });
		ParticleOnAttachment(sentry, g_iPartFlashRifle, attach, PATTACH_POINT_FOLLOW);
	}
	else
	{
		TE_SetupBeamPoints(src, end, g_iBeamSprite, 0, 0, 0, 0.06, 0.7, 0.7, 1, 0.0, { 255, 210, 120, 180 }, 0);
		TE_SendToAll();
	}

	if (g_bTF2Sounds)
		EmitSoundToAll(g_sTF2Shoot[lvl], sentry, SNDCHAN_WEAPON, 94, SND_NOFLAGS, 0.8);
	else
		EmitSoundToAll(SND_SENTRY_FIRE, sentry, SNDCHAN_AUTO, 85, SND_NOFLAGS, 0.6);
}

/**
 * TF2's CObjectSentrygun::FireRocket: a rocket (sentry3_rockets.mdl) launched from
 * the "rocket_l" attachment at 1100 units a second, exploding where it hits.
 */
void SentryRocket(int owner, int sentry, int target)
{
	float start[3], aim[3], dir[3], to[3], end[3];
	int rocket = g_bTF2Assets ? SpawnRocketAtAttachment(sentry, start) : -1;
	if (rocket == -1)
		GetBarrelPoint(sentry, g_fRocketRest[0], g_fRocketRest[1], g_fRocketRest[2], start);

	GetAimPoint(target, aim);
	MakeVectorFromPoints(start, aim, dir);
	NormalizeVector(dir, dir);
	for (int i = 0; i < 3; i++)
		to[i] = start[i] + dir[i] * (SENTRY_RANGE + 256.0);
	TR_TraceRayFilter(start, to, MASK_SHOT, RayType_EndPoint, Filter_SentryShot, sentry);
	TR_GetEndPosition(end);

	if (g_bTF2Sounds)
		EmitSoundToAll(TF2_SND_ROCKET, sentry, SNDCHAN_ITEM, 94);
	else
		EmitSoundToAll(SND_SENTRY_FIRE, sentry);

	if (rocket == -1)
	{
		TE_SetupBeamPoints(start, end, g_iBeamSprite, 0, 0, 0, 0.15, 4.0, 2.0, 1, 0.0, { 255, 120, 40, 220 }, 0);
		TE_SendToAll();
		RocketExplode(end, owner, sentry);
		return;
	}

	float ang[3], vel[3];
	GetVectorAngles(dir, ang);
	for (int i = 0; i < 3; i++)
		vel[i] = dir[i] * SENTRY_ROCKET_SPEED;
	SetEntityMoveType(rocket, MOVETYPE_NOCLIP);
	TeleportEntity(rocket, NULL_VECTOR, ang, vel);
	ParticleOnAttachment(rocket, g_iPartRocketTrail, 0, PATTACH_ABSORIGIN_FOLLOW);

	g_fRocketImpact[rocket] = GetGameTime() + GetVectorDistance(start, end) / SENTRY_ROCKET_SPEED;
	g_fRocketEnd[rocket] = end;
	g_iRocketOwner[rocket] = owner;
	g_hRockets.Push(EntIndexToEntRef(rocket));
}

/**
 * Spawns the rocket on the sentry's rocket_l attachment, so it leaves from the real
 * launcher whatever the gun's aim: parented to the attachment (the server works out
 * its position), then unparented to fly free.
 */
int SpawnRocketAtAttachment(int sentry, float start[3])
{
	int rocket = CreateEntityByName("prop_dynamic_override");
	if (rocket == -1)
		return -1;
	if (rocket >= MAX_EDICTS)
	{
		RemoveEntity(rocket);
		return -1;
	}
	DispatchKeyValue(rocket, "model", SENTRY_ROCKET_MODEL);
	DispatchKeyValue(rocket, "solid", "0");
	DispatchKeyValue(rocket, "disableshadows", "1");
	DispatchKeyValue(rocket, "DefaultAnim", "idle");
	DispatchSpawn(rocket);

	SetVariantString("!activator");
	AcceptEntityInput(rocket, "SetParent", sentry);
	SetVariantString("rocket_l");
	AcceptEntityInput(rocket, "SetParentAttachment");
	AcceptEntityInput(rocket, "ClearParent");
	GetEntPropVector(rocket, Prop_Data, "m_vecAbsOrigin", start);

	// If the attachment didn't resolve, start from the launcher's resting spot instead.
	float base[3];
	GetEntPropVector(sentry, Prop_Data, "m_vecAbsOrigin", base);
	if (GetVectorDistance(start, base) > 150.0)
	{
		GetBarrelPoint(sentry, g_fRocketRest[0], g_fRocketRest[1], g_fRocketRest[2], start);
		TeleportEntity(rocket, start, NULL_VECTOR, NULL_VECTOR);
	}
	return rocket;
}

void RocketThink(float now)
{
	for (int i = g_hRockets.Length - 1; i >= 0; i--)
	{
		int rocket = EntRefToEntIndex(g_hRockets.Get(i));
		if (rocket == INVALID_ENT_REFERENCE || rocket <= 0)
		{
			g_hRockets.Erase(i);
			continue;
		}
		if (now < g_fRocketImpact[rocket])
			continue;

		float end[3];
		end = g_fRocketEnd[rocket];
		int owner = g_iRocketOwner[rocket];
		RemoveEntity(rocket);
		g_hRockets.Erase(i);
		RocketExplode(end, owner, 0);
	}
}

/** Explosion and splash damage to infected only, so survivors are never hurt. */
void RocketExplode(const float end[3], int owner, int inflictor)
{
	ExplosionEffect(end);
	int attacker = (owner > 0 && owner <= MaxClients && IsClientInGame(owner)) ? owner : 0;
	if (inflictor <= 0)
		inflictor = attacker;
	float maxDamage = g_cvRocketDamage.FloatValue;
	float pos[3];
	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsValidTarget(i))
			continue;
		GetAimPoint(i, pos);
		float d = GetVectorDistance(end, pos);
		if (d < ROCKET_RADIUS)
			SDKHooks_TakeDamage(i, inflictor, attacker, maxDamage * (1.0 - 0.5 * d / ROCKET_RADIUS), DMG_BLAST, -1, NULL_VECTOR, end);
	}
	int common = -1;
	while ((common = FindEntityByClassname(common, "infected")) != -1)
	{
		if (GetEntProp(common, Prop_Data, "m_iHealth") <= 0)
			continue;
		GetAimPoint(common, pos);
		float d = GetVectorDistance(end, pos);
		if (d < ROCKET_RADIUS)
			SDKHooks_TakeDamage(common, inflictor, attacker, maxDamage * (1.0 - 0.5 * d / ROCKET_RADIUS), DMG_BLAST, -1, NULL_VECTOR, end);
	}
}

/**
 * A point on the gun (forward, left, up in the model's resting pose) turned by the
 * sentry's current aim: pitch about the gun's pivot at eye height, then yaw.
 * Used for the server's traces; it's close to, not exactly, the animated attachment.
 */
void GetBarrelPoint(int sentry, float fwd, float left, float up, float out[3])
{
	float base[3];
	GetEntPropVector(sentry, Prop_Data, "m_vecAbsOrigin", base);
	float pivot = g_bTF2Assets ? g_fTF2MuzzleHeight[g_iBldLevel[sentry]] : SENTRY_HEIGHT;
	float p = DegToRad(g_fAimPitch[sentry]);
	float x = fwd * Cosine(p) - (up - pivot) * Sine(p);
	float z = fwd * Sine(p) + (up - pivot) * Cosine(p) + pivot;
	float yaw = DegToRad(g_fBaseYaw[sentry] + g_fAimYaw[sentry]);
	out[0] = base[0] + x * Cosine(yaw) - left * Sine(yaw);
	out[1] = base[1] + x * Sine(yaw) + left * Cosine(yaw);
	out[2] = base[2] + z;
}

/**
 * A beam whose start each player's game pins to the entity's attachment (the engine
 * packs the attachment into bits 12-15 of the start entity), so tracers leave the
 * real, moving barrel.
 */
void BeamFromAttachment(int ent, int attachment, const float start[3], const float end[3], float life, float width, const int color[4])
{
	TE_Start("BeamEntPoint");
	TE_WriteNum("m_nStartEntity", ent | (attachment << 12));
	TE_WriteNum("m_nEndEntity", 0);
	TE_WriteVector("m_vecStartPoint", start);
	TE_WriteVector("m_vecEndPoint", end);
	TE_WriteNum("m_nModelIndex", g_iBeamSprite);
	TE_WriteNum("m_nHaloIndex", 0);
	TE_WriteNum("m_nStartFrame", 0);
	TE_WriteNum("m_nFrameRate", 0);
	TE_WriteFloat("m_fLife", life);
	TE_WriteFloat("m_fWidth", width);
	TE_WriteFloat("m_fEndWidth", width);
	TE_WriteNum("m_nFadeLength", 1);
	TE_WriteFloat("m_fAmplitude", 0.0);
	TE_WriteNum("m_nSpeed", 0);
	TE_WriteNum("r", color[0]);
	TE_WriteNum("g", color[1]);
	TE_WriteNum("b", color[2]);
	TE_WriteNum("a", color[3]);
	TE_WriteNum("m_nFlags", 0);
	TE_SendToAll();
}

/** DispatchParticleEffect from Valve's particle_parse.cpp: a particle on an entity's attachment. */
void ParticleOnAttachment(int ent, int particle, int attachment, int attachType)
{
	if (particle < 0 || g_iEffectParticle < 0)
		return;
	float pos[3];
	GetEntPropVector(ent, Prop_Data, "m_vecAbsOrigin", pos);
	TE_Start("EffectDispatch");
	TE_WriteFloat("m_vOrigin.x", pos[0]);
	TE_WriteFloat("m_vOrigin.y", pos[1]);
	TE_WriteFloat("m_vOrigin.z", pos[2]);
	TE_WriteFloat("m_vStart.x", pos[0]);
	TE_WriteFloat("m_vStart.y", pos[1]);
	TE_WriteFloat("m_vStart.z", pos[2]);
	TE_WriteNum("m_nHitBox", particle);
	TE_WriteNum("m_iEffectName", g_iEffectParticle);
	TE_WriteNum("entindex", ent);
	TE_WriteNum("m_nAttachmentIndex", attachment);
	TE_WriteNum("m_fFlags", PARTICLE_DISPATCH_FROM_ENTITY);
	TE_WriteNum("m_nDamageType", attachType);
	TE_SendToAll();
}

int GetStringTableIndex(const char[] table, const char[] name)
{
	int t = FindStringTable(table);
	if (t == INVALID_STRING_TABLE)
		return -1;
	int i = FindStringIndex(t, name);
	if (i == INVALID_STRING_INDEX)
	{
		bool save = LockStringTables(false);
		AddToStringTable(t, name);
		LockStringTables(save);
		i = FindStringIndex(t, name);
	}
	return i == INVALID_STRING_INDEX ? -1 : i;
}

void GetSentryMuzzle(int sentry, float muzzle[3])
{
	GetEntPropVector(sentry, Prop_Data, "m_vecAbsOrigin", muzzle);
	muzzle[2] += g_bTF2Assets ? g_fTF2MuzzleHeight[g_iBldLevel[sentry]] : SENTRY_HEIGHT;

	// A little way out along the barrel, so shots don't start inside the gun.
	float yaw = DegToRad(g_fBaseYaw[sentry] + g_fAimYaw[sentry]);
	muzzle[0] += Cosine(yaw) * 16.0;
	muzzle[1] += Sine(yaw) * 16.0;
}

/** Yaw (relative to the sentry's base) and pitch (degrees up) from the muzzle to the target. */
void GetAimAngles(int sentry, const float muzzle[3], int target, float &yaw, float &pitch)
{
	float to[3];
	GetAimPoint(target, to);
	float dx = to[0] - muzzle[0], dy = to[1] - muzzle[1], dz = to[2] - muzzle[2];
	yaw   = NormalizeAngle(RadToDeg(ArcTangent2(dy, dx)) - g_fBaseYaw[sentry]);
	pitch = RadToDeg(ArcTangent2(dz, SquareRoot(dx * dx + dy * dy)));
}

/**
 * Turns the sentry toward an aim at a limited speed, like TF2.
 * Returns true once it's pointing close enough to fire.
 */
bool TurnSentry(int sentry, float wantYaw, float wantPitch, float yawRate)
{
	float yawStep = yawRate * THINK_INTERVAL;
	float pitchStep = SENTRY_PITCH_RATE * THINK_INTERVAL;
	wantPitch = FloatClamp(wantPitch, -50.0, 50.0);   // the model's pitch range

	float dYaw = NormalizeAngle(wantYaw - g_fAimYaw[sentry]);
	float dPitch = wantPitch - g_fAimPitch[sentry];
	g_fAimYaw[sentry]   = NormalizeAngle(g_fAimYaw[sentry] + FloatClamp(dYaw, -yawStep, yawStep));
	g_fAimPitch[sentry] = g_fAimPitch[sentry] + FloatClamp(dPitch, -pitchStep, pitchStep);
	SetSentryAim(sentry);

	return FloatAbs(NormalizeAngle(wantYaw - g_fAimYaw[sentry])) < SENTRY_FIRE_CONE
		&& FloatAbs(wantPitch - g_fAimPitch[sentry]) < SENTRY_FIRE_CONE;
}

/**
 * TF2 sentries aim with pose parameters: aim_pitch (-50..50, index 0) and
 * aim_yaw (-180..180, index 1). TF2's MoveTurret sets aim_yaw to MINUS the
 * yaw from the base, so it's negated here too. The stand-in model just rotates.
 */
void SetSentryAim(int sentry)
{
	if (g_bTF2Assets)
	{
		SetEntPropFloat(sentry, Prop_Send, "m_flPoseParameter", (g_fAimPitch[sentry] + 50.0) / 100.0, 0);
		SetEntPropFloat(sentry, Prop_Send, "m_flPoseParameter", (180.0 - g_fAimYaw[sentry]) / 360.0, 1);
	}
	else
	{
		float ang[3];
		ang[1] = g_fBaseYaw[sentry] + g_fAimYaw[sentry];
		TeleportEntity(sentry, NULL_VECTOR, ang, NULL_VECTOR);
	}
}

float NormalizeAngle(float a)
{
	while (a > 180.0)
		a -= 360.0;
	while (a < -180.0)
		a += 360.0;
	return a;
}

float FloatClamp(float v, float lo, float hi)
{
	return v < lo ? lo : (v > hi ? hi : v);
}

bool CanSentrySee(int sentry, const float muzzle[3], int target)
{
	float to[3];
	GetAimPoint(target, to);
	TR_TraceRayFilter(muzzle, to, MASK_SHOT, RayType_EndPoint, Filter_SentryShot, sentry);
	if (!TR_DidHit())
		return true;
	int hit = TR_GetEntityIndex();
	// Another infected in the way is fine: the bullet just hits that one.
	return hit == target || (hit > 0 && IsValidTarget(hit));
}

public bool Filter_SentryShot(int entity, int contentsMask, any sentry)
{
	if (entity == sentry)
		return false;
	if (entity >= 1 && entity <= MaxClients)
		return GetClientTeam(entity) != TEAM_SURVIVOR;   // shoot past survivors
	if (entity > MaxClients && entity < MAX_EDICTS && g_bIsBuilding[entity])
		return false;
	return true;
}

// ---------------------------------------------------------------------------
// Dispenser
// ---------------------------------------------------------------------------

void DispenserThink(int dispenser, float now, bool secondTick)
{
	if (IsUpgrading(dispenser))
	{
		SetHealTargets(dispenser, 0);   // TF2 drops its heal targets while upgrading
		return;
	}

	int lvl = g_iBldLevel[dispenser];

	// TF2 RefillThink: the stock gains 40/50/60 metal every 6 seconds, up to 400.
	if (now >= g_fNextRefill[dispenser])
	{
		g_fNextRefill[dispenser] = now + DISPENSER_REFILL_TIME;
		if (g_iDispMetal[dispenser] < DISPENSER_MAX_METAL)
		{
			g_iDispMetal[dispenser] = IntMin(g_iDispMetal[dispenser] + g_iDispenserMetal[lvl], DISPENSER_MAX_METAL);
			if (g_bTF2Sounds)
				EmitSoundToAll(TF2_SND_METAL, dispenser, SNDCHAN_VOICE, SNDLEVEL_NORMAL);
		}
	}

	if (secondTick)
	{
		float center[3], pos[3];
		GetEntPropVector(dispenser, Prop_Data, "m_vecAbsOrigin", center);
		center[2] += 24.0;

		int mask = 0;
		for (int i = 1; i <= MaxClients && i < 32; i++)
		{
			if (!IsLiveSurvivor(i) || IsIncapped(i))
				continue;
			GetClientAbsOrigin(i, pos);
			pos[2] += 32.0;
			if (GetVectorDistance(center, pos, true) > DISPENSER_RANGE * DISPENSER_RANGE)
				continue;

			TR_TraceRayFilter(center, pos, MASK_SOLID_BRUSHONLY, RayType_EndPoint, Filter_WorldAndProps, dispenser);
			if (TR_DidHit())
				continue;

			mask |= (1 << i);
			HealSurvivor(i, g_iDispenserHeal[lvl]);
			RefillReserveAmmo(i, g_fDispenserAmmo[lvl]);

			// TF2 DispenseMetal: Engineers draw from the stock, not from thin air.
			if (IsEngineer(i) && g_iMetal[i] < METAL_MAX && g_iDispMetal[dispenser] > 0)
			{
				int give = IntMin(IntMin(g_iDispenserMetal[lvl], g_iDispMetal[dispenser]), METAL_MAX - g_iMetal[i]);
				g_iMetal[i] += give;
				g_iDispMetal[dispenser] -= give;
			}
		}
		SetHealTargets(dispenser, mask);
	}

	DrawHealBeams(dispenser);
	UpdateDispenserScreen(dispenser);
}

/** Starts the heal loop when someone new is healed and stops it when nobody is, like TF2's client. */
void SetHealTargets(int dispenser, int mask)
{
	int old = g_iHealMask[dispenser];
	g_iHealMask[dispenser] = mask;
	if (!g_bTF2Sounds || mask == old)
		return;

	if (mask & ~old)
	{
		StopSound(dispenser, SNDCHAN_WEAPON, TF2_SND_DISP_HEAL);
		EmitSoundToAll(TF2_SND_DISP_HEAL, dispenser, SNDCHAN_WEAPON, SNDLEVEL_NORMAL);
	}
	else if (mask == 0)
	{
		StopSound(dispenser, SNDCHAN_WEAPON, TF2_SND_DISP_HEAL);
	}
}

/**
 * TF2 draws its "dispenser_heal_blue" particle from the dispenser's heal_origin
 * to 50 units above each healed player's feet. TF2's particles don't exist in
 * L4D2, so this is a blue beam with a little wobble.
 */
void DrawHealBeams(int dispenser)
{
	int mask = g_iHealMask[dispenser];
	if (mask == 0)
		return;

	float start[3], end[3];
	GetHealOrigin(dispenser, start);
	for (int i = 1; i <= MaxClients && i < 32; i++)
	{
		if (!(mask & (1 << i)) || !IsLiveSurvivor(i))
			continue;
		GetClientAbsOrigin(i, end);
		end[2] += 50.0;
		TE_SetupBeamPoints(start, end, g_iBeamSprite, 0, 0, 0, THINK_INTERVAL + 0.02, 2.5, 2.5, 1, 1.5, { 80, 150, 255, 160 }, 0);
		TE_SendToAll();
	}
}

/** dispenser_light's heal_origin attachment, (0.07, 0.96, 20.44) in model space. */
void GetHealOrigin(int dispenser, float pos[3])
{
	GetEntPropVector(dispenser, Prop_Data, "m_vecAbsOrigin", pos);
	if (!g_bTF2Assets)
	{
		pos[2] += 16.0;
		return;
	}
	float yaw = DegToRad(g_fBaseYaw[dispenser]);
	float c = Cosine(yaw), s = Sine(yaw);
	pos[0] += 0.07 * c - 0.96 * s;
	pos[1] += 0.07 * s + 0.96 * c;
	pos[2] += 20.44;
}

/**
 * TF2 shows the dispenser's metal on a VGUI meter on both screens. L4D2 has no
 * such panel, so models/tf2c/dispenser_screen.mdl draws the same art on the
 * screens, with the needle on its "metal" pose parameter.
 */
void CreateDispenserScreen(int dispenser)
{
	if (!g_bTF2Assets)
		return;
	int screen = CreateEntityByName("prop_dynamic_override");
	if (screen == -1)
		return;

	float pos[3], ang[3];
	GetEntPropVector(dispenser, Prop_Data, "m_vecAbsOrigin", pos);
	ang[1] = g_fBaseYaw[dispenser];
	DispatchKeyValue(screen, "model", DISPENSER_SCREEN_MODEL);
	DispatchKeyValue(screen, "solid", "0");
	DispatchKeyValue(screen, "disableshadows", "1");
	TeleportEntity(screen, pos, ang, NULL_VECTOR);
	DispatchSpawn(screen);
	SetVariantString("idle");
	AcceptEntityInput(screen, "SetAnimation");
	SetEntPropFloat(screen, Prop_Send, "m_flPoseParameter", g_fNeedle[dispenser], 0);
	g_iScreen[dispenser] = EntIndexToEntRef(screen);
}

/** Eases the needle toward the stock (TF2's RotatingProgressBar moves 80 degrees a second). */
void UpdateDispenserScreen(int dispenser)
{
	int screen = EntRefToEntIndex(g_iScreen[dispenser]);
	if (screen == INVALID_ENT_REFERENCE || screen <= 0)
		return;
	float want = float(g_iDispMetal[dispenser]) / DISPENSER_MAX_METAL;
	float step = 80.0 / 170.0 * THINK_INTERVAL;
	g_fNeedle[dispenser] += FloatClamp(want - g_fNeedle[dispenser], -step, step);
	SetEntPropFloat(screen, Prop_Send, "m_flPoseParameter", g_fNeedle[dispenser], 0);
}

void HealSurvivor(int client, int amount)
{
	int maxHp = GetEntProp(client, Prop_Data, "m_iMaxHealth");
	int cap   = maxHp - RoundToCeil(GetTempHealth(client));   // permanent + temp can't pass max
	int hp    = GetClientHealth(client);
	if (hp >= cap)
		return;
	hp += amount;
	if (hp > cap)
		hp = cap;
	SetEntityHealth(client, hp);
}

float GetTempHealth(int client)
{
	float buffer = GetEntPropFloat(client, Prop_Send, "m_healthBuffer");
	if (buffer <= 0.0)
		return 0.0;
	float decay = g_cvPillsDecay != null ? g_cvPillsDecay.FloatValue : 0.27;
	float temp = buffer - (GetGameTime() - GetEntPropFloat(client, Prop_Send, "m_healthBufferTime")) * decay;
	return temp > 0.0 ? temp : 0.0;
}

void RefillReserveAmmo(int client, float share)
{
	int weapon = GetPlayerWeaponSlot(client, 0);
	if (weapon == -1)
		return;

	char cls[64];
	GetEntityClassname(weapon, cls, sizeof(cls));
	int maxAmmo = GetReserveMax(cls);
	int type = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
	if (maxAmmo <= 0 || type < 0)
		return;

	int ammo = GetEntProp(client, Prop_Send, "m_iAmmo", _, type);
	if (ammo >= maxAmmo)
		return;
	ammo += RoundToCeil(maxAmmo * share);
	SetEntProp(client, Prop_Send, "m_iAmmo", ammo > maxAmmo ? maxAmmo : ammo, _, type);
}

int GetReserveMax(const char[] cls)
{
	ConVar cv = null;
	if (StrEqual(cls, "weapon_rifle_m60"))
		return 0;   // the M60 has no reserve
	else if (StrContains(cls, "weapon_rifle") == 0)
		cv = g_cvAmmoRifle;
	else if (StrContains(cls, "weapon_smg") == 0)
		cv = g_cvAmmoSmg;
	else if (StrEqual(cls, "weapon_pumpshotgun") || StrEqual(cls, "weapon_shotgun_chrome"))
		cv = g_cvAmmoShotgun;
	else if (StrEqual(cls, "weapon_autoshotgun") || StrEqual(cls, "weapon_shotgun_spas"))
		cv = g_cvAmmoAutoShotgun;
	else if (StrEqual(cls, "weapon_hunting_rifle"))
		cv = g_cvAmmoHunting;
	else if (StrContains(cls, "weapon_sniper") == 0)
		cv = g_cvAmmoSniper;
	else if (StrEqual(cls, "weapon_grenade_launcher"))
		cv = g_cvAmmoGrenade;
	return cv != null ? cv.IntValue : 0;
}

// ---------------------------------------------------------------------------
// Teleporter
// ---------------------------------------------------------------------------

/**
 * Runs for both ends, following TF2's TeleporterThink and DeterminePlaybackRate:
 * idle without a working partner, ready (arms spin up, entrance shows an arrow to
 * the exit), and recharging after each use (spins down to 15% and back up).
 */
void TeleporterThink(int owner, int tele, float now)
{
	bool isEntrance = g_iBldType[tele] == BLD_TELE_ENTRANCE;
	int partner = GetBuilding(owner, isEntrance ? BLD_TELE_EXIT : BLD_TELE_ENTRANCE);
	bool paired = partner != -1 && g_bBuilt[partner] && !IsUpgrading(partner) && !IsUpgrading(tele);

	int state = g_iTeleState[tele];
	if (!paired)
	{
		SetTeleState(tele, TELE_STATE_IDLE, now);
	}
	else if (state == TELE_STATE_IDLE || (state == TELE_STATE_RECHARGE && now >= g_fTeleReady[tele]))
	{
		SetTeleState(tele, TELE_STATE_READY, now);
		if (g_bTF2Sounds)
			EmitSoundToAll(TF2_SND_TELE_READY, tele, SNDCHAN_ITEM, SNDLEVEL_NORMAL);
	}
	UpdateTeleporterLook(tele, partner, isEntrance && paired, now);

	if (!isEntrance || g_iTeleState[tele] != TELE_STATE_READY)
		return;

	float inPos[3], outPos[3], p[3];
	GetEntPropVector(tele, Prop_Data, "m_vecAbsOrigin", inPos);
	GetEntPropVector(partner, Prop_Data, "m_vecAbsOrigin", outPos);
	outPos[2] += g_bTF2Assets ? 20.0 : 8.0;   // land on top of the pad

	for (int i = 1; i <= MaxClients; i++)
	{
		if (!IsLiveSurvivor(i) || IsIncapped(i) || IsPinned(i) || !(GetEntityFlags(i) & FL_ONGROUND))
			continue;
		GetClientAbsOrigin(i, p);
		float dz = p[2] - inPos[2];
		float dx = p[0] - inPos[0], dy = p[1] - inPos[1];
		if (dz < -4.0 || dz > 24.0 || dx * dx + dy * dy > 30.0 * 30.0)
			continue;

		// Don't drop someone inside a teammate standing on the exit.
		TR_TraceHullFilter(outPos, outPos, { -16.0, -16.0, 0.0 }, { 16.0, 16.0, 72.0 },
			MASK_PLAYERSOLID, Filter_IgnoreEntity, i);
		if (TR_DidHit() || TR_StartSolid())
			return;

		float ang[3];
		GetEntPropVector(partner, Prop_Data, "m_angRotation", ang);
		ang[0] = 0.0;
		ang[2] = 0.0;
		TeleportEntity(i, outPos, ang, { 0.0, 0.0, 0.0 });
		EmitSoundToAll(g_bTF2Sounds ? TF2_SND_TELE_SEND : SND_TELEPORT, tele);
		EmitSoundToAll(g_bTF2Sounds ? TF2_SND_TELE_RECEIVE : SND_TELEPORT, partner);

		// Both ends recharge together.
		float recharge = g_fTeleRecharge[g_iBldLevel[tele]];
		g_fTeleReady[tele] = now + recharge;
		g_fTeleReady[partner] = now + recharge;
		SetTeleState(tele, TELE_STATE_RECHARGE, now);
		SetTeleState(partner, TELE_STATE_RECHARGE, now);
		return;
	}
}

void SetTeleState(int tele, int state, float now)
{
	if (g_iTeleState[tele] == state)
		return;
	g_iTeleState[tele] = state;
	g_fTeleStateTime[tele] = now;
}

/** Arm spin speed, blur, direction arrow and the spin loop, per TF2's DeterminePlaybackRate. */
void UpdateTeleporterLook(int tele, int partner, bool showArrow, float now)
{
	float rate = g_fTeleSpin[tele];
	switch (g_iTeleState[tele])
	{
		case TELE_STATE_READY:
		{
			rate = FloatMin(rate + 0.5 * THINK_INTERVAL, 1.0);
		}
		case TELE_STATE_RECHARGE:
		{
			float total = g_fTeleReady[tele] - g_fTeleStateTime[tele];
			float t = now - g_fTeleStateTime[tele];
			if (total <= 0.0)
				rate = 1.0;
			else if (t <= total * 0.4)
				rate = 1.0 - 0.85 * (t / (total * 0.4));
			else if (t <= total * 0.6)
				rate = 0.15;
			else
				rate = 0.15 + 0.85 * FloatMin((t - total * 0.6) / (total * 0.4), 1.0);
		}
		default:
		{
			rate = FloatMax(rate - 0.25 * THINK_INTERVAL, 0.0);
		}
	}
	g_fTeleSpin[tele] = rate;

	if (g_bTF2Assets && !IsUpgrading(tele))
	{
		SetEntPropFloat(tele, Prop_Send, "m_flPlaybackRate", rate);
		int body = 0;
		if (rate >= 1.0)
			body |= TELE_BODY_BLUR;
		if (showArrow)
		{
			body |= TELE_BODY_ARROW;
			// TF2: yaw to the exit relative to the pad, "flipped and backwards": -yaw + 180.
			float a[3], b[3];
			GetEntPropVector(tele, Prop_Data, "m_vecAbsOrigin", a);
			GetEntPropVector(partner, Prop_Data, "m_vecAbsOrigin", b);
			float yawToExit = RadToDeg(ArcTangent2(b[1] - a[1], b[0] - a[0])) - g_fBaseYaw[tele];
			float pose = NormalizeAngle(-yawToExit + 180.0);
			SetEntPropFloat(tele, Prop_Send, "m_flPoseParameter", (pose + 180.0) / 360.0, 0);
		}
		SetEntProp(tele, Prop_Send, "m_nBody", body);
	}

	// Spin loop: plays while paired (TF2 restarts it per level).
	if (!g_bTF2Sounds)
		return;
	int want = g_iTeleState[tele] == TELE_STATE_IDLE ? -1 : g_iBldLevel[tele];
	if (want != g_iSpinSoundLevel[tele])
	{
		if (g_iSpinSoundLevel[tele] >= 0)
			StopSound(tele, SNDCHAN_WEAPON, g_sTF2TeleSpin[g_iSpinSoundLevel[tele]]);
		if (want >= 0)
			EmitSoundToAll(g_sTF2TeleSpin[want], tele, SNDCHAN_WEAPON, SNDLEVEL_NORMAL);
		g_iSpinSoundLevel[tele] = want;
	}
}

float FloatMin(float a, float b)
{
	return a < b ? a : b;
}

float FloatMax(float a, float b)
{
	return a > b ? a : b;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

void ExplosionEffect(const float pos[3])
{
	int e = CreateEntityByName("env_explosion");
	if (e == -1)
		return;
	DispatchKeyValue(e, "iMagnitude", "0");
	DispatchKeyValue(e, "spawnflags", "1");   // visual and sound only, no damage
	DispatchSpawn(e);
	TeleportEntity(e, pos, NULL_VECTOR, NULL_VECTOR);
	AcceptEntityInput(e, "Explode");
	AcceptEntityInput(e, "Kill");
}

void GetAimPoint(int entity, float pos[3])
{
	if (entity >= 1 && entity <= MaxClients)
	{
		float eye[3];
		GetClientAbsOrigin(entity, pos);
		GetClientEyePosition(entity, eye);
		pos[2] = (pos[2] + eye[2]) * 0.5;
	}
	else
	{
		GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", pos);
		pos[2] += 40.0;
	}
}

/** A live special infected (not a spawning ghost) or common infected. Never the Witch. */
bool IsValidTarget(int entity)
{
	if (entity >= 1 && entity <= MaxClients)
	{
		return IsClientInGame(entity) && GetClientTeam(entity) == TEAM_INFECTED && IsPlayerAlive(entity)
			&& GetEntProp(entity, Prop_Send, "m_isGhost") == 0;
	}
	return IsCommonInfected(entity) && GetEntProp(entity, Prop_Data, "m_iHealth") > 0;
}

bool IsCommonInfected(int entity)
{
	if (entity <= MaxClients || !IsValidEdict(entity))
		return false;
	char cls[16];
	GetEdictClassname(entity, cls, sizeof(cls));
	return StrEqual(cls, "infected");
}

int DamageAttacker(int owner, int sentry)
{
	return (owner > 0 && owner <= MaxClients && IsClientInGame(owner)) ? owner : sentry;
}

bool IsHoldingMelee(int client)
{
	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (weapon == -1)
		return false;
	char cls[32];
	GetEntityClassname(weapon, cls, sizeof(cls));
	return StrEqual(cls, "weapon_melee");
}

void AddMetal(int client, int amount)
{
	g_iMetal[client] = IntMin(g_iMetal[client] + amount, METAL_MAX);
}

bool IsEngineer(int client)
{
	return TF2C_GetClientClass(client) == TF2C_CLASS_ENGINEER;
}

bool IsLiveSurvivor(int client)
{
	return client > 0 && client <= MaxClients && IsClientInGame(client)
		&& GetClientTeam(client) == TEAM_SURVIVOR && IsPlayerAlive(client);
}

bool IsIncapped(int client)
{
	return GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool IsPinned(int client)
{
	return GetEntPropEnt(client, Prop_Send, "m_tongueOwner")    > 0
		|| GetEntPropEnt(client, Prop_Send, "m_pounceAttacker") > 0
		|| GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker") > 0
		|| GetEntPropEnt(client, Prop_Send, "m_pummelAttacker") > 0
		|| GetEntPropEnt(client, Prop_Send, "m_carryAttacker")  > 0;
}

int IntMin(int a, int b)
{
	return a < b ? a : b;
}

public bool Filter_WorldAndProps(int entity, int contentsMask, any data)
{
	return entity == 0 || (entity > MaxClients && entity != data);
}

public bool Filter_IgnoreEntity(int entity, int contentsMask, any data)
{
	return entity != data;
}
