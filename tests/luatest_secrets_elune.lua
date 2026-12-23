--
-- Secret value tests for elune-only behaviour: what secure code gets when it
-- operates on secrets, forbidden tables, and the debug library helpers. These
-- can't be observed from addon code in the reference client.
--

-- luacheck: globals forceinsecure securecall secretwrap issecretvalue issecrettable canaccesstable
-- luacheck: globals scrub scrubsecretvalues secretunwrap debug.secretunwrap debug.setsecretargs
-- luacheck: globals debug.getsecretargs debug.settablesecrecy
-- luacheck: globals strsplittable

-- Runs 'func' with tainted execution; returns pcall's results.
local function runtainted(func, ...)
    local args = { n = select("#", ...), ... }
    return securecall(function()
        forceinsecure()
        return pcall(func, unpack(args, 1, args.n))
    end)
end

case("secrets: secure arithmetic and length results are secret", function()
    local n = secretwrap(5)
    local r = n + 1
    assert(r == 6 and issecretvalue(r))
    assert(issecretvalue(-n))
    assert(issecretvalue(#secretwrap("abc")))
end)

case("secrets: secure conversions and concatenation results are secret", function()
    local n = secretwrap(5)
    assert(issecretvalue(n .. ""))
    assert(issecretvalue(tostring(n)))
    assert(issecretvalue(string.format("%d", n)))
    assert(issecretvalue(string.upper(secretwrap("a"))))
end)

case("secrets: secure comparisons return plain booleans", function()
    local equal = (secretwrap(5) == 5)
    assert(equal and not issecretvalue(equal))
end)

case("secrets: a table derived from a secret holds secrets, and is no secret table", function()
    -- A C function that converts a secret argument returns secrets; a table
    -- it returns is neither a secret nor a secret table, but what it holds is.
    local parts = strsplittable(",", secretwrap("a,b"))
    assert(type(parts) == "table" and not issecretvalue(parts))
    assert(not issecrettable(parts))
    assert(parts[1] == "a" and issecretvalue(parts[1]))

    -- Only what the function put there: a later value is what was stored.
    parts[3] = "c"
    assert(not issecretvalue(parts[3]))

    local ok, part = runtainted(function(t)
        return t[2]
    end, parts)
    assert(ok and issecretvalue(part))
end)

case("secrets: secrecy survives upvalues, varargs and returns", function()
    local s = secretwrap(42)
    local function id(...)
        return ...
    end
    local up = s
    local function get()
        return up
    end
    assert(issecretvalue(id(s)))
    assert(issecretvalue(get()))
    assert(issecretvalue(select(1, s)))
    assert(issecretvalue(({ pcall(id, s) })[2]))
end)

case("secrets: secure code storing a secret key makes the table secret and forbidden", function()
    local t = {}
    t[secretwrap("k")] = 1
    assert(issecrettable(t))
    assert(issecretvalue(t[secretwrap("k")]))
    local _, v = next(t)
    assert(issecretvalue(v))
end)

case("secrets: tainted code cannot access forbidden tables", function()
    local t = {}
    t[secretwrap("k")] = 1
    local ok, err = runtainted(function(tt)
        return tt.x
    end, t)
    assert(not ok and string.find(err, "attempted to index a forbidden table", 1, true))
    ok, err = runtainted(function(tt)
        for _ in pairs(tt) do
        end
    end, t)
    assert(not ok and string.find(err, "attempted to index a forbidden table", 1, true))
    local _, accessible = runtainted(canaccesstable, t)
    assert(accessible == false)
end)

case("secrets: debug.settablesecrecy flags tables", function()
    local t = { 1 }
    debug.settablesecrecy(t, true, false)
    assert(issecrettable(t) and issecretvalue(t[1]))
    debug.settablesecrecy(t, false, false)
    assert(not issecrettable(t) and not issecretvalue(t[1]))
end)

case("secrets: debug.secretunwrap requires secure execution", function()
    assert(secretunwrap == nil)
    local u = debug.secretunwrap(secretwrap(1))
    assert(u == 1 and not issecretvalue(u))
    local ok = runtainted(debug.secretunwrap, secretwrap(1))
    assert(not ok)
end)

case("secrets: scrub functions drop secrets", function()
    local a, b, c, d = scrubsecretvalues(secretwrap(1), 2, {}, nil)
    assert(a == nil and b == 2 and type(c) == "table" and d == nil)
    a, b, c = scrub(secretwrap(1), 2, {})
    assert(a == nil and b == 2 and c == nil)
end)

case("secrets: debug.setsecretargs configures C functions", function()
    local f = string.rep
    assert(debug.getsecretargs(f) == "default")
    debug.setsecretargs(f, "allowtainted")
    local ok, r = runtainted(f, secretwrap("a"), 2)
    assert(ok and issecretvalue(r))
    debug.setsecretargs(f, "allowtainted", "passthrough")
    ok, r = runtainted(f, secretwrap("a"), 2)
    assert(ok and not issecretvalue(r))
    debug.setsecretargs(f, "notallowed")
    assert(not pcall(f, secretwrap("a"), 2))
    debug.setsecretargs(f, "default")
end)
