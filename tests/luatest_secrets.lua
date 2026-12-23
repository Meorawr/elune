--
-- Secret value conformance tests.
--
-- These cases describe what tainted (addon) code may do with secret values,
-- and the errors it gets otherwise. The expected results and error messages
-- were recorded in the reference client (WoW Forever 1.60.1, December 2026)
-- by running these cases from an addon. As with luatest_scriptcases.lua,
-- don't add anything here that wouldn't work in the reference client.
--

-- luacheck: globals forceinsecure securecall geterrorhandler seterrorhandler
-- luacheck: globals secretwrap issecretvalue issecrettable canaccessvalue canaccessallvalues
-- luacheck: globals canaccesstable canaccesssecrets hasanysecretvalues scrub scrubsecretvalues
-- luacheck: globals secretunwrap strjoin strconcat strsplit tinsert wipe getmetatable

local case = _G.case
    or function(name, func)
        local olderrhandler = geterrorhandler()
        local errors = {}

        seterrorhandler(function(err)
            table.insert(errors, err)
        end)
        securecall(func)
        seterrorhandler(olderrhandler)

        print(
            string.format("Test %s: [ %s ]", name, (#errors > 0 and "\124cffff0000FAIL\124r" or "\124cff00ff00OK\124r"))
        )

        for _, err in ipairs(errors) do
            olderrhandler(err)
        end
    end

-- Describes values as "a,<secret>,nil"; messages have their location removed
-- and the taint source replaced by %TAINT%.
local function describe(...)
    local out = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if issecretvalue(v) then
            out[i] = "<secret>"
        else
            out[i] = string.gsub(string.gsub(tostring(v), "^[^:]*:%d+: ", ""), "tainted by '[^']*'", "tainted by '%%TAINT%%'")
        end
    end
    return table.concat(out, ",")
end

-- Runs 'func' with tainted execution and describes the outcome as
-- ("ok", results) or ("error", message).
local function runtainted(func, ...)
    local args = { n = select("#", ...), ... }
    local status, detail
    securecall(function()
        forceinsecure()
        local results = { n = 0 }
        local function pack(...)
            results = { n = select("#", ...), ... }
        end
        pack(pcall(func, unpack(args, 1, args.n)))
        if results[1] then
            status, detail = "ok", describe(unpack(results, 2, results.n))
        else
            status, detail = "error", describe(results[2])
        end
    end)
    return status, detail
end

local S = secretwrap
local function id(...)
    return ...
end

-- { name, function, expected status, expected results or message (nil: not compared), arguments... }
local cases = {
    -- arithmetic
    { "add", function(v) return v + 1 end, "error", "attempt to perform arithmetic on local 'v' (a secret number value, while execution tainted by '%TAINT%')", S(1) },
    { "unary minus", function(v) return -v end, "error", "attempt to perform arithmetic on local 'v' (a secret number value, while execution tainted by '%TAINT%')", S(1) },
    { "multiply numeric string", function(v) return 2 * v end, "error", "attempt to perform arithmetic on local 'v' (a secret string value, while execution tainted by '%TAINT%')", S("3") },
    -- comparisons
    { "== number", function(v) return v == 1 end, "error", "attempt to compare local 'v' (a secret number value, while execution tainted by '%TAINT%')", S(1) },
    { "~= nil", function(v) return v ~= nil end, "ok", "true", S("x") },
    { "< number", function(v) return v < 1 end, "error", "attempt to compare local 'v' (a secret number value, while execution tainted by '%TAINT%')", S(1) },
    { "<= string", function(v) return "a" <= v end, "error", "attempt to compare local 'v' (a secret string value, while execution tainted by '%TAINT%')", S("b") },
    { "== two secrets", function(a, b) return a == b end, "error", "attempt to compare local 'a' (a secret number value, while execution tainted by '%TAINT%')", S(1), S(1) },
    -- boolean tests
    { "if secret boolean", function(v) if v then return 1 end end, "error", "attempt to perform boolean test on local 'v' (a secret boolean value, while execution tainted by '%TAINT%')", S(true) },
    { "not secret boolean", function(v) return not v end, "error", "attempt to negate local 'v' (a secret boolean value, while execution tainted by '%TAINT%')", S(false) },
    { "secret boolean and", function(v) return v and 1 end, "error", "attempt to perform boolean test on local 'v' (a secret boolean value, while execution tainted by '%TAINT%')", S(false) },
    { "if secret string", function(v) if v then return 1 end end, "ok", "1", S("x") },
    { "not secret number", function(v) return not v end, "ok", "false", S(0) },
    { "secret string or", function(v) return v or 1 end, "ok", "<secret>", S("x") },
    -- length, indexing, calls, keys
    { "# string", function(v) return #v end, "error", "attempt to get length of local 'v' (a secret string value, while execution tainted by '%TAINT%')", S("abc") },
    { "# table", function(v) return #v end, "error", "attempt to get length of local 'v' (a secret table value, while execution tainted by '%TAINT%')", S({1}) },
    { "index table", function(v) return v.x end, "error", "attempt to index local 'v' (a secret table value, while execution tainted by '%TAINT%')", S({x = 1}) },
    { "assign into table", function(v) v.x = 1 end, "error", "attempt to perform indexed assignment on local 'v' (a secret table value, while execution tainted by '%TAINT%')", S({}) },
    { "string method", function(v) return v:upper() end, "error", "attempt to index local 'v' (a secret string value, while execution tainted by '%TAINT%')", S("abc") },
    { "call function", function(v) return v() end, "error", "attempt to call local 'v' (a secret function value, while execution tainted by '%TAINT%')", S(print) },
    { "store as key", function(v) local t = {}; t[v] = 1 end, "error", "attempted to perform indexed assignment on a table that cannot be indexed with secret keys", S("k") },
    { "look up by key", function(v) local t = {k = 1}; return t[v] end, "error", "attempted to index a table that cannot be indexed with secret keys", S("k") },
    { "rawset key", function(v) rawset({}, v, 1) end, "error", "attempted to perform indexed assignment on a table that cannot be indexed with secret keys", S("k") },
    { "for bound", function(v) for _ = 1, v do end end, "error", "'for' limit must be a number", S(3) },
    -- allowed: storing, passing, concatenation, formatting
    { "store as value", function(v) local t = {v}; t.x = v; return t[1], t.x end, "ok", "<secret>,<secret>", S("a") },
    { "pass to Lua function", function(v) return id(v) end, "ok", "<secret>", S("a") },
    { "concat strings", function(v) return "a" .. v end, "ok", "<secret>", S("b") },
    { "concat number", function(v) return v .. "" end, "ok", "<secret>", S(5) },
    { "string.format %s", function(v) return string.format("%s!", v) end, "ok", "<secret>", S("a") },
    { "string.format %d", function(v) return string.format("%d", v) end, "ok", "<secret>", S(5) },
    { "strjoin", function(v) return strjoin(",", "a", v) end, "ok", "<secret>", S("b") },
    { "strconcat", function(v) return strconcat("a", v) end, "ok", "<secret>", S("b") },
    { "tostring", function(v) return tostring(v) end, "ok", "<secret>", S(5) },
    { "type", function(v) return type(v) end, "ok", "number", S(5) },
    { "select #", function(v) return select("#", v, v) end, "ok", "2", S(5) },
    { "pcall passthrough", function(v) return pcall(id, v) end, "ok", "true,<secret>", S(5) },
    { "tinsert", function(v) local t = {}; tinsert(t, v); return t[1] end, "ok", "<secret>", S("a") },
    { "rawset value", function(v) local t = {}; rawset(t, "k", v); return t.k end, "ok", "<secret>", S("a") },
    { "unpack", function(v) return unpack({v}) end, "ok", "<secret>", S("a") },
    { "assert secret string", function(v) return (assert(v)) end, "ok", "<secret>", S("a") },
    -- C functions refuse to convert secrets for tainted callers
    { "string.upper", function(v) return string.upper(v) end, "error", "attempt to perform string conversion on a secret string value (execution tainted by '%TAINT%')", S("a") },
    { "string.len", function(v) return string.len(v) end, "error", "attempt to perform string conversion on a secret string value (execution tainted by '%TAINT%')", S("a") },
    { "string.rep count", function(v) return ("x"):rep(v) end, "error", "attempt to perform numeric conversion on a secret number value (execution tainted by '%TAINT%')", S(2) },
    { "strsplit", function(v) return strsplit("-", v) end, "error", "attempt to perform string conversion on a secret string value (execution tainted by '%TAINT%')", S("a-b") },
    { "math.floor", function(v) return math.floor(v) end, "error", "attempt to perform numeric conversion on a secret number value (execution tainted by '%TAINT%')", S(1.5) },
    { "tonumber", function(v) return tonumber(v) end, "ok", "nil", S("1") },
    { "table.concat", function(v) return table.concat({v}) end, "error", "invalid value (secret) at index 1 in table for 'concat'", S("a") },
    -- query functions
    { "issecretvalue", function(v) return issecretvalue(v), issecretvalue(1) end, "ok", "true,false", S(1) },
    { "canaccessvalue", function(v) return canaccessvalue(v), canaccessvalue(1) end, "ok", "false,true", S(1) },
    { "canaccesssecrets", function() return canaccesssecrets() end, "ok", "false" },
    { "hasanysecretvalues", function(v) return hasanysecretvalues(1, v), hasanysecretvalues(1, 2) end, "ok", "true,false", S(1) },
    { "canaccessallvalues", function(v) return canaccessallvalues(1, v), canaccessallvalues(1, 2) end, "ok", "false,true", S(1) },
    { "issecrettable secret table", function(v) return issecrettable(v) end, "ok", "true", S({}) },
    { "scrubsecretvalues", function(v) return scrubsecretvalues(v, 2) end, "ok", "nil,2", S(1) },
    { "scrub", function(v) return scrub(v, 2, {}) end, "ok", "nil,2,nil", S(1) },
    { "secretunwrap", function(v) return secretunwrap(v) end, "error", nil, S(1) },
    { "secretwrap result", function() return secretwrap(1) end, "ok", "<secret>" },
    -- comparisons and error texts in Lua
    { "== nil", function(v) return v == nil, nil == v end, "ok", "false,false", S(1) },
    -- not recorded in the client yet: addons there compare a secret GUID with a creature's number
    { "== another type", function(v) return v == 1, 1 == v, v ~= 1, v == true end, "ok", "false,false,true,false", S("x") },
    { "== true", function(v) return v == true end, "error", "attempt to compare local 'v' (a secret boolean value, while execution tainted by '%TAINT%')", S(true) },
    { "field arithmetic", function(t) return t.x + 1 end, "error", "attempt to perform arithmetic on field 'x' (a secret number value, while execution tainted by '%TAINT%')", {x = S(1)} },
    { "upvalue compare", function(v) return (function() return v < 1 end)() end, "error", "attempt to compare upvalue 'v' (a secret number value, while execution tainted by '%TAINT%')", S(1) },
    { "concat secret table", function(v) return v .. "" end, "error", "attempt to concatenate local 'v' (a secret table value, while execution tainted by '%TAINT%')", S({}) },
    { "concat secret boolean", function(v) return "a" .. v end, "error", "attempt to concatenate local 'v' (a secret boolean value, while execution tainted by '%TAINT%')", S(true) },
    { "for initial value", function(v) for _ = v, 2 do end end, "error", "'for' initial value must be a number", S(1) },
    { "for step", function(v) for _ = 1, 2, v do end end, "error", "'for' step must be a number", S(1) },
    { "call via pcall", function(v) return pcall(v) end, "ok", "false,attempt to call a secret function value (execution tainted by '%TAINT%')", S(print) },
    { "error with secret", function(v) return pcall(error, v) end, "ok", "false,<secret>", S("boom") },
    -- C functions: comparisons, lengths, booleans
    { "rawequal", function(v) return rawequal(v, 1) end, "error", "attempt to compare a secret number value (execution tainted by '%TAINT%')", S(1) },
    -- not recorded in the client yet
    { "rawequal another type", function(v) return rawequal(v, 1), rawequal(1, v) end, "ok", "false,false", S("x") },
    { "table.sort", function(a, b) local t = {a, b}; table.sort(t) end, "error", "attempt to compare a secret number value (execution tainted by '%TAINT%')", S(2), S(1) },
    { "table.getn secret table", function(v) return table.getn(v) end, "error", "bad argument #1 to 'getn' (table expected, got secret)", S({1}) },
    { "tinsert into secret table", function(v) tinsert(v, 1) end, "error", "bad argument #1 to 'tinsert' (table expected, got secret)", S({}) },
    { "assert secret true", function(v) return (assert(v)) end, "error", "attempt to perform boolean test on a secret boolean value (execution tainted by '%TAINT%')", S(true) },
    { "assert secret false", function(v) return (assert(v, "msg")) end, "error", "attempt to perform boolean test on a secret boolean value (execution tainted by '%TAINT%')", S(false) },
    { "select secret index", function(v) return select(v, "a", "b") end, "error", "attempt to perform numeric conversion on a secret number value (execution tainted by '%TAINT%')", S(1) },
    { "find secret pattern", function(v) return ("abc"):find(v) end, "error", "attempt to perform string conversion on a secret string value (execution tainted by '%TAINT%')", S("b") },
    { "math.max", function(v) return math.max(v, 2) end, "error", "attempt to perform numeric conversion on a secret number value (execution tainted by '%TAINT%')", S(1) },
    -- conversions to string of non-string secrets
    { "tostring secret boolean", function(v) return tostring(v) end, "ok", "<secret>", S(true) },
    { "tostring secret table", function(v) return tostring(v) end, "ok", "<secret>", S({}) },
    { "tostring secret nil", function(v) return tostring(v) end, "ok", "nil", S(nil) },
    { "secretwrap nil", function() return issecretvalue(secretwrap(nil)) end, "ok", "true" },
    -- C functions operating on a secret table
    { "rawget secret table", function(v) return rawget(v, 1) end, "error", "bad argument #1 to 'rawget' (table expected, got secret)", S({1}) },
    { "rawset secret table", function(v) rawset(v, 1, 1) end, "error", "bad argument #1 to 'rawset' (table expected, got secret)", S({}) },
    { "next secret table", function(v) return next(v) end, "error", "bad argument #1 to 'next' (table expected, got secret)", S({1}) },
    { "pairs secret table", function(v) for _ in pairs(v) do end end, "error", "bad argument #1 to 'pairs' (table expected, got secret)", S({1}) },
    { "ipairs secret table", function(v) for _ in ipairs(v) do end end, "error", "bad argument #1 to 'ipairs' (table expected, got secret)", S({1}) },
    { "unpack secret table", function(v) return unpack(v) end, "error", "bad argument #1 to 'unpack' (table expected, got secret)", S({1}) },
    { "setmetatable secret table", function(v) setmetatable(v, {}) end, "error", "bad argument #1 to 'setmetatable' (table expected, got secret)", S({}) },
    { "getmetatable secret table", function(v) return getmetatable(v) end, "error", "attempt to get metatable of a secret table value (execution tainted by '%TAINT%')", S({}) },
    { "wipe secret table", function(v) wipe(v) end, "error", "bad argument #1 to 'wipe' (table expected, got secret)", S({1}) },
    { "canaccesstable secret table", function(v) return canaccesstable(v) end, "ok", "false", S({}) },
}

for _, test in ipairs(cases) do
    case("secrets: " .. test[1], function()
        local status, detail = runtainted(test[2], unpack(test, 5, table.maxn(test)))
        assert(status == test[3], string.format("expected %s, got %s: %s", test[3], status, detail))
        assert(test[4] == nil or detail == test[4], string.format("expected %q, got %q", tostring(test[4]), detail))
    end)
end
