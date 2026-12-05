/**
 * TF2 Classes for L4D2 — Medic
 *
 * Commands (Medic only):
 *   sm_heal / !heal   Toggle Medigun mode
 *   sm_uber / !uber    Activate a full UberCharge
 *
 * With Medigun mode out, click a Survivor to lock on and heal them continuously.
 * Click the same Survivor or empty space to stop; click another to switch.
 * Reload activates a full charge (secondary fire stays the normal shove, so the
 * Medic can still push infected away). This first
 * pass uses a lightweight beam and the Survivor's existing weapon model; a
 * custom TF2 Medigun model can be added with the class-model asset work later.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <tf2classes>

#define PLUGIN_VERSION  "0.1.0"
#define TEAM_SURVIVOR   2
#define MEDIC_TICK      0.25
#define BEAM_SPRITE     "materials/sprites/laserbeam.vmt"

ConVar g_cvEnabled;
ConVar g_cvHealRate;
ConVar g_cvChargeSeconds;
ConVar g_cvUberDuration;
ConVar g_cvRange;

ConVar g_cvPillsDecay;

int g_iBeamSprite = -1;
int g_iActiveUbers;

bool  g_bMedigunOut[MAXPLAYERS + 1];
bool  g_bUberActive[MAXPLAYERS + 1];
float g_fCharge[MAXPLAYERS + 1];
float g_fUberEnds[MAXPLAYERS + 1];
float g_fHealRemainder[MAXPLAYERS + 1];
float g_fNextHint[MAXPLAYERS + 1];
int   g_iUberPatient[MAXPLAYERS + 1];
int   g_iHealTarget[MAXPLAYERS + 1];
int   g_iLastButtons[MAXPLAYERS + 1];

public Plugin myinfo =
{
	name        = "TF2 Classes for L4D2: Medic",
	author      = "TF2 Classes mod team",
	description = "Medigun healing and UberCharge",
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
	g_cvEnabled = CreateConVar("tf2c_medic_enabled", "1",
		"Turn the Medic's abilities on or off.", FCVAR_NONE, true, 0.0, true, 1.0);
	g_cvHealRate = CreateConVar("tf2c_medic_heal_rate", "24.0",
		"Medigun healing rate in health per second.", FCVAR_NONE, true, 1.0, true, 100.0);
	g_cvChargeSeconds = CreateConVar("tf2c_medic_charge_seconds", "40.0",
		"Seconds of connected healing needed for a full UberCharge.", FCVAR_NONE, true, 1.0, true, 300.0);
	g_cvUberDuration = CreateConVar("tf2c_medic_uber_duration", "8.0",
		"Duration of a full UberCharge in seconds.", FCVAR_NONE, true, 0.1, true, 30.0);
	g_cvRange = CreateConVar("tf2c_medic_range", "450.0",
		"Maximum Medigun healing range in game units.", FCVAR_NONE, true, 64.0, true, 1200.0);
	HookConVarChange(g_cvEnabled, ConVarChanged_Enabled);
	g_cvPillsDecay = FindConVar("pain_pills_decay_rate");

	RegConsoleCmd("sm_heal", Command_Heal, "Medic: toggle Medigun mode");
	RegConsoleCmd("sm_uber", Command_Uber, "Medic: activate a full UberCharge");
	HookEvent("player_death", Event_PlayerDeath);

	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client))
			HookClient(client);
	}
}

// Precaches and the think timer are per map: the precache table is rebuilt and
// TIMER_FLAG_NO_MAPCHANGE timers are killed on every map change. SourceMod also
// calls this when the plugin is loaded mid-map.
public void OnMapStart()
{
	g_iBeamSprite = PrecacheModel(BEAM_SPRITE, true);

	// Game time restarts with the map, so an Uber end time from the last map is meaningless.
	for (int client = 1; client <= MaxClients; client++)
		StopUber(client, false);
	g_iActiveUbers = 0;

	CreateTimer(MEDIC_TICK, Timer_MedicThink, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

public void OnAllPluginsLoaded()
{
	if (!LibraryExists("tf2classes"))
		SetFailState("Needs tf2classes.smx (the core plugin) loaded.");
}

public void OnPluginEnd()
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client))
			SDKUnhook(client, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
		ResetMedicState(client, true);
	}
}

public void OnClientPutInServer(int client)
{
	HookClient(client);
}

public void OnClientDisconnect(int client)
{
	ResetMedicState(client, true);
	SDKUnhook(client, SDKHook_OnTakeDamage, Hook_OnTakeDamage);

	// Don't let a new player in this slot inherit an old Uber patient link.
	for (int medic = 1; medic <= MaxClients; medic++)
	{
		if (g_iUberPatient[medic] == client)
			g_iUberPatient[medic] = 0;
		if (g_iHealTarget[medic] == client)
			g_iHealTarget[medic] = 0;
	}
}

void HookClient(int client)
{
	SDKHook(client, SDKHook_OnTakeDamage, Hook_OnTakeDamage);
}

public void TF2C_OnClassChanged(int client, int oldClass, int newClass)
{
	if (oldClass == TF2C_CLASS_MEDIC && newClass != TF2C_CLASS_MEDIC)
		ResetMedicState(client, true);

	if (newClass == TF2C_CLASS_MEDIC && g_cvEnabled.BoolValue
		&& IsClientInGame(client) && !IsFakeClient(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 You're playing Medic. Type \x05!heal\x01 to pull out the Medigun.");
	}
}

public void ConVarChanged_Enabled(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (g_cvEnabled.BoolValue)
		return;

	for (int client = 1; client <= MaxClients; client++)
		ResetMedicState(client, true);
}

public Action Command_Heal(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		ReplyToCommand(client, "[TF2C] This command is in-game only.");
		return Plugin_Handled;
	}
	if (!g_cvEnabled.BoolValue)
	{
		PrintToChat(client, "\x04[TF2C]\x01 The Medic ability is disabled.");
		return Plugin_Handled;
	}
	if (!IsLiveMedic(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 Choose Medic and be alive to use the Medigun.");
		return Plugin_Handled;
	}

	g_fNextHint[client] = 0.0;
	if (g_bMedigunOut[client])
	{
		g_bMedigunOut[client] = false;
		g_iHealTarget[client] = 0;
		PrintToChat(client, "\x04[TF2C]\x01 Medigun put away; healing stopped.");
	}
	else
	{
		g_bMedigunOut[client] = true;
		PrintToChat(client, "\x04[TF2C]\x01 Medigun ready: click a Survivor to heal. Click them again or click empty space to stop. \x05!uber\x01 or reload when full.");
	}

	return Plugin_Handled;
}

public Action Command_Uber(int client, int args)
{
	if (client <= 0 || !IsClientInGame(client))
	{
		ReplyToCommand(client, "[TF2C] This command is in-game only.");
		return Plugin_Handled;
	}
	if (!g_cvEnabled.BoolValue || !IsLiveMedic(client))
	{
		PrintToChat(client, "\x04[TF2C]\x01 You must be an alive Medic to use UberCharge.");
		return Plugin_Handled;
	}
	if (!g_bMedigunOut[client])
	{
		PrintToChat(client, "\x04[TF2C]\x01 Type \x05!heal\x01 to pull out the Medigun first.");
		return Plugin_Handled;
	}

	TryActivateUber(client);
	return Plugin_Handled;
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3],
	float angles[3], int &weapon)
{
	if (client < 1 || client > MaxClients)
		return Plugin_Continue;

	int lastButtons = g_iLastButtons[client];
	g_iLastButtons[client] = buttons;

	if (!g_bMedigunOut[client] || !g_cvEnabled.BoolValue || !IsLiveMedic(client))
		return Plugin_Continue;

	if ((buttons & IN_ATTACK) && !(lastButtons & IN_ATTACK))
		SelectHealTarget(client);

	if ((buttons & IN_RELOAD) && !(lastButtons & IN_RELOAD))
		TryActivateUber(client);

	// In Medigun mode the Medic's normal gun should not fire or reload instead.
	// Secondary fire is left alone: it's L4D2's shove.
	buttons &= ~(IN_ATTACK | IN_RELOAD);
	return Plugin_Changed;
}

public Action Timer_MedicThink(Handle timer)
{
	float now = GetGameTime();

	for (int client = 1; client <= MaxClients; client++)
	{
		if (g_bUberActive[client] && now >= g_fUberEnds[client])
			StopUber(client, true);

		if (!g_bMedigunOut[client])
			continue;
		if (!g_cvEnabled.BoolValue || !IsLiveMedic(client))
		{
			g_bMedigunOut[client] = false;
			continue;
		}

		int target = g_iHealTarget[client];
		if (target > 0 && !IsValidHealPatient(client, target))
		{
			g_iHealTarget[client] = 0;
			target = 0;
		}

		if (target > 0 && CanHealPatient(client, target))
		{
			HealTarget(client, target);
			DrawHealingBeam(client, target);

			if (!g_bUberActive[client])
			{
				g_fCharge[client] += 100.0 * MEDIC_TICK / g_cvChargeSeconds.FloatValue;
				if (g_fCharge[client] > 100.0)
					g_fCharge[client] = 100.0;
			}
		}

		if (now >= g_fNextHint[client])
		{
			ShowMedicHint(client, now);
			g_fNextHint[client] = now + 1.0;
		}
	}

	return Plugin_Continue;
}

public Action Hook_OnTakeDamage(int victim, int &attacker, int &inflictor,
	float &damage, int &damagetype)
{
	if (g_iActiveUbers == 0)
		return Plugin_Continue;

	float now = GetGameTime();
	for (int medic = 1; medic <= MaxClients; medic++)
	{
		if (!g_bUberActive[medic] || now >= g_fUberEnds[medic])
			continue;

		if (victim == medic || victim == g_iUberPatient[medic])
			return Plugin_Handled;
	}
	return Plugin_Continue;
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client <= 0)
		return;

	g_bMedigunOut[client] = false;
	StopUber(client, false);
	g_iHealTarget[client] = 0;

	for (int medic = 1; medic <= MaxClients; medic++)
	{
		if (g_iUberPatient[medic] == client)
			g_iUberPatient[medic] = 0;
		if (g_iHealTarget[medic] == client)
			g_iHealTarget[medic] = 0;
	}
}

bool IsLiveMedic(int client)
{
	return client > 0 && client <= MaxClients && IsClientInGame(client)
		&& GetClientTeam(client) == TEAM_SURVIVOR && IsPlayerAlive(client)
		&& TF2C_GetClientClass(client) == TF2C_CLASS_MEDIC;
}

int GetHealingTarget(int client)
{
	int target = GetClientAimTarget(client, true);
	if (!IsValidHealPatient(client, target) || !CanHealPatient(client, target))
		return 0;

	return target;
}

bool IsValidHealPatient(int medic, int target)
{
	return target > 0 && target <= MaxClients && target != medic
		&& IsClientInGame(target) && GetClientTeam(target) == TEAM_SURVIVOR
		&& IsPlayerAlive(target) && !GetEntProp(target, Prop_Send, "m_isIncapacitated");
}

bool CanHealPatient(int medic, int target)
{
	if (!IsValidHealPatient(medic, target))
		return false;

	float start[3], end[3];
	GetClientEyePosition(medic, start);
	GetClientEyePosition(target, end);
	if (GetVectorDistance(start, end) > g_cvRange.FloatValue)
		return false;

	Handle trace = TR_TraceRayFilterEx(start, end, MASK_SHOT, RayType_EndPoint,
		TraceFilter_IgnoreMedic, medic);
	bool visible = !TR_DidHit(trace) || TR_GetEntityIndex(trace) == target;
	delete trace;
	return visible;
}

public bool TraceFilter_IgnoreMedic(int entity, int contentsMask, any medic)
{
	return entity != medic;
}

void SelectHealTarget(int client)
{
	int target = GetHealingTarget(client);
	if (target > 0 && target == g_iHealTarget[client])
	{
		g_iHealTarget[client] = 0;
		PrintToChat(client, "\x04[TF2C]\x01 Healing stopped.");
		return;
	}
	if (target > 0)
	{
		g_iHealTarget[client] = target;
		char name[MAX_NAME_LENGTH];
		GetClientName(target, name, sizeof(name));
		PrintToChat(client, "\x04[TF2C]\x01 Healing \x05%s\x01. Click them again or click empty space to stop.", name);
		return;
	}

	if (g_iHealTarget[client] > 0)
	{
		g_iHealTarget[client] = 0;
		PrintToChat(client, "\x04[TF2C]\x01 Healing stopped.");
	}
	else
	{
		PrintToChat(client, "\x04[TF2C]\x01 Aim at a living Survivor in range and click to heal.");
	}
}

void HealTarget(int medic, int target)
{
	int maxHealth = GetEntProp(target, Prop_Data, "m_iMaxHealth");
	if (maxHealth <= 0)
		maxHealth = 100;

	// Permanent + temporary (pills/adrenaline) health can't pass max, same as the Dispenser.
	int cap = maxHealth - RoundToCeil(GetTempHealth(target));
	int health = GetClientHealth(target);
	float pending = g_cvHealRate.FloatValue * MEDIC_TICK + g_fHealRemainder[medic];
	int amount = RoundToFloor(pending);
	g_fHealRemainder[medic] = pending - float(amount);

	if (amount > 0 && health < cap)
		SetEntityHealth(target, health + (amount > cap - health ? cap - health : amount));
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

void DrawHealingBeam(int medic, int target)
{
	float start[3], end[3];
	GetClientEyePosition(medic, start);
	GetClientEyePosition(target, end);

	TE_SetupBeamPoints(start, end, g_iBeamSprite, 0, 0, 0, MEDIC_TICK + 0.05,
		2.5, 2.5, 1, 0.0, { 80, 150, 255, 190 }, 0);
	TE_SendToAll();
}

void ShowMedicHint(int client, float now)
{
	if (g_bUberActive[client])
	{
		int seconds = RoundToCeil(g_fUberEnds[client] - now);
		PrintHintText(client, "UBERCHARGE ACTIVE: %d seconds", seconds);
		return;
	}

	int charge = RoundToFloor(g_fCharge[client]);
	if (charge >= 100)
		PrintHintText(client, "MEDIGUN | UBER READY - reload or !uber");
	else if (g_iHealTarget[client] > 0 && IsValidHealPatient(client, g_iHealTarget[client]))
	{
		char name[MAX_NAME_LENGTH];
		GetClientName(g_iHealTarget[client], name, sizeof(name));
		PrintHintText(client, "HEALING %s | UBER %d%% - click them to stop", name, charge);
	}
	else
		PrintHintText(client, "MEDIGUN | UBER %d%% - click a Survivor to heal", charge);
}

void TryActivateUber(int client)
{
	if (g_bUberActive[client])
		return;
	if (g_fCharge[client] < 100.0)
	{
		PrintToChat(client, "\x04[TF2C]\x01 UberCharge is only \x05%d%%\x01.", RoundToFloor(g_fCharge[client]));
		return;
	}

	g_bUberActive[client] = true;
	g_iActiveUbers++;
	g_fUberEnds[client] = GetGameTime() + g_cvUberDuration.FloatValue;
	int patient = g_iHealTarget[client];
	if (patient <= 0 || !CanHealPatient(client, patient))
		patient = GetHealingTarget(client);
	g_iUberPatient[client] = patient;
	g_fCharge[client] = 0.0;

	if (g_iUberPatient[client] > 0)
		PrintToChat(client, "\x04[TF2C]\x01 UberCharge activated! You and your patient are invulnerable.");
	else
		PrintToChat(client, "\x04[TF2C]\x01 UberCharge activated! You are invulnerable.");
}

void StopUber(int client, bool notify)
{
	if (!g_bUberActive[client])
		return;

	g_bUberActive[client] = false;
	if (g_iActiveUbers > 0)
		g_iActiveUbers--;
	g_fUberEnds[client] = 0.0;
	g_iUberPatient[client] = 0;
	if (notify && IsClientInGame(client))
		PrintToChat(client, "\x04[TF2C]\x01 UberCharge ended.");
}

void ResetMedicState(int client, bool resetCharge)
{
	if (client < 1 || client > MaxClients)
		return;

	g_bMedigunOut[client] = false;
	StopUber(client, false);
	g_iHealTarget[client] = 0;
	g_fHealRemainder[client] = 0.0;
	g_fNextHint[client] = 0.0;
	g_iLastButtons[client] = 0;
	if (resetCharge)
		g_fCharge[client] = 0.0;
}
