/**
 * TF2 Classes for L4D2 — Heavy
 *
 * Commands (Heavy only):
 *   sm_mini / !mini     Equip the M60 minigun stand-in
 *   sm_sand / !sand     Eat a Sandvich to heal after a short delay
 *   sm_fist / !fist     Equip a melee weapon as a fists stand-in
 *
 * The M60 spins up, has its clip replenished while equipped, and slows the
 * Heavy while firing. TF2 first-person models and sounds are a later asset task.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <tf2classes>

#define PLUGIN_VERSION  "0.1.0"
#define TEAM_SURVIVOR   2
#define HEAVY_TICK      0.25
#define WEAPON_SLOT_PRIMARY   0
#define WEAPON_SLOT_SECONDARY 1

ConVar g_cvEnabled;
ConVar g_cvSpinUp;
ConVar g_cvMinigunAmmo;
ConVar g_cvFiringSpeed;
ConVar g_cvSandwichEatTime;
ConVar g_cvSandwichCooldown;
ConVar g_cvPillsDecay;

Handle g_hThinkTimer;

bool  g_bMinigunOut[MAXPLAYERS + 1];
bool  g_bSpinningUp[MAXPLAYERS + 1];
bool  g_bEating[MAXPLAYERS + 1];
bool  g_bSlowedForMinigun[MAXPLAYERS + 1];
bool  g_bSlowedForEating[MAXPLAYERS + 1];
bool  g_bGaveMinigun[MAXPLAYERS + 1];
bool  g_bGaveMelee[MAXPLAYERS + 1];
float g_fSpinUpStarted[MAXPLAYERS + 1];
float g_fEatDone[MAXPLAYERS + 1];
float g_fSandwichReadyAt[MAXPLAYERS + 1];
float g_fMinigunBaseSpeed[MAXPLAYERS + 1];
float g_fEatingBaseSpeed[MAXPLAYERS + 1];
int   g_iMinigun[MAXPLAYERS + 1];
int   g_iMelee[MAXPLAYERS + 1];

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
	g_cvSpinUp = CreateConVar("tf2c_heavy_minigun_spinup", "0.9",
		"Seconds the M60 minigun takes to spin up.", FCVAR_NONE, true, 0.1, true, 5.0);
	g_cvMinigunAmmo = CreateConVar("tf2c_heavy_minigun_clip", "150",
		"M60 clip size, replenished while the Heavy has Minigun mode out.", FCVAR_NONE, true, 1.0, true, 500.0);
	g_cvFiringSpeed = CreateConVar("tf2c_heavy_minigun_speed", "0.5",
		"Movement speed multiplier while firing the minigun.", FCVAR_NONE, true, 0.1, true, 1.0);
	g_cvSandwichEatTime = CreateConVar("tf2c_heavy_sandwich_eat_time", "3.0",
		"Seconds spent eating before the Sandvich heals.", FCVAR_NONE, true, 0.5, true, 10.0);
	g_cvSandwichCooldown = CreateConVar("tf2c_heavy_sandwich_cooldown", "30.0",
		"Sandvich cooldown in seconds.", FCVAR_NONE, true, 1.0, true, 300.0);
	g_cvPillsDecay = FindConVar("pain_pills_decay_rate");
	HookConVarChange(g_cvEnabled, ConVarChanged_Enabled);

	RegConsoleCmd("sm_mini", Command_Minigun, "Heavy: equip the minigun");
	RegConsoleCmd("sm_sand", Command_Sandwich, "Heavy: eat the Sandvich");
	RegConsoleCmd("sm_fist", Command_Fists, "Heavy: equip fists");
	HookEvent("player_death", Event_PlayerDeath);

	g_hThinkTimer = CreateTimer(HEAVY_TICK, Timer_HeavyThink, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

public void OnAllPluginsLoaded()
{
	if (!LibraryExists("tf2classes"))
		SetFailState("Needs tf2classes.smx (the core plugin) loaded.");
}

public void OnPluginEnd()
{
	if (g_hThinkTimer != null)
	{
		delete g_hThinkTimer;
		g_hThinkTimer = null;
	}

	for (int client = 1; client <= MaxClients; client++)
		ResetHeavyState(client, true, false);
}

public void OnClientDisconnect(int client)
{
	ResetHeavyState(client, true, true);
}

public void TF2C_OnClassChanged(int client, int oldClass, int newClass)
{
	if (oldClass == TF2C_CLASS_HEAVY && newClass != TF2C_CLASS_HEAVY)
		ResetHeavyState(client, true, false);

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
	if (!CanUseHeavyCommand(client))
		return Plugin_Handled;
	if (g_bEating[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Finish eating before changing weapons.");
		return Plugin_Handled;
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
		return Plugin_Handled;
	}

	StopMinigunSlow(client);
	EquipPlayerWeapon(client, weapon);
	g_iMinigun[client] = weapon;
	g_bGaveMinigun[client] = gaveWeapon;
	g_bMinigunOut[client] = true;
	g_bSpinningUp[client] = false;
	SetEntProp(weapon, Prop_Send, "m_iClip1", g_cvMinigunAmmo.IntValue);
	PrintToChat(client, "\x04[TF2C]\x01 Minigun out. Hold primary fire to spin up and fire.");
	return Plugin_Handled;
}

public Action Command_Fists(int client, int args)
{
	if (!CanUseHeavyCommand(client))
		return Plugin_Handled;
	if (g_bEating[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Finish eating before changing weapons.");
		return Plugin_Handled;
	}

	StopMinigunSlow(client);
	g_bMinigunOut[client] = false;
	g_bSpinningUp[client] = false;

	int weapon = FindWeapon(client, "weapon_melee");
	bool gaveWeapon = weapon == g_iMelee[client] && g_bGaveMelee[client];
	if (weapon == -1)
	{
		weapon = GivePlayerItem(client, "weapon_melee");
		gaveWeapon = weapon > MaxClients && IsValidEntity(weapon);
	}
	if (weapon <= MaxClients || !IsValidEntity(weapon))
	{
		PrintToChat(client, "\x04[TF2C]\x01 Couldn't equip a melee weapon.");
		return Plugin_Handled;
	}

	EquipPlayerWeapon(client, weapon);
	g_iMelee[client] = weapon;
	g_bGaveMelee[client] = gaveWeapon;
	PrintToChat(client, "\x04[TF2C]\x01 Fists selected (using L4D2's melee weapon as a stand-in).");
	return Plugin_Handled;
}

public Action Command_Sandwich(int client, int args)
{
	if (!CanUseHeavyCommand(client))
		return Plugin_Handled;
	if (g_bEating[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 You're already eating.");
		return Plugin_Handled;
	}

	float now = GetGameTime();
	if (now < g_fSandwichReadyAt[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Sandvich ready in \x05%d\x01 seconds.",
			RoundToCeil(g_fSandwichReadyAt[client] - now));
		return Plugin_Handled;
	}

	int maxHealth = GetEntProp(client, Prop_Data, "m_iMaxHealth");
	if (GetClientHealth(client) + RoundToFloor(GetTempHealth(client)) >= maxHealth)
	{
		PrintToChat(client, "\x04[TF2C]\x01 You're already at full health.");
		return Plugin_Handled;
	}

	StopMinigunSlow(client);
	g_bSpinningUp[client] = false;
	g_bEating[client] = true;
	g_fEatDone[client] = now + g_cvSandwichEatTime.FloatValue;
	g_fSandwichReadyAt[client] = now + g_cvSandwichCooldown.FloatValue;
	g_fEatingBaseSpeed[client] = GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue");
	g_bSlowedForEating[client] = true;
	SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_fEatingBaseSpeed[client] * 0.2);
	PrintToChat(client, "\x04[TF2C]\x01 Eating Sandvich...");
	PrintHintText(client, "EATING SANDVICH - move slowly; no attacking");
	return Plugin_Handled;
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3],
	float angles[3], int &weapon)
{
	if (client < 1 || client > MaxClients)
		return Plugin_Continue;

	if (g_bEating[client])
	{
		if (!IsLiveHeavy(client))
		{
			CancelEating(client);
			return Plugin_Continue;
		}

		buttons &= ~(IN_ATTACK | IN_ATTACK2 | IN_USE | IN_JUMP | IN_RELOAD);
		return Plugin_Changed;
	}

	if (!g_bMinigunOut[client] || !g_cvEnabled.BoolValue || !IsLiveHeavy(client))
		return Plugin_Continue;

	int active = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	if (!IsMinigun(active))
	{
		g_bSpinningUp[client] = false;
		StopMinigunSlow(client);
		return Plugin_Continue;
	}

	if (!(buttons & IN_ATTACK))
	{
		g_bSpinningUp[client] = false;
		StopMinigunSlow(client);
		return Plugin_Continue;
	}

	ApplyMinigunSlow(client);
	if (!g_bSpinningUp[client])
	{
		g_bSpinningUp[client] = true;
		g_fSpinUpStarted[client] = GetGameTime();
		PrintHintText(client, "MINIGUN SPINNING UP...");
	}

	if (GetGameTime() - g_fSpinUpStarted[client] < g_cvSpinUp.FloatValue)
	{
		buttons &= ~IN_ATTACK;
		return Plugin_Changed;
	}
	return Plugin_Continue;
}

public Action Timer_HeavyThink(Handle timer)
{
	float now = GetGameTime();
	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_bEating[client])
		{
			if (!IsLiveHeavy(client))
				CancelEating(client);
			else if (now >= g_fEatDone[client])
				FinishEating(client);
		}

		if (!g_bMinigunOut[client] || !IsLiveHeavy(client))
			continue;

		int weapon = g_iMinigun[client];
		if (weapon > MaxClients && IsValidEntity(weapon) && IsMinigun(weapon))
		{
			int clip = GetEntProp(weapon, Prop_Send, "m_iClip1");
			if (clip < g_cvMinigunAmmo.IntValue)
				SetEntProp(weapon, Prop_Send, "m_iClip1", g_cvMinigunAmmo.IntValue);
		}
	}
	return Plugin_Continue;
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0)
		ResetHeavyState(client, true, false);
}

bool CanUseHeavyCommand(int client)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		ReplyToCommand(client, "[TF2C] This command is in-game only.");
		return false;
	}
	if (!g_cvEnabled.BoolValue || !IsLiveHeavy(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 Choose Heavy and be alive to use these abilities.");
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

bool IsMinigun(int weapon)
{
	if (weapon <= MaxClients || !IsValidEntity(weapon))
		return false;

	char classname[64];
	GetEntityClassname(weapon, classname, sizeof(classname));
	return StrEqual(classname, "weapon_rifle_m60");
}

void ApplyMinigunSlow(int client)
{
	if (!g_bSlowedForMinigun[client])
	{
		g_fMinigunBaseSpeed[client] = GetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue");
		g_bSlowedForMinigun[client] = true;
	}
	SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue",
		g_fMinigunBaseSpeed[client] * g_cvFiringSpeed.FloatValue);
}

void StopMinigunSlow(int client)
{
	if (!g_bSlowedForMinigun[client])
		return;

	if (client > 0 && client <= MaxClients && IsClientInGame(client))
		SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_fMinigunBaseSpeed[client]);
	g_bSlowedForMinigun[client] = false;
}

void CancelEating(int client)
{
	g_bEating[client] = false;
	g_fEatDone[client] = 0.0;
	if (g_bSlowedForEating[client] && client > 0 && client <= MaxClients && IsClientInGame(client))
		SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_fEatingBaseSpeed[client]);
	g_bSlowedForEating[client] = false;
}

void FinishEating(int client)
{
	CancelEating(client);

	int maxHealth = GetEntProp(client, Prop_Data, "m_iMaxHealth");
	int permanentCap = maxHealth - RoundToCeil(GetTempHealth(client));
	int health = GetClientHealth(client);
	if (permanentCap > health)
		SetEntityHealth(client, permanentCap);

	PrintToChat(client, "\x04[TF2C]\x01 Sandvich eaten. Health restored.");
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

void ResetHeavyState(int client, bool removeWeapons, bool resetCooldown)
{
	if (client < 1 || client > MaxClients)
		return;

	StopMinigunSlow(client);
	CancelEating(client);
	g_bMinigunOut[client] = false;
	g_bSpinningUp[client] = false;
	g_fSpinUpStarted[client] = 0.0;

	if (removeWeapons)
	{
		RemoveGivenWeapon(client, g_iMinigun[client], g_bGaveMinigun[client]);
		RemoveGivenWeapon(client, g_iMelee[client], g_bGaveMelee[client]);
	}
	g_iMinigun[client] = -1;
	g_iMelee[client] = -1;
	g_bGaveMinigun[client] = false;
	g_bGaveMelee[client] = false;
	if (resetCooldown)
		g_fSandwichReadyAt[client] = 0.0;
}

void RemoveGivenWeapon(int client, int weapon, bool wasGiven)
{
	if (!wasGiven || weapon <= MaxClients || !IsValidEntity(weapon))
		return;

	if (client > 0 && client <= MaxClients && IsClientInGame(client))
		RemovePlayerItem(client, weapon);
	AcceptEntityInput(weapon, "Kill");
}

