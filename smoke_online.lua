-- mm.lua : pruebas de shellrocks en a-Shell
-- Uso (desde la carpeta usr):  lua mm.lua            -> instala y prueba
--                              lua mm.lua --clean    -> ademas desinstala todo al final
-- Los argumentos extra (ej. --server URL) se pasan a shellrocks.
package.path = "./?.lua;./?/init.lua;" .. package.path

local interp = (arg and arg[-1]) or "lua"
local extra, clean = {}, false
for _, a in ipairs(arg or {}) do
    if a == "--clean" then clean = true else extra[#extra + 1] = a end
end
local extra_s = #extra > 0 and (" " .. table.concat(extra, " ")) or ""

local function q(s) return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'" end
local tmp = (os.getenv("TMPDIR") or "."):gsub("/$", "") .. "/.mm_out_" .. os.time()

-- ejecuta shellrocks y devuelve (ok, salida)
local function rocks(cmd)
    local ok = os.execute(string.format("%s shellrocks.lua --no-color %s%s > %s 2>&1", interp, cmd, extra_s, q(tmp)))
    local f = io.open(tmp, "r")
    local out = f and f:read("*a") or ""
    if f then f:close() end
    os.remove(tmp)
    return (ok == true or ok == 0), out
end

local pass, fail = 0, 0
local function report(name, ok, detail)
    if ok then pass = pass + 1 else fail = fail + 1 end
    print(string.format("[%s] %s%s", ok and "OK  " or "FALLA", name, (not ok and detail) and ("\n       " .. tostring(detail):gsub("\n", "\n       ")) or ""))
end

-- {rock, modulo, funcion de prueba}
local INSTALL_TESTS = {
    { "inspect", "inspect", function(m) return m({ 1, 2 }):find("1") ~= nil end },
    { "serpent", "serpent", function(m) return m.line({ a = 1 }):find("a") ~= nil end },
    { "middleclass", "middleclass", function(m)
        local A = m("A"); function A:hi() return "hi" end
        return A:new():hi() == "hi" end },
    { "argparse", "argparse", function(m) return type(m("prog")) == "table" end },
    { "lustache", "lustache", function(m) return m:render("Hola {{x}}", { x = "mundo" }) == "Hola mundo" end },
    { "penlight", "pl.stringx", function(m) return m.strip("  a  ") == "a" end },
    { "luaunit", "luaunit", function(m) return type(m.run) == "function" end },
}

print("== shellrocks: pruebas ==")
local ok0, out0 = rocks("doctor")
report("doctor (curl/tar/unzip/red)", ok0 and not out0:find("%[!!%]"), out0)

for _, t in ipairs(INSTALL_TESTS) do
    local ok, out = rocks("install " .. t[1])
    if not ok then
        report("install " .. t[1], false, out)
    else
        local loaded, mod = pcall(require, t[2])
        if not loaded then
            report("require " .. t[2], false, mod)
        else
            local rok, res = pcall(t[3], mod)
            report(t[1] .. " (instala y funciona)", rok and res == true, res)
        end
    end
end

-- deben ser rechazados
local ok, out = rocks("install lpeg")
report("lpeg rechazado (lleva C)", not ok and out:find("codigo C", 1, true) ~= nil, out)
ok, out = rocks("install luamake")
report("luamake rechazado (solo bin/)", not ok, out)

-- list / show
ok, out = rocks("list")
report("list muestra inspect", ok and out:find("inspect") ~= nil, out)
ok, out = rocks("show inspect")
report("show inspect", ok and out:find("inspect") ~= nil, out)

if clean then
    for _, t in ipairs(INSTALL_TESTS) do rocks("remove " .. t[1] .. " --force") end
        print("(rocks de prueba desinstalados)")
end

print(string.format("\n== %d bien, %d fallas ==", pass, fail))
os.exit(fail == 0 and 0 or 1)
