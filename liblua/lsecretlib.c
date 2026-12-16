/* Licensed under the terms of the MIT License; see full copyright information
 * in the "LICENSE" file or at <http://www.lua.org/license.html> */

/*
** Secret value library: an approximation of the World of Warcraft 12.x
** "secret values" system, built on elune's taint model. Behaviour follows
** the Blizzard API documentation and warcraft.wiki.gg "Secret Values", and
** the behaviour and error texts seen by tainted code were checked in game
** (WoW Forever 1.60.1). How untainted code handles secrets, and when tables
** become forbidden, can't be observed from addon code and remain inferred.
*/

#define LUA_LIB

#include "lua.h"

#include "lauxlib.h"
#include "lualib.h"

/* true if 'v' is a value that 'scrub' keeps */
static int isprimitive (lua_State *L, int idx) {
    switch (lua_type(L, idx)) {
        case LUA_TNIL:
        case LUA_TBOOLEAN:
        case LUA_TNUMBER:
        case LUA_TSTRING:
            return 1;
        default:
            return 0;
    }
}

static int secret_issecretvalue (lua_State *L) {
    luaL_checkany(L, 1);
    lua_pushboolean(L, lua_issecret(L, 1));
    return 1;
}

static int secret_issecrettable (lua_State *L) {
    luaL_checkany(L, 1);
    lua_pushboolean(L, lua_issecret(L, 1) || (lua_istable(L, 1) && lua_gettablesecrecy(L, 1) != 0));
    return 1;
}

static int secret_canaccesssecrets (lua_State *L) {
    lua_pushboolean(L, lua_cansecret(L));
    return 1;
}

static int secret_canaccessvalue (lua_State *L) {
    luaL_checkany(L, 1);
    lua_pushboolean(L, lua_cansecret(L) || !lua_issecret(L, 1));
    return 1;
}

static int secret_canaccessallvalues (lua_State *L) {
    int n = lua_gettop(L);
    int i;
    int ok = 1;
    if (!lua_cansecret(L)) {
        for (i = 1; i <= n; i++) {
            if (lua_issecret(L, i)) {
                ok = 0;
                break;
            }
        }
    }
    lua_pushboolean(L, ok);
    return 1;
}

static int secret_canaccesstable (lua_State *L) {
    if (lua_type(L, 1) != LUA_TTABLE) { /* not luaL_checktype: that rejects secret tables */
        luaL_typerror(L, 1, lua_typename(L, LUA_TTABLE));
    }
    lua_pushboolean(L, lua_cansecret(L) ||
                           (!lua_issecret(L, 1) && !(lua_gettablesecrecy(L, 1) & LUA_TABLESECRET_FORBIDDEN)));
    return 1;
}

static int secret_hasanysecretvalues (lua_State *L) {
    int n = lua_gettop(L);
    int i;
    for (i = 1; i <= n; i++) {
        if (lua_issecret(L, i)) {
            lua_pushboolean(L, 1);
            return 1;
        }
    }
    lua_pushboolean(L, 0);
    return 1;
}

static int secret_secretwrap (lua_State *L) {
    int n = lua_gettop(L);
    int i;
    for (i = 1; i <= n; i++) {
        lua_setsecret(L, i, 1);
    }
    return n;
}

static int secret_secretunwrap (lua_State *L) {
    int n = lua_gettop(L);
    int i;
    if (!lua_cansecret(L)) {
        return luaL_error(L, "cannot unwrap secret values from a tainted context");
    }
    for (i = 1; i <= n; i++) {
        lua_setsecret(L, i, 0);
    }
    return n;
}

static int secret_scrubsecretvalues (lua_State *L) {
    int n = lua_gettop(L);
    int i;
    for (i = 1; i <= n; i++) {
        if (lua_issecret(L, i)) {
            lua_pushnil(L);
            lua_replace(L, i);
        }
    }
    return n;
}

static int secret_scrub (lua_State *L) {
    int n = lua_gettop(L);
    int i;
    for (i = 1; i <= n; i++) {
        if (lua_issecret(L, i) || !isprimitive(L, i)) {
            lua_pushnil(L);
            lua_replace(L, i);
        }
    }
    return n;
}

static int secret_dropsecretaccess (lua_State *L) {
    luaL_forceinsecure(L);
    return 0;
}

/*
** Elune-only helpers (in the debug library) to configure the policy of C
** functions and the secrecy of tables, e.g. from a test harness that stubs
** the WoW API.
*/

static const char *const policynames[] = { "default", "allowtainted", "notallowed", "passthrough", NULL };
static const int policyflags[] = { LUA_SECRETARGS_DEFAULT, LUA_SECRETARGS_ALLOWTAINTED, LUA_SECRETARGS_NOTALLOWED,
                                   LUA_SECRETARGS_PASSTHROUGH };

/* debug.setsecretargs(func, policy...) */
static int secret_setsecretargs (lua_State *L) {
    int n = lua_gettop(L);
    int policy = 0;
    int i;
    luaL_checktype(L, 1, LUA_TFUNCTION);
    luaL_argcheck(L, lua_iscfunction(L, 1), 1, "C function expected");
    for (i = 2; i <= n; i++) {
        policy |= policyflags[luaL_checkoption(L, i, NULL, policynames)];
    }
    lua_setsecretargs(L, 1, policy);
    return 0;
}

/* debug.getsecretargs(func) -> policy names */
static int secret_getsecretargs (lua_State *L) {
    int policy;
    int n = 0;
    int i;
    luaL_checktype(L, 1, LUA_TFUNCTION);
    policy = lua_getsecretargs(L, 1);
    for (i = 1; policynames[i] != NULL; i++) {
        if (policy & policyflags[i]) {
            lua_pushstring(L, policynames[i]);
            n++;
        }
    }
    if (n == 0) {
        lua_pushstring(L, policynames[0]);
        n = 1;
    }
    return n;
}

/* debug.settablesecrecy(table, secretvalues, forbidden) */
static int secret_settablesecrecy (lua_State *L) {
    int flags = 0;
    luaL_checktype(L, 1, LUA_TTABLE);
    if (lua_toboolean(L, 2)) {
        flags |= LUA_TABLESECRET_VALUES;
    }
    if (lua_toboolean(L, 3)) {
        flags |= LUA_TABLESECRET_FORBIDDEN;
    }
    lua_settablesecrecy(L, 1, flags);
    return 0;
}

static const luaL_Reg secret_globals[] = {
    { "canaccessallvalues", secret_canaccessallvalues },
    { "canaccesssecrets", secret_canaccesssecrets },
    { "canaccesstable", secret_canaccesstable },
    { "canaccessvalue", secret_canaccessvalue },
    { "dropsecretaccess", secret_dropsecretaccess },
    { "hasanysecretvalues", secret_hasanysecretvalues },
    { "issecrettable", secret_issecrettable },
    { "issecretvalue", secret_issecretvalue },
    { "scrub", secret_scrub },
    { "scrubsecretvalues", secret_scrubsecretvalues },
    { "secretwrap", secret_secretwrap },
    /* clang-format off */
    { NULL, NULL },
    /* clang-format on */
};

static const luaL_Reg secret_debug[] = {
    { "getsecretargs", secret_getsecretargs },
    { "secretunwrap", secret_secretunwrap }, /* documented, but nil for addons in game */
    { "setsecretargs", secret_setsecretargs },
    { "settablesecrecy", secret_settablesecrecy },
    /* clang-format off */
    { NULL, NULL },
    /* clang-format on */
};

#define AT LUA_SECRETARGS_ALLOWTAINTED
#define PT LUA_SECRETARGS_PASSTHROUGH

/*
** Policies for builtin C functions. C functions are checked when they convert a
** secret (to a string, number or boolean), not when they receive one, as in
** game. By default tainted callers may not convert secrets; these may, and
** their results become secret. Functions that only pass values along (type,
** select, pcall, tinsert, ...) need no entry.
*/
static const struct {
    const char *lib; /* NULL for globals */
    const char *name;
    int policy;
} secret_policies[] = {
    /* wiki and in-game tests: concatenation and formatting accept secrets */
    { NULL, "strconcat", AT },
    { NULL, "strjoin", AT },
    { NULL, "tostring", AT },
    { "string", "format", AT },
    { "string", "join", AT },
    /* in game, print accepts secrets */
    { NULL, "print", AT | PT },
};

#undef AT
#undef PT

/* sets policies on the functions found in the table at 'env' */
static void setpolicies (lua_State *L, int env) {
    size_t i;
    for (i = 0; i < sizeof(secret_policies) / sizeof(secret_policies[0]); i++) {
        if (secret_policies[i].lib == NULL) {
            lua_getfield(L, env, secret_policies[i].name);
        } else {
            lua_getfield(L, env, secret_policies[i].lib);
            if (!lua_istable(L, -1)) {
                lua_pop(L, 1);
                continue;
            }
            lua_getfield(L, -1, secret_policies[i].name);
            lua_remove(L, -2);
        }
        if (lua_iscfunction(L, -1)) {
            lua_setsecretargs(L, -1, secret_policies[i].policy);
        }
        lua_pop(L, 1);
    }
}

LUALIB_API int luaopen_secrets (lua_State *L) {
    luaL_register(L, "_G", secret_globals);
    lua_pop(L, 1);
    luaL_register(L, LUA_DBLIBNAME, secret_debug);
    lua_pop(L, 1);
    setpolicies(L, LUA_GLOBALSINDEX);
    return 0;
}

/* reference environment: the game's functions only, without the debug helpers */
LUALIB_API int luaopen_elune_secrets (lua_State *L) {
    lua_pushvalue(L, LUA_ENVIRONINDEX);
    luaL_setfuncs(L, secret_globals, 0);
    lua_pop(L, 1);
    setpolicies(L, LUA_ENVIRONINDEX);
    return 0;
}
