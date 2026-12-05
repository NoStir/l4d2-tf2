/**
 * TF2 Classes for L4D2 — core plugin (prototype)
 *
 * Phase 1: class selection, per-class max health and move speed,
 * and Scout's double jump. Abilities and models come later.
 *
 * Commands:
 *   sm_class / !class   Open the class menu
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

#define _TF2C_CORE
#include <tf2classes>

#define PLUGIN_VERSION  "0.2.0"
#define TEAM_SURVIVOR   2

static const char g_sClassName[TF2C_CLASS_COUNT][] =
{
	"None", "Scout", "Soldier", "Pyro", "Demoman",
	"Heavy", "Engineer", "Medic", "Sniper", "Spy"
};

// TF2 health divided by ~1.5, so Medic lands on L4D2's stock 100.
// TF2 originals: 125 200 175 175 300 125 150 125 125
static const int g_iClassHealth[TF2C_CLASS_COUNT] =
{
	100, 85, 135, 115, 115, 200, 85, 100, 85, 85
};

// Straight from TF2 (percent of base speed).
static const float g_fClassSpeed[TF2C_CLASS_COUNT] =
{
	1.0, 1.33, 0.80, 1.0, 0.93, 0.77, 1.0, 1.07, 1.0, 1.07
};

int  g_iClass[MAXPLAYERS + 1];
bool g_bPendingApply[MAXPLAYERS + 1];   // class chosen while incapped
bool g_bCanDoubleJump[MAXPLAYERS + 1];
int  g_iLastButtons[MAXPLAYERS + 1];

ConVar g_cvDoubleJumpVelocity;
GlobalForward g_fwdClassChanged;

public Plugin myinfo =
{
	name        = "TF2 Classes for L4D2",
	author      = "TF2 Classes mod team",
	description = "Play as the TF2 classes in Left 4 Dead 2",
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

	CreateNative("TF2C_GetClientClass", Native_GetClientClass);
	g_fwdClassChanged = new GlobalForward("TF2C_OnClassChanged", ET_Ignore, Param_Cell, Param_Cell, Param_Cell);
	RegPluginLibrary("tf2classes");
	return APLRes_Success;
}

public any Native_GetClientClass(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	if (client < 1 || client > MaxClients)
		return ThrowNativeError(SP_ERROR_NATIVE, "Invalid client index %d", client);
	return g_iClass[client];
}

/** Sets the class and tells other plugins, if it actually changed. */
void ChangeClass(int client, int newClass)
{
	int oldClass = g_iClass[client];
	g_iClass[client] = newClass;
	if (oldClass == newClass)
		return;

	Call_StartForward(g_fwdClassChanged);
	Call_PushCell(client);
	Call_PushCell(oldClass);
	Call_PushCell(newClass);
	Call_Finish();
}

public void OnPluginStart()
{
	CreateConVar("tf2c_version", PLUGIN_VERSION, "TF2 Classes version", FCVAR_NOTIFY | FCVAR_DONTRECORD);
	g_cvDoubleJumpVelocity = CreateConVar("tf2c_scout_doublejump_velocity", "290.0",
		"Upward velocity of the Scout's double jump.", FCVAR_NONE, true, 0.0);

	RegConsoleCmd("sm_class", Cmd_Class, "Choose your TF2 class");

	HookEvent("player_spawn",       Event_PlayerSpawn);
	HookEvent("revive_success",     Event_ReviveSuccess);
	HookEvent("bot_player_replace", Event_BotPlayerReplace);   // human takes over a bot
	HookEvent("player_bot_replace", Event_PlayerBotReplace);   // bot takes over a human
	HookEvent("player_disconnect",  Event_PlayerDisconnect, EventHookMode_Pre);
}

// ---------------------------------------------------------------------------
// Class menu
// ---------------------------------------------------------------------------

public Action Cmd_Class(int client, int args)
{
	if (client == 0 || !IsClientInGame(client))
	{
		ReplyToCommand(client, "[TF2C] This command is in-game only.");
		return Plugin_Handled;
	}
	ShowClassMenu(client);
	return Plugin_Handled;
}

void ShowClassMenu(int client)
{
	Menu menu = new Menu(MenuHandler_Class);
	menu.SetTitle("Choose your class");

	char info[4], display[64];
	for (int i = TF2C_CLASS_SCOUT; i < TF2C_CLASS_COUNT; i++)
	{
		IntToString(i, info, sizeof(info));
		FormatEx(display, sizeof(display), "%s  (%d HP, %d%% speed)",
			g_sClassName[i], g_iClassHealth[i], RoundToNearest(g_fClassSpeed[i] * 100.0));
		menu.AddItem(info, display, g_iClass[client] == i ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);
	}

	// 9 classes + exit fit on one radio-menu page.
	menu.Pagination = MENU_NO_PAGINATION;
	menu.ExitButton = true;
	menu.Display(client, MENU_TIME_FOREVER);
}

public int MenuHandler_Class(Menu menu, MenuAction action, int param1, int param2)
{
	if (action == MenuAction_Select)
	{
		char info[4];
		menu.GetItem(param2, info, sizeof(info));
		SetClass(param1, StringToInt(info));
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

void SetClass(int client, int newClass)
{
	ChangeClass(client, newClass);
	PrintToChat(client, "\x04[TF2C]\x01 You are now the \x05%s\x01.", g_sClassName[newClass]);

	if (!IsLiveSurvivor(client))
		return; // applied on next spawn

	if (IsIncapped(client))
	{
		g_bPendingApply[client] = true;
		PrintToChat(client, "\x04[TF2C]\x01 It takes effect once you're back on your feet.");
		return;
	}
	ApplyClass(client);
}

// ---------------------------------------------------------------------------
// Applying class stats
// ---------------------------------------------------------------------------

/**
 * Sets max health and speed for the client's class. Current health is scaled
 * by the same ratio as max health, so switching class can't be used to heal,
 * and a fresh spawn (100/100) lands on full health for the new class.
 */
void ApplyClass(int client)
{
	int cls = g_iClass[client];
	g_bPendingApply[client] = false;

	int oldMax = GetEntProp(client, Prop_Data, "m_iMaxHealth");
	int newMax = g_iClassHealth[cls];
	if (oldMax <= 0)
		oldMax = 100;

	if (oldMax != newMax)
	{
		int health = GetClientHealth(client);
		int scaled = RoundToCeil(float(health) * float(newMax) / float(oldMax));
		if (scaled < 1)      scaled = 1;
		if (scaled > newMax) scaled = newMax;

		SetEntProp(client, Prop_Data, "m_iMaxHealth", newMax);
		SetEntityHealth(client, scaled);
	}

	// Prototype speed control. Move to Left4DHooks' run-speed forwards later so
	// it stacks cleanly with adrenaline and other plugins.
	SetEntPropFloat(client, Prop_Send, "m_flLaggedMovementValue", g_fClassSpeed[cls]);

	// TODO(phase 3): SetEntityModel(client, <class model>) once models are ported.
}

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0)
		CreateTimer(0.1, Timer_ApplyAfterSpawn, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_ApplyAfterSpawn(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (client > 0 && IsLiveSurvivor(client) && !IsIncapped(client))
		ApplyClass(client);
	return Plugin_Stop;
}

public void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("subject"));
	if (client > 0 && g_bPendingApply[client] && IsLiveSurvivor(client))
		ApplyClass(client);
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
	int player = GetClientOfUserId(event.GetInt("player"));
	if (player > 0 && IsLiveSurvivor(player) && !IsIncapped(player))
		ApplyClass(player);
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
	// The bot inherits the idle/leaving player's class so its health stays valid.
	int player = GetClientOfUserId(event.GetInt("player"));
	int bot    = GetClientOfUserId(event.GetInt("bot"));
	if (player > 0 && bot > 0)
	{
		ChangeClass(bot, g_iClass[player]);
		if (IsLiveSurvivor(bot) && !IsIncapped(bot))
			ApplyClass(bot);
	}
}

public void Event_PlayerDisconnect(Event event, const char[] name, bool dontBroadcast)
{
	// Fires on real disconnects only, so classes survive map changes.
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0)
		ResetClient(client);
}

void ResetClient(int client)
{
	g_iClass[client]         = TF2C_CLASS_NONE;
	g_bPendingApply[client]  = false;
	g_bCanDoubleJump[client] = false;
	g_iLastButtons[client]   = 0;
}

// ---------------------------------------------------------------------------
// Scout double jump
// ---------------------------------------------------------------------------

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	int lastButtons = g_iLastButtons[client];
	g_iLastButtons[client] = buttons;

	if (g_iClass[client] != TF2C_CLASS_SCOUT || !IsLiveSurvivor(client))
		return Plugin_Continue;

	if (GetEntityFlags(client) & FL_ONGROUND)
	{
		g_bCanDoubleJump[client] = true;
		return Plugin_Continue;
	}

	bool jumpPressed = (buttons & IN_JUMP) && !(lastButtons & IN_JUMP);
	if (!jumpPressed || !g_bCanDoubleJump[client])
		return Plugin_Continue;

	if (GetEntityMoveType(client) == MOVETYPE_LADDER || IsIncapped(client) || IsPinned(client))
		return Plugin_Continue;

	g_bCanDoubleJump[client] = false;

	float velocity[3];
	GetEntPropVector(client, Prop_Data, "m_vecVelocity", velocity);

	// Like TF2: redirect horizontal momentum toward the keys being held.
	float eye[3], fwd[3], right[3], wish[3];
	eye[1] = angles[1];
	GetAngleVectors(eye, fwd, right, NULL_VECTOR);
	wish[0] = fwd[0] * vel[0] + right[0] * vel[1];
	wish[1] = fwd[1] * vel[0] + right[1] * vel[1];

	if (GetVectorLength(wish) > 0.0)
	{
		NormalizeVector(wish, wish);
		float hspeed = SquareRoot(velocity[0] * velocity[0] + velocity[1] * velocity[1]);
		if (hspeed < 250.0)
			hspeed = 250.0;
		velocity[0] = wish[0] * hspeed;
		velocity[1] = wish[1] * hspeed;
	}
	velocity[2] = g_cvDoubleJumpVelocity.FloatValue;

	TeleportEntity(client, NULL_VECTOR, NULL_VECTOR, velocity);
	return Plugin_Continue;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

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
	return GetEntPropEnt(client, Prop_Send, "m_tongueOwner")     > 0
		|| GetEntPropEnt(client, Prop_Send, "m_pounceAttacker")  > 0
		|| GetEntPropEnt(client, Prop_Send, "m_jockeyAttacker")  > 0
		|| GetEntPropEnt(client, Prop_Send, "m_pummelAttacker")  > 0
		|| GetEntPropEnt(client, Prop_Send, "m_carryAttacker")   > 0;
}
