-- Se ejecuta desde run.sh. Arbol de prueba = carpeta actual (temporal).
local interp = arg[-1] or "lua"
local SH, SV, FAKE = os.getenv("SHELLROCKS"), os.getenv("SERVER"), os.getenv("FAKE")
local TREE = io.popen("pwd"):read("*l")
package.path = TREE .. "/?.lua;" .. TREE .. "/?/init.lua;" .. package.path

local function run(cmd)
    local f = io.popen(string.format("%s %s --no-color --tree %s --server %s %s 2>&1; echo EXIT=$?", interp, SH, TREE, SV, cmd))
    local out = f:read("*a"); f:close()
    local code = tonumber(out:match("EXIT=(%d+)%s*$"))
    return code == 0, out
end
local function exists(p) local f = io.open(p) if f then f:close() return true end return false end
local function fresh_require(m) package.loaded[m] = nil return require(m) end

local pass, fail = 0, 0
local function check(name, cond, detail)
    if cond then pass = pass + 1 print("ok   " .. name)
    else fail = fail + 1 print("FAIL " .. name .. (detail and ("\n" .. detail) or "")) end
end

-- 1) instalar con dependencias; luasocket (incluido) se salta
local ok, out = run("install purelib")
check("install purelib", ok, out)
check("instala la dependencia deplib", exists(TREE .. "/deplib.lua"))
check("luasocket se considera incluido", out:find("ya esta incluido", 1, true) ~= nil)
check("require funciona", fresh_require("purelib").hello() == "purelib2+deplib")
check("modulo anidado purelib.util", fresh_require("purelib.util").util == true)
check("bin/ no se instala por defecto", not exists(TREE .. "/bin/tool"))

-- 2) ya instalado
ok, out = run("install purelib")
check("segunda vez: ya instalado", ok and out:find("ya instalado", 1, true) ~= nil, out)

-- 3) remove con dependientes
ok, out = run("remove deplib")
check("remove deplib se niega (lo usa purelib)", not ok and out:find("purelib", 1, true) ~= nil, out)

-- 4) bajar de version limpia carpetas
ok, out = run("install purelib 1.0-1")
check("downgrade a 1.0-1", ok, out)
check("downgrade borra la carpeta purelib/", not exists(TREE .. "/purelib/util.lua"))
check("downgrade deja purelib.lua", exists(TREE .. "/purelib.lua"))

-- 5) rechazos
ok, out = run("install ccmod")
check("rock con C rechazado", not ok and out:find("codigo C", 1, true) ~= nil, out)
ok, out = run("install onlybin")
check("rock solo-bin rechazado", not ok and out:find("--bin", 1, true) ~= nil, out)
ok, out = run("install deplib --bin --force")
check("--bin instala scripts", ok and exists(TREE .. "/bin/tool"), out)
ok, out = run("install nopeexiste")
check("rock inexistente da error", not ok, out)

-- 6) conflicto con archivo ajeno + --force + restaurar al desinstalar
local f = io.open(TREE .. "/mylib.lua", "w"); f:write("-- mio"); f:close()
ok, out = run("install clash")
check("conflicto con archivo propio se detiene", not ok and out:find("--force", 1, true) ~= nil, out)
ok, out = run("install clash --force")
check("--force respalda como .bak", ok and exists(TREE .. "/mylib.lua.bak"), out)
ok, out = run("remove clash")
local h = io.open(TREE .. "/mylib.lua"); local c = h and h:read("*a"); if h then h:close() end
check("remove restaura el archivo original", ok and c == "-- mio", out)

-- 7) remove / list / search / rockspec local
ok, out = run("remove purelib")
check("remove purelib", ok and not exists(TREE .. "/purelib.lua"), out)
ok, out = run("remove deplib")
check("remove deplib (ya sin dependientes)", ok, out)
ok, out = run("list")
check("list", ok and out:find("Instalados", 1, true) ~= nil, out)
ok, out = run("search lib")
check("search encuentra purelib", ok and out:find("purelib", 1, true) ~= nil, out)
ok, out = run("install " .. FAKE .. "/deplib-0.5-1.rockspec")
check("install desde rockspec local", ok and exists(TREE .. "/deplib.lua"), out)

-- 8) --bin + run
ok, out = run("install deplib --bin --force")
check("install --bin", ok and exists(TREE .. "/bin/tool"), out)
ok, out = run("run tool uno --flag")
check("run pasa argumentos y package.path", ok and out:find("tool\t2\tuno,%-%-flag\tdeplib") ~= nil, out)
ok, out = run("run noexiste")
check("run de script inexistente da error", not ok, out)

-- 9) --guess
ok, out = run("install makeish")
check("build make sin --guess se rechaza y sugiere --guess", not ok and out:find("--guess", 1, true) ~= nil, out)
ok, out = run("install makeish --guess")
check("--guess instala los .lua", ok and exists(TREE .. "/makeish.lua") and exists(TREE .. "/makeish/extra.lua"), out)
check("--guess ignora tests/", not exists(TREE .. "/tests/t.lua") and not exists(TREE .. "/t.lua"))
ok, out = run("install makec --guess")
check("--guess rechaza repos con C", not ok and out:find("C", 1, true) ~= nil, out)

-- 10) indice ligero en cache
ok, out = run("search lib")
check("search usa el indice en cache (sin descargar)", ok and not out:find("Descargando indice", 1, true), out)
check("indice ligero guardado", exists(TREE .. "/.luarocks/cache/index-" .. _VERSION:match("%d+%.%d+") .. ".txt"))
check("el manifest pesado se borra", not exists(TREE .. "/.luarocks/cache/manifest-" .. _VERSION:match("%d+%.%d+")))

-- 11) modulos de a-Shell como rock
ok, out = run("install ashell-compat --force")
check("install ashell-compat", ok, out)
check("cjson sobre dkjson funciona", fresh_require("cjson").encode({ 1, 2 }) == "[1,2]")
check("socket.url instalado", fresh_require("socket.url") ~= nil)
check("ssl.https instalado", exists(TREE .. "/ssl/https.lua"))

print(string.format("\n%d ok, %d fallas", pass, fail))
os.exit(fail == 0 and 0 or 1)
