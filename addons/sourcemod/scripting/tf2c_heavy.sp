/**
 * TF2 Classes for L4D2 — Heavy
 *
 * Commands (Heavy only):
 *   sm_mini / !mini     Equip the M60 minigun stand-in
 *   sm_sand / !sand     Eat a Sandvich to heal after a short delay
 *   sm_fist / !fist     Equip a melee weapon as a fists stand-in
 *
 * The M60 is a temporary stand-in: the plugin simulates TF2's finite-ammo
 * bullet volleys, spin-up, accuracy ramp and spun-up movement speed. TF2 weapon
 * models and permanent loadout ownership will move to the loadout/asset plugins.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <tf2classes>

#define PLUGIN_VERSION  "0.1.0"
#define TEAM_SURVIVOR   2
#define TEAM_INFECTED   3
#define HEAVY_TICK      0.05
#define HEAVY_AMMO_USE_RANGE 100.0
#define MAX_EDICTS      2048
#define WEAPON_SLOT_PRIMARY   0
#define WEAPON_SLOT_SECONDARY 1
#define MINIGUN_PENALTY_PERIOD 1.0 // TF_MINIGUN_PENALTY_PERIOD in tf_weapon_minigun.cpp.

ConVar g_cvEnabled;
ConVar g_cvMinigunSpinUp;
ConVar g_cvMinigunAmmo;
ConVar g_cvMinigunDamage;
ConVar g_cvMinigunBullets;
ConVar g_cvMinigunFireInterval;
ConVar g_cvMinigunSpread;
ConVar g_cvFiringSpeed;
ConVar g_cvSandwichBiteHeal;
ConVar g_cvSandwichBiteInterval;
ConVar g_cvSandwichBites;
ConVar g_cvSandwichCooldown;
ConVar g_cvFistsDamage;
ConVar g_cvFistsInterval;
ConVar g_cvPillsDecay;

bool  g_bMinigunOut[MAXPLAYERS + 1];
bool  g_bMinigunTriggerHeld[MAXPLAYERS + 1];
bool  g_bSpinningUp[MAXPLAYERS + 1];
bool  g_bMinigunSpunUp[MAXPLAYERS + 1];
bool  g_bMinigunAmmoInitialized[MAXPLAYERS + 1];
bool  g_bMinigunEmptyWarned[MAXPLAYERS + 1];
bool  g_bEating[MAXPLAYERS + 1];
bool  g_bFistsOut[MAXPLAYERS + 1];
bool  g_bSlowedForMinigun[MAXPLAYERS + 1];
bool  g_bGaveMinigun[MAXPLAYERS + 1];
float g_fSpinUpStarted[MAXPLAYERS + 1];
float g_fSandwichReadyAt[MAXPLAYERS + 1];
float g_fNextSandwichBite[MAXPLAYERS + 1];
float g_fMinigunFiringStarted[MAXPLAYERS + 1];
float g_fNextMinigunVolley[MAXPLAYERS + 1];
float g_fNextFistAttack[MAXPLAYERS + 1];
float g_fMinigunBaseSpeed[MAXPLAYERS + 1];
int   g_iMinigunAmmo[MAXPLAYERS + 1];
int   g_iSandwichBitesRemaining[MAXPLAYERS + 1];
int   g_iMinigun[MAXPLAYERS + 1];
int   g_iFistsWeapon[MAXPLAYERS + 1];
int   g_iLastButtons[MAXPLAYERS + 1];
int   g_iBeamSprite = -1;
bool  g_bDamageHooked[MAX_EDICTS];

public Plugin myinfo =
{
	name        = "TF2 Classes for L4D2: Heavy",
	author      = "TF2 Classes mod team",
	description = "Heavy minigun, Sandvich and fists abilities",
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
	g_cvEnabled = CreateConVar("tf2c_heavy_enabled", "1",
		"Turn the Heavy's abilities on or off.", FCVAR_NONE, true, 0.0, true, 1.0);
	// TF2: src/game/shared/tf/tf_weapon_minigun.cpp, TF_MINIGUN_SPINUP_TIME.
	g_cvMinigunSpinUp = CreateConVar("tf2c_heavy_minigun_spinup", "0.75",
		"Minigun spin-up time (TF_MINIGUN_SPINUP_TIME).", FCVAR_NONE, true, 0.1, true, 5.0);
	// TF2 scripts/playerclasses/heavyweapons.ctx: tf_ammo_primary = 200.
	g_cvMinigunAmmo = CreateConVar("tf2c_heavy_minigun_ammo", "200",
		"Minigun ammo units; each four-bullet volley consumes one.", FCVAR_NONE, true, 1.0, true, 1000.0);
	// TF2 scripts/tf_weapon_minigun.ctx: four bullets, 9 damage, 0.1 s fire delay, 0.08 spread.
	g_cvMinigunDamage = CreateConVar("tf2c_heavy_minigun_damage", "9.0",
		"Damage per minigun bullet (TF2 minigun weapon data).", FCVAR_NONE, true, 1.0, true, 100.0);
	g_cvMinigunBullets = CreateConVar("tf2c_heavy_minigun_bullets", "4",
		"Bullets fired per minigun volley.", FCVAR_NONE, true, 1.0, true, 16.0);
	g_cvMinigunFireInterval = CreateConVar("tf2c_heavy_minigun_interval", "0.1",
		"Seconds between minigun volleys (TF2 minigun weapon data).", FCVAR_NONE, true, 0.1, true, 1.0);
	g_cvMinigunSpread = CreateConVar("tf2c_heavy_minigun_spread", "0.08",
		"Base minigun bullet spread (TF2 minigun weapon data).", FCVAR_NONE, true, 0.0, true, 1.0);
	// TF2 CTFMinigun::WindUp slows Heavy to 110/230 = 0.48 of normal; this is
	// absolute movement speed, not a multiplier on the core's 0.77 Heavy speed.
	g_cvFiringSpeed = CreateConVar("tf2c_heavy_minigun_speed", "0.48",
		"Movement multiplier while spun up (TF2: 110/230).", FCVAR_NONE, true, 0.1, true, 1.0);
	// TF2: src/game/shared/tf/tf_weapon_lunchbox.cpp, CTFLunchBox::ApplyBiteEffects heals 75.
	// Four bites total 300 TF2 HP; the core's 1.5 health scale makes each bite 50 L4D2 HP.
	g_cvSandwichBiteHeal = CreateConVar("tf2c_heavy_sandwich_bite_heal", "50",
		"Health restored per Sandvich bite (75 TF2 HP scaled by the core's 1.5 ratio).",
		FCVAR_NONE, true, 1.0, true, 300.0);
	// The interval is L4D2 pacing; TF2 applies the healing on the lunchbox's bite events.
	g_cvSandwichBiteInterval = CreateConVar("tf2c_heavy_sandwich_bite_interval", "0.75",
		"Seconds between the Sandvich's four bites.", FCVAR_NONE, true, 0.1, true, 5.0);
	g_cvSandwichBites = CreateConVar("tf2c_heavy_sandwich_bites", "4",
		"Number of Sandvich bites per eat.", FCVAR_NONE, true, 1.0, true, 10.0);
	// CTFLunchBox::DrainAmmo clears the meter; the stock lunchbox recharge is 30 s.
	g_cvSandwichCooldown = CreateConVar("tf2c_heavy_sandwich_cooldown", "30.0",
		"Sandvich cooldown in seconds.", FCVAR_NONE, true, 1.0, true, 300.0);
	// TF2 scripts/tf_weapon_fists.ctx: 65 damage and 0.8 s primary attack interval;
	// src/game/shared/tf/tf_weapon_fists.cpp routes punches through the melee swing.
	g_cvFistsDamage = CreateConVar("tf2c_heavy_fists_damage", "65.0",
		"Fists damage per hit (TF2 fists weapon data).", FCVAR_NONE, true, 1.0, true, 500.0);
	g_cvFistsInterval = CreateConVar("tf2c_heavy_fists_interval", "0.8",
		"Minimum delay between fist hits (TF2 fists weapon data).", FCVAR_NONE, true, 0.1, true, 5.0);
	g_cvPillsDecay = FindConVar("pain_pills_decay_rate");
	HookConVarChange(g_cvEnabled, ConVarChanged_Enabled);

	RegConsoleCmd("sm_mini", Command_Minigun, "Heavy: equip the minigun");
	RegConsoleCmd("sm_sand", Command_Sandwich, "Heavy: eat the Sandvich");
	RegConsoleCmd("sm_fist", Command_Fists, "Heavy: equip fists");
	HookEvent("ammo_pickup", Event_AmmoPickup);
	HookEvent("player_death", Event_PlayerDeath);

	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client))
			HookClient(client);
	}
	HookExistingDamageables();
}

public void OnAllPluginsLoaded()
{
	if (!LibraryExists("tf2classes"))
		SetFailState("Needs tf2classes.smx (the core plugin) loaded.");
}

public void OnMapStart()
{
	// SourceMod starts this timer on every map, including late plugin loads.
	g_iBeamSprite = PrecacheModel("materials/sprites/laserbeam.vmt", true);
	for (int client = 1; client <= MaxClients; client++)
		ResetHeavyState(client, false, true);

	HookExistingDamageables();
	CreateTimer(HEAVY_TICK, Timer_HeavyThink, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

public void OnMapEnd()
{
	for (int client = 1; client <= MaxClients; client++)
		ResetHeavyState(client, false, true);

	for (int entity = MaxClients + 1; entity < MAX_EDICTS; entity++)
	{
		if (!g_bDamageHooked[entity])
			continue;
		if (IsValidEntity(entity))
			SDKUnhook(entity, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
		g_bDamageHooked[entity] = false;
	}
}

public void OnPluginEnd()
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client))
			SDKUnhook(client, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
		ResetHeavyState(client, true, true);
	}
	for (int entity = MaxClients + 1; entity < MAX_EDICTS; entity++)
	{
		if (g_bDamageHooked[entity] && IsValidEntity(entity))
			SDKUnhook(entity, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
		g_bDamageHooked[entity] = false;
	}
}

public void OnClientPutInServer(int client)
{
	HookClient(client);
}

public void OnClientDisconnect(int client)
{
	ResetHeavyState(client, true, true);
	g_fNextFistAttack[client] = 0.0;
	g_iLastButtons[client] = 0;
	SDKUnhook(client, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
}

public void OnEntityCreated(int entity, const char[] classname)
{
	if (IsDamageableInfectedClass(classname))
		HookDamageEntity(entity);
}

public void TF2C_OnClassChanged(int client, int oldClass, int newClass)
{
	if (oldClass == TF2C_CLASS_HEAVY && newClass != TF2C_CLASS_HEAVY)
		ResetHeavyState(client, true, true);

	if (newClass == TF2C_CLASS_HEAVY && g_cvEnabled.BoolValue
		&& IsClientInGame(client) && !IsFakeClient(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 You're Heavy. Use \x05!mini\x01, \x05!sand\x01 and \x05!fist\x01.");
	}
}

public void ConVarChanged_Enabled(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (g_cvEnabled.BoolValue)
		return;

	for (int client = 1; client <= MaxClients; client++)
		ResetHeavyState(client, true, true);
}

public Action Command_Minigun(int client, int args)
{
	if (CanUseHeavyCommand(client))
		ActivateMinigun(client);
	return Plugin_Handled;
}

public Action Command_Fists(int client, int args)
{
	if (CanUseHeavyCommand(client))
		ActivateFists(client);
	return Plugin_Handled;
}

public Action Command_Sandwich(int client, int args)
{
	if (CanUseHeavyCommand(client))
		StartEatingSandwich(client);
	return Plugin_Handled;
}

void ActivateMinigun(int client)
{
	if (g_bEating[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Finish eating before changing weapons.");
		return;
	}

	StopMinigunFiring(client);
	g_bFistsOut[client] = false;

	// Temporary command loadout: remove a conflicting primary instead of dropping it.
	int primary = GetPlayerWeaponSlot(client, WEAPON_SLOT_PRIMARY);
	if (primary > MaxClients && IsValidEntity(primary) && !IsMinigun(primary))
	{
		RemovePlayerItem(client, primary);
		RemoveEntity(primary);
	}

	int weapon = FindWeapon(client, "weapon_rifle_m60");
	bool gaveWeapon = weapon == g_iMinigun[client] && g_bGaveMinigun[client];
	if (weapon == -1)
	{
		weapon = GivePlayerItem(client, "weapon_rifle_m60");
		gaveWeapon = weapon > MaxClients && IsValidEntity(weapon);
	}
	if (weapon <= MaxClients || !IsValidEntity(weapon))
	{
		PrintToChat(client, "\x04[TF2C]\x01 Couldn't equip the M60 minigun.");
		return;
	}

	if (!g_bMinigunAmmoInitialized[client])
	{
		g_iMinigunAmmo[client] = g_cvMinigunAmmo.IntValue;
		g_bMinigunAmmoInitialized[client] = true;
		g_bMinigunEmptyWarned[client] = false;
	}

	EquipPlayerWeapon(client, weapon);
	g_iMinigun[client] = weapon;
	g_bGaveMinigun[client] = gaveWeapon;
	g_bMinigunOut[client] = true;
	SetEntProp(weapon, Prop_Send, "m_iClip1", g_iMinigunAmmo[client]);
	PrintToChat(client, "\x04[TF2C]\x01 Minigun out: hold primary fire to spin up and fire.");
}

void ActivateFists(int client)
{
	if (g_bEating[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Finish eating before changing weapons.");
		return;
	}

	StopMinigunFiring(client);
	g_bMinigunOut[client] = false;

	int weapon = g_iFistsWeapon[client];
	if (!IsWeaponOwnedByClient(client, weapon))
	{
		g_iFistsWeapon[client] = -1;
		weapon = CreateEntityByName("weapon_melee");
		if (weapon <= MaxClients || !IsValidEntity(weapon))
		{
			LogError("[TF2C Heavy] Could not create a fireaxe melee weapon for client %d.", client);
			PrintToChat(client, "\x04[TF2C]\x01 Couldn't create a melee weapon on this map.");
			return;
		}

		DispatchKeyValue(weapon, "melee_script_name", "fireaxe");
		if (!DispatchSpawn(weapon) || !IsValidEntity(weapon))
		{
			if (IsValidEntity(weapon))
				RemoveEntity(weapon);
			LogError("[TF2C Heavy] The current map could not spawn the fireaxe for client %d.", client);
			PrintToChat(client, "\x04[TF2C]\x01 This map doesn't support the fireaxe melee script.");
			return;
		}

		int secondary = GetPlayerWeaponSlot(client, WEAPON_SLOT_SECONDARY);
		if (secondary > MaxClients && IsValidEntity(secondary))
		{
			RemovePlayerItem(client, secondary);
			RemoveEntity(secondary);
		}
		g_iFistsWeapon[client] = weapon;
	}

	EquipPlayerWeapon(client, weapon);
	g_bFistsOut[client] = true;
	g_fNextFistAttack[client] = 0.0;
	PrintToChat(client, "\x04[TF2C]\x01 Fists out (fireaxe stand-in; 65 damage per hit).");
}

void StartEatingSandwich(int client)
{
	if (g_bEating[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 You're already eating.");
		return;
	}

	float now = GetGameTime();
	if (now < g_fSandwichReadyAt[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Sandvich ready in \x05%d\x01 seconds.",
			RoundToCeil(g_fSandwichReadyAt[client] - now));
		return;
	}

	int maxHealth = GetEntProp(client, Prop_Data, "m_iMaxHealth");
	if (GetClientHealth(client) + RoundToFloor(GetTempHealth(client)) >= maxHealth)
	{
		PrintToChat(client, "\x04[TF2C]\x01 You're already at full health.");
		return;
	}

	StopMinigunFiring(client);
	g_bEating[client] = true;
	g_iSandwichBitesRemaining[client] = g_cvSandwichBites.IntValue;
	g_fNextSandwichBite[client] = now + g_cvSandwichBiteInterval.FloatValue;
	g_fSandwichReadyAt[client] = now + g_cvSandwichCooldown.FloatValue;
	PrintToChat(client, "\x04[TF2C]\x01 Eating Sandvich...");
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3],
	float angles[3], int &weapon)
{
	if (client < 1 || client > MaxClients)
		return Plugin_Continue;

	int lastButtons = g_iLastButtons[client];
	g_iLastButtons[client] = buttons;

	if (!g_bEating[client] && g_cvEnabled.BoolValue && CanUseHeavyAction(client)
		&& (buttons & IN_USE) && !(lastButtons & IN_USE)
		&& FindAmmoPileInReach(client) != -1
		&& FindWeapon(client, "weapon_rifle_m60") != -1)
	{
		RefillMinigunAmmo(client);
	}

	if (g_bEating[client])
	{
		if (!CanEatSandwich(client))
		{
			CancelEating(client);
			StopMinigunFiring(client);
			g_fNextFistAttack[client] = 0.0;
			return Plugin_Continue;
		}

		buttons &= ~(IN_ATTACK | IN_ATTACK2 | IN_USE | IN_JUMP | IN_RELOAD);
		vel[0] = 0.0;
		vel[1] = 0.0;
		vel[2] = 0.0;
		return Plugin_Changed;
	}

	if (IsLiveHeavy(client) && !CanUseHeavyAction(client))
	{
		StopMinigunFiring(client);
		g_fNextFistAttack[client] = 0.0;
		return Plugin_Continue;
	}
	if (!g_cvEnabled.BoolValue || !IsLiveHeavy(client))
	{
		StopMinigunFiring(client);
		return Plugin_Continue;
	}
	if (!g_bMinigunOut[client])
		return Plugin_Continue;

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (!IsMinigun(active))
	{
		StopMinigunFiring(client);
		return Plugin_Continue;
	}

	if (!(buttons & IN_ATTACK))
	{
		StopMinigunFiring(client);
		return Plugin_Continue;
	}

	g_bMinigunTriggerHeld[client] = true;
	if (!g_bSpinningUp[client])
	{
		g_bSpinningUp[client] = true;
		g_fSpinUpStarted[client] = GetGameTime();
		g_bMinigunSpunUp[client] = false;
		g_fMinigunFiringStarted[client] = 0.0;
		g_fNextMinigunVolley[client] = 0.0;
		PrintHintText(client, "MINIGUN SPINNING UP...");
	}

	ApplyMinigunSlow(client);
	buttons &= ~IN_ATTACK;
	return Plugin_Changed;
}

public Action Timer_HeavyThink(Handle timer)
{
	float now = GetGameTime();
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;

		if (IsLiveHeavy(client) && !CanUseHeavyAction(client))
		{
			CancelEating(client);
			StopMinigunFiring(client);
			g_fNextFistAttack[client] = 0.0;
			continue;
		}

		if (g_bEating[client])
		{
			if (!CanEatSandwich(client))
			{
				CancelEating(client);
				g_fNextFistAttack[client] = 0.0;
			}
			else
				SandwichThink(client, now);
		}

		MinigunThink(client, now);
	}
	return Plugin_Continue;
}

void MinigunThink(int client, float now)
{
	if (!g_bMinigunOut[client])
		return;
	if (!g_cvEnabled.BoolValue || !IsLiveHeavy(client) || !CanUseHeavyAction(client))
	{
		StopMinigunFiring(client);
		return;
	}

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (!IsMinigun(active) || !g_bMinigunTriggerHeld[client] || !g_bSpinningUp[client])
	{
		StopMinigunFiring(client);
		return;
	}
	if (now - g_fSpinUpStarted[client] < g_cvMinigunSpinUp.FloatValue)
		return;

	if (!g_bMinigunSpunUp[client])
	{
		g_bMinigunSpunUp[client] = true;
		g_fMinigunFiringStarted[client] = now;
		g_fNextMinigunVolley[client] = now;
	}
	if (now >= g_fNextMinigunVolley[client])
	{
		FireMinigunVolley(client, now);
		g_fNextMinigunVolley[client] = now + g_cvMinigunFireInterval.FloatValue;
	}
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0)
		ResetHeavyState(client, true, true);
}

public void Event_AmmoPickup(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0 && g_cvEnabled.BoolValue && IsLiveHeavy(client)
		&& FindWeapon(client, "weapon_rifle_m60") != -1)
		RefillMinigunAmmo(client);
}

bool CanUseHeavyCommand(int client)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		ReplyToCommand(client, "[TF2C] This command is in-game only.");
		return false;
	}
	if (!g_cvEnabled.BoolValue || !CanUseHeavyAction(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 Choose Heavy and be standing, unpinned to use these abilities.");
		return false;
	}
	return true;
}

bool IsLiveHeavy(int client)
{
	return client > 0 && client <= MaxClients && IsClientInGame(client)
		&& GetClientTeam(client) == TEAM_SURVIVOR && IsPlayerAlive(client)
		&& TF2C_GetClientClass(client) == TF2C_CLASS_HEAVY;
}

bool CanUseHeavyAction(int client)
{
	return IsLiveHeavy(client) && !IsIncapacitated(client)
		&& !IsHangingFromLedge(client) && !IsPinned(client);
}

bool IsIncapacitated(int client)
{
	return GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool IsHangingFromLedge(int client)
{
	return GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0;
}

bool IsPinned(int client)
{
	return IsValidPinOwner(GetEntPropEnt(client, Prop_Send, "m_tongueOwner"))
		|| IsValidPinOwner(GetEntPropEnt(client, Prop_Send, "m_pounceAttacker"))
		|| IsValidPinOwner(GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker"))
		|| IsValidPinOwner(GetEntPropEnt(client, Prop_Send, "m_pummelAttacker"))
		|| IsValidPinOwner(GetEntPropEnt(client, Prop_Send, "m_carryAttacker"));
}

bool IsValidPinOwner(int owner)
{
	return owner > 0 && owner <= MaxClients && IsClientInGame(owner);
}

bool CanEatSandwich(int client)
{
	return g_cvEnabled.BoolValue && CanUseHeavyAction(client);
}

int FindWeapon(int client, const char[] classname)
{
	for (int slot = WEAPON_SLOT_PRIMARY; slot <= 4; slot++)
	{
		int weapon = GetPlayerWeaponSlot(client, slot);
		if (weapon <= MaxClients || !IsValidEntity(weapon))
			continue;

		char current[64];
		GetEntityClassname(weapon, current, sizeof(current));
		if (StrEqual(current, classname))
			return weapon;
	}
	return -1;
}

int FindAmmoPileInReach(int client)
{
	float eye[3], eyeAngles[3], viewDirection[3], position[3], direction[3];
	GetClientEyePosition(client, eye);
	GetClientEyeAngles(client, eyeAngles);
	GetAngleVectors(eyeAngles, viewDirection, NULL_VECTOR, NULL_VECTOR);

	int pile = -1;
	while ((pile = FindEntityByClassname(pile, "weapon_ammo_spawn")) != -1)
	{
		GetEntPropVector(pile, Prop_Data, "m_vecAbsOrigin", position);
		SubtractVectors(position, eye, direction);
		if (GetVectorLength(direction) > HEAVY_AMMO_USE_RANGE)
			continue;
		NormalizeVector(direction, direction);
		if (GetVectorDotProduct(direction, viewDirection) >= 0.7)
			return pile;
	}
	return -1;
}

void RefillMinigunAmmo(int client)
{
	int weapon = FindWeapon(client, "weapon_rifle_m60");
	if (weapon == -1)
		return;

	int maxAmmo = g_cvMinigunAmmo.IntValue;
	if (g_bMinigunAmmoInitialized[client] && g_iMinigunAmmo[client] >= maxAmmo)
		return;

	g_bMinigunAmmoInitialized[client] = true;
	g_iMinigunAmmo[client] = maxAmmo;
	g_bMinigunEmptyWarned[client] = false;
	SetEntProp(weapon, Prop_Send, "m_iClip1", maxAmmo);
	PrintToChat(client, "\x04[TF2C]\x01 Minigun ammo refilled: \x05%d\x01.", maxAmmo);
}

bool IsMinigun(int weapon)
{
	if (weapon <= MaxClients || !IsValidEntity(weapon))
		return false;

	char classname[64];
	GetEntityClassname(weapon, classname, sizeof(classname));
	return StrEqual(classname, "weapon_rifle_m60");
}

bool IsMelee(int weapon)
{
	if (weapon <= MaxClients || !IsValidEntity(weapon))
		return false;

	char classname[64];
	GetEntityClassname(weapon, classname, sizeof(classname));
	return StrEqual(classname, "weapon_melee");
}

bool IsWeaponOwnedByClient(int client, int weapon)
{
	if (weapon <= MaxClients || !IsValidEntity(weapon))
		return false;

	for (int slot = 0; slot <= 4; slot++)
	{
		if (GetPlayerWeaponSlot(client, slot) == weapon)
			return true;
	}
	return false;
}

void ApplyMinigunSlow(int client)
{
	if (!g_bSlowedForMinigun[client])
	{
		g_fMinigunBaseSpeed[client] = GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue");
		g_bSlowedForMinigun[client] = true;
	}

	SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_cvFiringSpeed.FloatValue);
}

void StopMinigunSlow(int client)
{
	if (!g_bSlowedForMinigun[client])
		return;

	if (client > 0 && client <= MaxClients && IsClientInGame(client))
		SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_fMinigunBaseSpeed[client]);
	g_bSlowedForMinigun[client] = false;
}

void StopMinigunFiring(int client)
{
	g_bMinigunTriggerHeld[client] = false;
	g_bSpinningUp[client] = false;
	g_bMinigunSpunUp[client] = false;
	g_fSpinUpStarted[client] = 0.0;
	g_fMinigunFiringStarted[client] = 0.0;
	g_fNextMinigunVolley[client] = 0.0;
	StopMinigunSlow(client);
}

void FireMinigunVolley(int client, float now)
{
	if (g_iMinigunAmmo[client] <= 0)
	{
		if (!g_bMinigunEmptyWarned[client])
		{
			PrintToChat(client, "\x04[TF2C]\x01 Minigun empty.");
			g_bMinigunEmptyWarned[client] = true;
		}
		return;
	}

	float spinTime = now - g_fMinigunFiringStarted[client];
	float damageProgress = (spinTime - 0.2) / (MINIGUN_PENALTY_PERIOD - 0.2);
	if (damageProgress < 0.0)
		damageProgress = 0.0;
	if (damageProgress > 1.0)
		damageProgress = 1.0;
	float spreadProgress = spinTime / MINIGUN_PENALTY_PERIOD;
	if (spreadProgress < 0.0)
		spreadProgress = 0.0;
	if (spreadProgress > 1.0)
		spreadProgress = 1.0;

	// TF2 tf_weapon_minigun.cpp:GetProjectileDamage maps 0.2..1.0 s to 0.5..1.0 damage.
	float damage = g_cvMinigunDamage.FloatValue * (0.5 + 0.5 * damageProgress);
	// TF2 tf_weapon_minigun.cpp:GetWeaponSpread maps 0..1 s to 1.5x..1x spread.
	float spread = g_cvMinigunSpread.FloatValue * (1.5 - 0.5 * spreadProgress);

	int bullets = g_cvMinigunBullets.IntValue;

	float tracerStart[3], tracerEnd[3];
	for (int bullet = 0; bullet < bullets; bullet++)
		FireMinigunBullet(client, damage, spread, tracerStart, tracerEnd);

	// TF2 CTFMinigun::SharedAttack fires one volley, so the burst costs one ammo unit.
	g_iMinigunAmmo[client]--;
	if (g_iMinigun[client] > MaxClients && IsValidEntity(g_iMinigun[client]))
		SetEntProp(g_iMinigun[client], Prop_Send, "m_iClip1", g_iMinigunAmmo[client]);

	if (bullets > 0)
	{
		TE_SetupBeamPoints(tracerStart, tracerEnd, g_iBeamSprite, 0, 0, 0, 0.06,
			1.2, 0.8, 1, 0.0, { 255, 210, 120, 190 }, 0);
		TE_SendToAll();
	}
}

void FireMinigunBullet(int client, float damage, float spread,
	float bulletStart[3], float bulletEnd[3])
{
	float angles[3], direction[3], right[3], up[3];
	GetClientEyeAngles(client, angles);
	GetAngleVectors(angles, direction, right, up);
	GetClientEyePosition(client, bulletStart);

	float side = GetRandomFloat(-spread, spread);
	float vertical = GetRandomFloat(-spread, spread);
	for (int axis = 0; axis < 3; axis++)
	{
		direction[axis] += right[axis] * side + up[axis] * vertical;
	}
	NormalizeVector(direction, direction);
	for (int axis = 0; axis < 3; axis++)
		bulletEnd[axis] = bulletStart[axis] + direction[axis] * 8192.0;

	Handle trace = TR_TraceRayFilterEx(bulletStart, bulletEnd, MASK_SHOT, RayType_EndPoint,
		TraceFilter_IgnoreShooter, client);
	TR_GetEndPosition(bulletEnd, trace);
	if (TR_DidHit(trace))
	{
		int target = TR_GetEntityIndex(trace);
		if (IsDamageableInfected(target))
		{
			SDKHooks_TakeDamage(target, client, client, damage, DMG_BULLET,
				-1, NULL_VECTOR, bulletEnd);
		}
	}
	delete trace;
}

void SandwichThink(int client, float now)
{
	if (now < g_fNextSandwichBite[client])
		return;

	HealSandwichBite(client);
	g_iSandwichBitesRemaining[client]--;
	if (g_iSandwichBitesRemaining[client] <= 0)
	{
		CancelEating(client);
		PrintToChat(client, "\x04[TF2C]\x01 Sandvich finished. Ready again in \x05%d\x01 seconds.",
			RoundToCeil(g_fSandwichReadyAt[client] - now));
		return;
	}

	g_fNextSandwichBite[client] += g_cvSandwichBiteInterval.FloatValue;
	PrintHintText(client, "SANDVICH: %d bites left", g_iSandwichBitesRemaining[client]);
}

void HealSandwichBite(int client)
{
	int maxHealth = GetEntProp(client, Prop_Data, "m_iMaxHealth");
	int permanentCap = maxHealth - RoundToCeil(GetTempHealth(client));
	int health = GetClientHealth(client);
	int newHealth = health + g_cvSandwichBiteHeal.IntValue;
	if (newHealth > permanentCap)
		newHealth = permanentCap;
	if (newHealth > health)
		SetEntityHealth(client, newHealth);
}

void CancelEating(int client)
{
	g_bEating[client] = false;
	g_iSandwichBitesRemaining[client] = 0;
	g_fNextSandwichBite[client] = 0.0;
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

public Action Hook_OnTakeDamage(int victim, int &attacker, int &inflictor,
	float &damage, int &damagetype)
{
	if (!g_cvEnabled.BoolValue || attacker <= 0 || attacker > MaxClients || !CanUseHeavyAction(attacker)
		|| !g_bFistsOut[attacker] || g_bEating[attacker] || !IsDamageableInfected(victim))
	{
		return Plugin_Continue;
	}

	int active = GetEntPropEnt(attacker, Prop_Send, "m_hActiveWeapon");
	if (!IsMelee(active))
		return Plugin_Continue;

	float now = GetGameTime();
	if (now < g_fNextFistAttack[attacker])
	{
		damage = 0.0;
		return Plugin_Changed;
	}

	g_fNextFistAttack[attacker] = now + g_cvFistsInterval.FloatValue;
	damage = g_cvFistsDamage.FloatValue;
	return Plugin_Changed;
}

bool IsDamageableInfected(int entity)
{
	if (entity <= 0 || !IsValidEntity(entity))
		return false;
	if (entity <= MaxClients)
		return IsClientInGame(entity) && GetClientTeam(entity) == TEAM_INFECTED
			&& IsPlayerAlive(entity) && GetEntProp(entity, Prop_Send, "m_isGhost") == 0;

	char classname[32];
	GetEdictClassname(entity, classname, sizeof(classname));
	return IsDamageableInfectedClass(classname);
}

bool IsDamageableInfectedClass(const char[] classname)
{
	return StrEqual(classname, "infected") || StrEqual(classname, "witch")
		|| StrEqual(classname, "witch_bride");
}

public bool TraceFilter_IgnoreShooter(int entity, int contentsMask, any shooter)
{
	return entity != shooter;
}

void HookClient(int client)
{
	SDKHook(client, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
}

void HookDamageEntity(int entity)
{
	if (entity <= MaxClients || entity >= MAX_EDICTS || !IsValidEntity(entity)
		|| g_bDamageHooked[entity])
		return;

	char classname[32];
	GetEdictClassname(entity, classname, sizeof(classname));
	if (IsDamageableInfectedClass(classname))
	{
		SDKHook(entity, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
		g_bDamageHooked[entity] = true;
	}
}

void HookExistingDamageables()
{
	for (int entity = MaxClients + 1; entity < GetMaxEntities() && entity < MAX_EDICTS; entity++)
	{
		if (IsValidEntity(entity))
			HookDamageEntity(entity);
	}
}

public void OnEntityDestroyed(int entity)
{
	if (entity > 0 && entity < MAX_EDICTS)
		g_bDamageHooked[entity] = false;
}

void ResetHeavyState(int client, bool removeMinigun, bool resetCooldown)
{
	if (client < 1 || client > MaxClients)
		return;

	StopMinigunFiring(client);
	CancelEating(client);
	g_bMinigunOut[client] = false;
	g_bFistsOut[client] = false;
	g_iSandwichBitesRemaining[client] = 0;
	g_fNextFistAttack[client] = 0.0;

	if (removeMinigun)
		RemoveGivenMinigun(client);
	else
		g_bGaveMinigun[client] = false;

	g_iMinigun[client] = -1;
	g_iFistsWeapon[client] = -1;
	g_iMinigunAmmo[client] = 0;
	g_bMinigunAmmoInitialized[client] = false;
	g_bMinigunEmptyWarned[client] = false;
	g_iLastButtons[client] = 0;
	if (resetCooldown)
		g_fSandwichReadyAt[client] = 0.0;
}

void RemoveGivenMinigun(int client)
{
	int weapon = g_iMinigun[client];
	if (!g_bGaveMinigun[client] || weapon <= MaxClients || !IsValidEntity(weapon))
	{
		g_bGaveMinigun[client] = false;
		return;
	}

	if (IsClientInGame(client))
		RemovePlayerItem(client, weapon);
	RemoveEntity(weapon);
	g_bGaveMinigun[client] = false;
}

