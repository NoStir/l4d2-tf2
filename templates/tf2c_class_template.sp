/**
 * TF2 Classes for L4D2 - <Class> (template)
 *
 * Starting point for a class plugin. To use it:
 *   1. Copy this file to addons/sourcemod/scripting/tf2c_<class>.sp (e.g. tf2c_soldier.sp).
 *   2. Set MY_CLASS, the myinfo block and the ConVar prefix (tf2c_<class>_...).
 *   3. Build it: .\tools\build_plugins.ps1 tf2c_<class>
 *
 * The core plugin (tf2classes.smx) owns the class menu, health and speed. A class
 * plugin only adds that class's abilities, and must clean up after itself when the
 * player switches away from the class (TF2C_OnClassChanged) or leaves.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <tf2classes>

#define PLUGIN_VERSION  "0.1.0"
#define TEAM_SURVIVOR   2
#define MY_CLASS        TF2C_CLASS_SOLDIER   // <- change this

ConVar g_cvEnabled;

public Plugin myinfo =
{
	name        = "TF2 Classes for L4D2: <Class>",
	author      = "TF2 Classes mod team",
	description = "<Class> abilities",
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
	g_cvEnabled = CreateConVar("tf2c_class_enabled", "1", "Turn this class's abilities on or off.", FCVAR_NONE, true, 0.0, true, 1.0);
}

public void OnAllPluginsLoaded()
{
	if (!LibraryExists("tf2classes"))
		SetFailState("Needs tf2classes.smx (the core plugin) loaded.");
}

/** True if the client is a living Survivor playing this class. */
bool IsMyClass(int client)
{
	return client > 0 && client <= MaxClients && IsClientInGame(client)
		&& GetClientTeam(client) == TEAM_SURVIVOR && IsPlayerAlive(client)
		&& TF2C_GetClientClass(client) == MY_CLASS;
}

public void TF2C_OnClassChanged(int client, int oldClass, int newClass)
{
	if (oldClass == MY_CLASS && newClass != MY_CLASS)
		CleanUp(client);    // take away anything this class gave them

	if (newClass == MY_CLASS && g_cvEnabled.BoolValue && IsClientInGame(client) && !IsFakeClient(client))
		PrintToChat(client, "\x04[TF2C]\x01 You're playing <Class>. <one line on how to use the abilities>");
}

public void OnClientDisconnect(int client)
{
	CleanUp(client);
}

/** Remove this class's entities, timers and effects for one player. */
void CleanUp(int client)
{
	#pragma unused client   // delete this line once CleanUp does something
}

// Example: run something every frame for players of this class.
public void OnPlayerRunCmdPost(int client, int buttons)
{
	if (!g_cvEnabled.BoolValue || !IsMyClass(client))
		return;
}
