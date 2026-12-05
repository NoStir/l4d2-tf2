#if defined _tf2classes_included
 #endinput
#endif
#define _tf2classes_included

enum
{
	TF2C_CLASS_NONE = 0,
	TF2C_CLASS_SCOUT,
	TF2C_CLASS_SOLDIER,
	TF2C_CLASS_PYRO,
	TF2C_CLASS_DEMOMAN,
	TF2C_CLASS_HEAVY,
	TF2C_CLASS_ENGINEER,
	TF2C_CLASS_MEDIC,
	TF2C_CLASS_SNIPER,
	TF2C_CLASS_SPY,
	TF2C_CLASS_COUNT
};

/**
 * Returns the client's chosen class (TF2C_CLASS_*).
 */
native int TF2C_GetClientClass(int client);

/**
 * Called after a client's class changes, including when a bot takes over a
 * player's survivor and inherits their class.
 */
forward void TF2C_OnClassChanged(int client, int oldClass, int newClass);

#if !defined _TF2C_CORE
public SharedPlugin __pl_tf2classes =
{
	name = "tf2classes",
	file = "tf2classes.smx",
#if defined REQUIRE_PLUGIN
	required = 1,
#else
	required = 0,
#endif
};
#endif
