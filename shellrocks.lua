#!/usr/bin/env lua
-- ============================================================================
-- shellrocks.lua  --  mini LuaRocks para a-Shell  (Lua 5.3 / 5.4)
--
-- Instala rocks de https://luarocks.org escritos en LUA PURO en la carpeta donde
-- vive este archivo (tu carpeta "usr"), usando solo comandos de a-Shell:
-- curl, tar, unzip, ls, mkdir, rm.
--
-- Los rocks con codigo C (luasocket real, lfs real, cjson real...) NO se pueden
-- cargar en a-Shell (el Lua de a-Shell es WebAssembly y no carga .so), asi que se
-- rechazan con un mensaje claro. Los modulos que ya emulas en usr (socket, lfs,
-- lsqlite3, cjson, dkjson, ssl.https...) se consideran "ya incluidos" y se saltan
-- al resolver dependencias.
--
-- Uso:   lua shellrocks.lua ayuda
-- ============================================================================

local VERSION = "0.2.0 (a-Shell)"
local LUAV = (_VERSION or "Lua 5.4"):match("%d+%.%d+") or "5.4"

-- ---------------------------------------------------------------------------
-- utilidades de shell / archivos
-- ---------------------------------------------------------------------------
local function q(s) return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'" end

local COLOR, VERBOSE = false, false

local function paint(code, text)
    if COLOR then return "\27[" .. code .. "m" .. text .. "\27[0m" end
    return text
end

local function vlog(cmd)
    if VERBOSE then io.stderr:write(paint("2", "  $ " .. cmd) .. "\n") end
end

local function sh(cmd)
    vlog(cmd)
    local ok = os.execute(cmd)
    return ok == true or ok == 0
end

local function capture(cmd)
    vlog(cmd)
    local p = io.popen(cmd, "r")
    if not p then return "" end
    local s = p:read("*a") or ""
    p:close()
    return s
end

local function say(...) print(...) end
local function warn(msg) io.stderr:write(paint("33", "AVISO") .. ": " .. msg .. "\n") end

local function dirname(p)
    local d = p:match("^(.*)/[^/]*$")
    if d == nil then return "." end
    if d == "" then return "/" end
    return d
end
local function basename(p) return p:match("([^/]*)$") end

local function exists(p)
    local f = io.open(p, "rb")
    if f then f:close() return true end
    return false
end

local function isdir(p)
    local f = io.open(p, "rb")
    if not f then return false end
    local _, err, code = f:read(1)
    f:close()
    if err and (tostring(err):lower():find("directory") or code == 21 or code == 31) then
        return true
    end
    return false
end

local function read_file(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function write_file(p, data)
    local f, err = io.open(p, "wb")
    if not f then return nil, err end
    f:write(data)
    f:close()
    return true
end

local function mkdirp(p) return sh("mkdir -p " .. q(p)) end
local function rm_rf(p) return sh("rm -rf " .. q(p)) end

local function listdir(p)
    local out = capture("ls -1A " .. q(p) .. " 2>/dev/null")
    local t = {}
    for line in out:gmatch("[^\r\n]+") do t[#t + 1] = line end
    table.sort(t)
    return t
end

local function copy_file(src, dst)
    local data = read_file(src)
    if not data then return nil, "no se pudo leer " .. src end
    mkdirp(dirname(dst))
    local ok, err = write_file(dst, data)
    if not ok then return nil, "no se pudo escribir " .. dst .. ": " .. tostring(err) end
    return true
end

local function abspath(p)
    if p:sub(1, 1) == "/" then return p end
    local cwd = capture("pwd"):gsub("%s+$", "")
    if p == "." or p == "" then return cwd end
    p = p:gsub("^%./", "")
    return cwd .. "/" .. p
end

math.randomseed(os.time() + math.floor(os.clock() * 1000))

-- ---------------------------------------------------------------------------
-- argumentos
-- ---------------------------------------------------------------------------
local args, opts = {}, {}
do
    local i = 1
    local argv = arg or {}
    while i <= #argv do
        local a = argv[i]
        if args[1] == "run" and #args >= 2 then
            args[#args + 1] = a
        elseif a == "-h" then
            opts.help = true
        elseif a:match("^%-%-") then
            local k, v = a:match("^%-%-([%w%-]+)=(.*)$")
            if k then
                opts[k] = v
            else
                k = a:sub(3)
                if k == "tree" or k == "server" then
                    i = i + 1
                    opts[k] = argv[i]
                else
                    opts[k] = true
                end
            end
        else
            args[#args + 1] = a
        end
        i = i + 1
    end
end

COLOR = not (opts["no-color"] or os.getenv("NO_COLOR"))
VERBOSE = opts.verbose and true or false

local script = debug.getinfo(1, "S").source
script = (script:sub(1, 1) == "@") and script:sub(2) or ((arg and arg[0]) or "shellrocks.lua")
local TREE = abspath(opts.tree or os.getenv("LUAROCKS_TREE") or dirname(script))
TREE = TREE:gsub("/+$", "")
if TREE == "" then TREE = "/" end
local SERVER = (opts.server or os.getenv("LUAROCKS_SERVER") or "https://luarocks.org"):gsub("/+$", "")

local function meta(sub) return TREE .. "/.luarocks/" .. sub end

-- ---------------------------------------------------------------------------
-- modulos que ya tienes emulados en usr (se consideran satisfechos)
-- ---------------------------------------------------------------------------
local PROVIDED = {
    lua = true, luasocket = true, luafilesystem = true, lfs = true,
    lsqlite3 = true, lsqlite3complete = true, ["lua-cjson"] = true,
    luasec = true, dkjson = true,
}
do
    local extra = read_file(meta("provided.txt"))
    if extra then
        for line in extra:gmatch("[^\r\n]+") do
            line = line:gsub("#.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
            if line ~= "" then PROVIDED[line:lower()] = true end
        end
    end
end

-- ---------------------------------------------------------------------------
-- descargas / extraccion
-- ---------------------------------------------------------------------------
local function download(url, dest)
    say("  descargando " .. url)
    mkdirp(dirname(dest))
    local quiet = (opts.verbose or opts.progress) and "" or " 2>/dev/null"
    local out = capture(string.format(
        "curl %s -L --retry 2 --connect-timeout 20 --max-time 300 -o %s -w '%%{http_code}' %s%s",
        opts.progress and "-#" or "-sS", q(dest), q(url), quiet))
    local code = tonumber(out:match("(%d%d%d)%s*$"))
    if code ~= 200 then
        os.remove(dest)
        return nil, "HTTP " .. tostring(code or "sin respuesta") .. " en " .. url
    end
    local f = io.open(dest, "rb")
    local size = f and f:seek("end") or 0
    if f then f:close() end
    if (size or 0) == 0 then
        os.remove(dest)
        return nil, "descarga vacia: " .. url
    end
    return true
end

local function mktmp()
    local base = (os.getenv("TMPDIR") or meta("tmp")):gsub("/+$", "")
    mkdirp(base)
    local d = string.format("%s/luarocks_%d_%d", base, os.time(), math.random(10000, 99999))
    mkdirp(d)
    return d
end

local function extract(archive, destdir)
    mkdirp(destdir)
    local lower = archive:lower()
    if lower:match("%.zip$") or lower:match("%.rock$") then
        if sh("unzip -q -o " .. q(archive) .. " -d " .. q(destdir)) then return true end
        return nil, "unzip fallo"
    end
    if sh("tar -xf " .. q(archive) .. " -C " .. q(destdir)) then return true end
    if sh("tar -xzf " .. q(archive) .. " -C " .. q(destdir)) then return true end
    return nil, "tar fallo"
end

-- carpeta raiz de las fuentes dentro de lo extraido
local function find_root(dir, srcdir)
    if srcdir and srcdir ~= "" and isdir(dir .. "/" .. srcdir) then
        return dir .. "/" .. srcdir
    end
    local entries = {}
    for _, e in ipairs(listdir(dir)) do
        if e ~= "pax_global_header" and e ~= "__MACOSX" and e ~= "._" .. e:sub(3) then
            entries[#entries + 1] = e
        end
    end
    if #entries == 1 and isdir(dir .. "/" .. entries[1]) then
        return dir .. "/" .. entries[1]
    end
    return dir
end

-- ---------------------------------------------------------------------------
-- versiones y restricciones
-- ---------------------------------------------------------------------------
local SPECIAL = { scm = true, dev = true, git = true, cvs = true, svn = true }

local function parse_ver(v)
    v = tostring(v)
    local ver, rev = v:match("^(.-)%-(%d+)$")
    if not ver then ver = v end
    local parts, special = {}, false
    for tok in ver:gmatch("[^%.]+") do
        if SPECIAL[tok:lower()] then special = true end
        parts[#parts + 1] = tonumber(tok:match("^%d+$")) or tok
    end
    return { parts = parts, rev = tonumber(rev) or 0, hasrev = rev ~= nil, special = special, raw = v }
end

local function cmp_ver(a, b, ignore_rev)
    if a.special ~= b.special then return a.special and 1 or -1 end
    local n = math.max(#a.parts, #b.parts)
    for i = 1, n do
        local x, y = a.parts[i] or 0, b.parts[i] or 0
        if x ~= y then
            if type(x) == "number" and type(y) == "number" then return x < y and -1 or 1 end
            x, y = tostring(x), tostring(y)
            if x ~= y then return x < y and -1 or 1 end
        end
    end
    if ignore_rev then return 0 end
    if a.rev ~= b.rev then return a.rev < b.rev and -1 or 1 end
    return 0
end

local function parse_dep(str)
    local name, rest = tostring(str):match("^%s*([^%s<>=~!]+)%s*(.-)%s*$")
    local cons = {}
    for part in (rest or ""):gmatch("[^,]+") do
        local op, v = part:match("^%s*([<>=~!]*)%s*(%S+)%s*$")
        if v then cons[#cons + 1] = { op = (op == "" and "==") or op, ver = parse_ver(v) } end
    end
    return name, cons
end

local function satisfies(ver, cons)
    for _, c in ipairs(cons) do
        local r = cmp_ver(ver, c.ver, not c.ver.hasrev)
        local op, ok = c.op, true
        if op == "==" or op == "=" then ok = (r == 0)
        elseif op == "~=" or op == "!=" then ok = (r ~= 0)
        elseif op == ">=" then ok = (r >= 0)
        elseif op == "<=" then ok = (r <= 0)
        elseif op == ">" then ok = (r > 0)
        elseif op == "<" then ok = (r < 0)
        elseif op == "~>" then
            ok = (r >= 0)
            if ok then
                local n = math.max(#c.ver.parts - 1, 1)
                for i = 1, n do
                    if tostring(ver.parts[i]) ~= tostring(c.ver.parts[i]) then ok = false break end
                end
            end
        end
        if not ok then return false end
    end
    return true
end

-- ---------------------------------------------------------------------------
-- indice (manifest) de luarocks.org
-- ---------------------------------------------------------------------------
local manifest_cache

-- indice ligero: una linea por rock "nombre<TAB>ver1 ver2 ..."
local function load_slim(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local repo = {}
    for line in f:lines() do
        local name, vs = line:match("^([^\t]+)\t(.*)$")
        if name then
            local t = {}
            for v in vs:gmatch("%S+") do t[v] = true end
            repo[name] = t
        end
    end
    f:close()
    if next(repo) == nil then return nil end
    return { repository = repo }
end

local function write_slim(path, repo)
    local names = {}
    for k in pairs(repo) do names[#names + 1] = k end
    table.sort(names)
    local out = {}
    for _, k in ipairs(names) do
        local vs = {}
        for v in pairs(repo[k]) do vs[#vs + 1] = v end
        table.sort(vs)
        out[#out + 1] = k .. "\t" .. table.concat(vs, " ")
    end
    write_file(path, table.concat(out, "\n") .. "\n")
end

local function get_manifest(force)
    if manifest_cache and not force then return manifest_cache end
    local cdir = meta("cache")
    mkdirp(cdir)
    local mpath = cdir .. "/manifest-" .. LUAV
    local slim = cdir .. "/index-" .. LUAV .. ".txt"
    local stamp = slim .. ".stamp"

    if not force and exists(slim) then
        local t = tonumber(read_file(stamp) or "")
        if t and os.time() - t < 86400 then
            local m = load_slim(slim)
            if m then manifest_cache = m return m end
        end
    end

    say("Descargando indice de LuaRocks (solo la primera vez al dia)...")
    local ok = false
    local zpath = mpath .. ".zip"
    if download(SERVER .. "/manifest-" .. LUAV .. ".zip", zpath) then
        os.remove(mpath)
        sh("unzip -q -o " .. q(zpath) .. " -d " .. q(cdir))
        os.remove(zpath)
        ok = exists(mpath)
    end
    if not ok then ok = download(SERVER .. "/manifest-" .. LUAV, mpath) end
    if not ok then
        local m = load_slim(slim)
        if m then
            warn("no pude actualizar el indice; uso el que ya estaba guardado")
            manifest_cache = m
            return m
        end
        return nil, "no pude descargar el indice de " .. SERVER
    end

    local text = read_file(mpath)
    local env = {}
    local fn, err = load(text or "", "manifest", "t", env)
    if not fn then return nil, "indice ilegible: " .. tostring(err) end
    local pok, perr = pcall(fn)
    if not pok or type(env.repository) ~= "table" then
        return nil, "indice invalido: " .. tostring(perr)
    end
    write_slim(slim, env.repository)
    write_file(stamp, tostring(os.time()))
    os.remove(mpath) -- el original pesa mucho; basta el indice ligero
    manifest_cache = { repository = env.repository }
    return manifest_cache
end

-- devuelve (nombre_real, lista de versiones) ignorando mayusculas
local function manifest_lookup(man, name)
    local repo = man.repository
    if repo[name] then return name, repo[name] end
    local l = name:lower()
    for k, v in pairs(repo) do
        if k:lower() == l then return k, v end
    end
    return nil
end

local function best_version(versions, cons)
    local best, best_pv, best_scm, best_scm_pv
    for v in pairs(versions) do
        local pv = parse_ver(v)
        if satisfies(pv, cons) then
            if pv.special then
                if not best_scm or cmp_ver(pv, best_scm_pv) > 0 then best_scm, best_scm_pv = v, pv end
            elseif not best or cmp_ver(pv, best_pv) > 0 then
                best, best_pv = v, pv
            end
        end
    end
    return best or best_scm
end

-- ---------------------------------------------------------------------------
-- base de datos de rocks instalados
-- ---------------------------------------------------------------------------
local function serialize(v, indent)
    indent = indent or ""
    local t = type(v)
    if t == "string" then return string.format("%q", v) end
    if t == "number" or t == "boolean" then return tostring(v) end
    if t == "table" then
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        local out = {}
        for _, k in ipairs(keys) do
            local key = (type(k) == "string") and ("[" .. string.format("%q", k) .. "]") or ("[" .. tostring(k) .. "]")
            out[#out + 1] = indent .. "  " .. key .. " = " .. serialize(v[k], indent .. "  ")
        end
        return "{\n" .. table.concat(out, ",\n") .. "\n" .. indent .. "}"
    end
    return "nil"
end

local function db_path(key) return meta("db/" .. key .. ".lua") end

local function db_get(name)
    local text = read_file(db_path(name:lower()))
    if not text then return nil end
    local fn = load(text, "db", "t", {})
    if not fn then return nil end
    local ok, r = pcall(fn)
    return ok and r or nil
end

local function db_put(name, rec)
    mkdirp(meta("db"))
    return write_file(db_path(name:lower()), "return " .. serialize(rec) .. "\n")
end

local function db_names()
    local names = {}
    for _, e in ipairs(listdir(meta("db"))) do
        local n = e:match("^(.*)%.lua$")
        if n then names[#names + 1] = n end
    end
    return names
end

-- archivos de usuario protegidos: ruta -> rock dueño
local function owned_files()
    local map = {}
    for _, n in ipairs(db_names()) do
        local rec = db_get(n)
        if rec and rec.files then
            for _, f in ipairs(rec.files) do map[f] = n end
        end
    end
    return map
end

-- ---------------------------------------------------------------------------
-- rockspec
-- ---------------------------------------------------------------------------
local SAFE_ENV = {
    string = string, table = table, math = math, ipairs = ipairs, pairs = pairs,
    tostring = tostring, tonumber = tonumber, type = type, select = select,
    os = { getenv = os.getenv, time = os.time, date = os.date },
}

local function parse_rockspec(text, label)
    local env = setmetatable({}, { __index = SAFE_ENV })
    local fn, err = load(text, label or "rockspec", "t", env)
    if not fn then return nil, "rockspec ilegible: " .. tostring(err) end
    local ok, perr = pcall(fn)
    if not ok then return nil, "rockspec invalido: " .. tostring(perr) end
    if not env.package or not env.version then return nil, "rockspec sin package/version" end
    return env
end

local function merge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then merge(dst[k], v) else dst[k] = v end
    end
end

-- Convierte la URL de un rockspec en algo descargable
local ARCHIVE_EXT = { "%.tar%.gz$", "%.tgz$", "%.tar%.bz2$", "%.tbz2?$", "%.tar%.xz$", "%.tar$", "%.zip$" }
local function archive_ext(url)
    local clean = url:gsub("[?#].*$", ""):lower()
    for _, pat in ipairs(ARCHIVE_EXT) do
        if clean:match(pat) then return true end
    end
    return false
end

local function source_urls(src)
    -- lista de {url=, kind="archive"|"git", ...} por probar
    local out = {}
    local url = tostring(src.url or "")
    local u = url:gsub("^git%+", ""):gsub("^gitrec%+", ""):gsub("^git://", "https://")
        :gsub("^gitrec://", "https://"):gsub("^ssh://git@", "https://")
    local is_git = url:match("^git") ~= nil or u:match("%.git$") ~= nil
    if archive_ext(u) and not is_git then
        out[#out + 1] = { url = u }
        return out
    end
    local host, path = u:match("^https?://([^/]+)/(.+)$")
    if host then
        path = path:gsub("%.git$", ""):gsub("/+$", "")
        local ref = src.tag or src.branch
        local repo = path:match("([^/]+)$") or path
        if host == "github.com" then
            out[#out + 1] = { url = string.format("https://github.com/%s/archive/%s.tar.gz", path, ref or "HEAD") }
            if ref and ref:match("^v%d") then
                out[#out + 1] = { url = string.format("https://github.com/%s/archive/%s.tar.gz", path, ref:sub(2)) }
            elseif ref and ref:match("^%d") then
                out[#out + 1] = { url = string.format("https://github.com/%s/archive/v%s.tar.gz", path, ref) }
            end
        elseif host == "gitlab.com" then
            out[#out + 1] = { url = string.format("https://gitlab.com/%s/-/archive/%s/%s-%s.tar.gz", path, ref or "HEAD", repo, ref or "HEAD") }
        elseif host == "codeberg.org" then
            out[#out + 1] = { url = string.format("https://codeberg.org/%s/archive/%s.tar.gz", path, ref or "HEAD") }
        elseif host == "bitbucket.org" then
            out[#out + 1] = { url = string.format("https://bitbucket.org/%s/get/%s.tar.gz", path, ref or "HEAD") }
        end
        out[#out + 1] = { git = "https://" .. host .. "/" .. path .. ".git", ref = ref }
    end
    return out
end

local function fetch_sources(rs, name, ver, work)
    local src = rs.source or {}
    local dldir = work .. "/dl"
    local xdir = work .. "/src"
    mkdirp(dldir)
    local errs = {}

    for _, cand in ipairs(source_urls(src)) do
        if cand.url then
            local fname = src.file or basename(cand.url:gsub("[?#].*$", ""))
            if fname == "" or not archive_ext(fname) then fname = "source.tar.gz" end
            local dest = dldir .. "/" .. fname
            local ok, err = download(cand.url, dest)
            if ok then
                local eok, eerr = extract(dest, xdir)
                if eok then return find_root(xdir, src.dir), "ok" end
                errs[#errs + 1] = eerr
                rm_rf(xdir)
            else
                errs[#errs + 1] = err
            end
        elseif cand.git then
            local has_git = capture("git --version 2>/dev/null"):match("git version")
            local cmd
            if has_git then
                cmd = "git clone --depth 1 " .. (cand.ref and ("--branch " .. q(cand.ref) .. " ") or "") .. q(cand.git) .. " " .. q(xdir)
            elseif capture("lg2 --version 2>/dev/null") ~= "" then
                cmd = "lg2 clone " .. q(cand.git) .. " " .. q(xdir)
            end
            if cmd then
                say("  clonando " .. cand.git)
                if sh(cmd) and isdir(xdir) then return find_root(xdir, src.dir), "ok" end
                errs[#errs + 1] = "git clone fallo"
            else
                errs[#errs + 1] = "no hay git en este equipo"
            end
        end
    end

    -- ultimo recurso: el .src.rock de luarocks.org
    local rock = dldir .. "/" .. name .. "-" .. ver .. ".src.rock"
    local ok = download(SERVER .. "/" .. name .. "-" .. ver .. ".src.rock", rock)
    if ok then
        rm_rf(xdir)
        local rdir = xdir .. "/_rock"
        if extract(rock, rdir) then
            for _, e in ipairs(listdir(rdir)) do
                if archive_ext(e) then extract(rdir .. "/" .. e, rdir .. "/_x_" .. e) end
            end
            return find_root(rdir, src.dir), "src.rock"
        end
    end
    return nil, table.concat(errs, "; ")
end

-- plan de archivos a instalar a partir del rockspec
local function plan_files(rs)
    local build = rs.build or {}
    local btype = build.type or "builtin"
    if type(build.platforms) == "table" then
        for _, p in ipairs({ "unix", "linux", "macosx", "bsd" }) do
            if type(build.platforms[p]) == "table" then merge(build, build.platforms[p]) end
        end
    end
    local files, cmods = {}, {}
    local skipped_bin = 0

    local function add_module(mod, spec)
        if type(spec) == "table" then cmods[#cmods + 1] = mod return end
        if type(spec) ~= "string" then return end
        local low = spec:lower()
        if low:match("%.c$") or low:match("%.cpp$") or low:match("%.cc$") or low:match("%.cxx$") or low:match("%.m$") then
            cmods[#cmods + 1] = mod
            return
        end
        files[#files + 1] = { src = spec, dest = (mod:gsub("%.", "/")) .. ".lua" }
    end

    if btype == "builtin" or btype == "module" then
        for mod, spec in pairs(build.modules or {}) do add_module(mod, spec) end
    elseif btype ~= "none" then
        local inst = build.install
        if not (type(inst) == "table" and type(inst.lua) == "table") then
            return nil, "tipo de build '" .. btype .. "' no soportado (necesita compilar o ejecutar comandos); si es Lua puro prueba --guess", "unsupported"
        end
    end

    local inst = build.install
    if type(inst) == "table" then
        if type(inst.lua) == "table" then
            for k, v in pairs(inst.lua) do
                if type(k) == "string" then
                    add_module(k, v)
                elseif type(v) == "string" then
                    files[#files + 1] = { src = v, dest = basename(v) }
                end
            end
        end
        if type(inst.bin) == "table" then
            for k, v in pairs(inst.bin) do
                if type(v) == "string" then
                    if opts.bin then
                        files[#files + 1] = { src = v, dest = "bin/" .. (type(k) == "string" and k or basename(v)) }
                    else
                        skipped_bin = skipped_bin + 1
                    end
                end
            end
        end
    end

    if #cmods > 0 then
        table.sort(cmods)
        return nil, "este rock necesita compilar codigo C (modulos: " .. table.concat(cmods, ", ") ..
            "). El Lua de a-Shell no puede cargar modulos C; hace falta un reemplazo en Lua puro"
    end
    if #files == 0 then
        if skipped_bin > 0 then
            return nil, "este rock solo trae scripts de linea de comandos (bin/); usa --bin para instalarlos y ejecutalos con: lua shellrocks.lua run <nombre>", "bin"
        end
        return nil, "el rock no declara archivos Lua que instalar (prueba --guess)", "empty"
    end
    table.sort(files, function(a, b) return a.dest < b.dest end)
    return files
end

-- ---------------------------------------------------------------------------
-- instalar
-- ---------------------------------------------------------------------------
local ensure_luapath

-- borra carpetas vacias desde la carpeta de `path` hacia arriba (sin salir del arbol)
local function prune_dirs(path)
    local d = dirname(path)
    while #d > #TREE and d:sub(1, #TREE) == TREE do
        if not sh("rmdir " .. q(d) .. " 2>/dev/null") then break end
        d = dirname(d)
    end
end


-- --guess: si el rockspec no sirve (build make/cmake/...), intenta instalar los .lua del repositorio
local SKIP_DIRS = { [".git"] = true, [".github"] = true, test = true, tests = true, spec = true, doc = true,
    docs = true, example = true, examples = true, samples = true, bench = true, benchmark = true, rockspecs = true }

local function walk(dir, rel, acc, depth)
    if depth > 6 then return end
    for _, e in ipairs(listdir(dir)) do
        local full = dir .. "/" .. e
        local r = rel == "" and e or (rel .. "/" .. e)
        if isdir(full) then
            if not SKIP_DIRS[e:lower()] then walk(full, r, acc, depth + 1) end
        else
            acc[#acc + 1] = r
        end
    end
end

local function guess_files(root, pkg)
    local all = {}
    walk(root, "", all, 0)
    local luas, hasC = {}, false
    for _, f in ipairs(all) do
        local low = f:lower()
        if low:match("%.c$") or low:match("%.cpp$") or low:match("%.cc$") then hasC = true end
        if low:match("%.lua$") then luas[#luas + 1] = f end
    end
    if hasC then return nil, "el repositorio contiene codigo C; no es Lua puro" end
    if #luas == 0 then return nil, "no encontre archivos .lua" end
    local base = ""
    for _, cand in ipairs({ "src", "lua" }) do
        for _, f in ipairs(luas) do
            if f:sub(1, #cand + 1) == cand .. "/" then base = cand .. "/" break end
        end
        if base ~= "" then break end
    end
    local files = {}
    local lname = pkg:lower()
    for _, f in ipairs(luas) do
        local rel
        if base ~= "" then
            if f:sub(1, #base) == base then rel = f:sub(#base + 1) end
        else
            local top, _ = f:match("^([^/]+)/")
            if not top then
                local b = f:lower()
                if not (b:match("^make") or b:match("^build") or b:match("^setup") or b:match("^install")
                    or b:match("^test") or b:match("^spec") or b:match("rockspec")) then rel = f end
            elseif top:lower() == lname or top:lower():gsub("^lua%-", "") == lname then
                rel = f
            end
        end
        if rel then files[#files + 1] = { src = f, dest = rel } end
    end
    if #files == 0 then return nil, "no pude adivinar que archivos instalar" end
    return files
end

local function install_rockspec(rs_text, name, ver, state, depth)
    local rs, err = parse_rockspec(rs_text, name .. "-" .. ver .. ".rockspec")
    if not rs then return nil, err end
    local key = tostring(rs.package):lower()
    local indent = string.rep("  ", depth)

    -- dependencias
    local deps = {}
    if not state.nodeps and type(rs.dependencies) == "table" then
        for _, d in ipairs(rs.dependencies) do
            local dname, dcons = parse_dep(d)
            if dname and dname:lower() ~= "lua" then deps[#deps + 1] = { name = dname, cons = dcons } end
        end
    end
    state.visiting[key] = true
    for _, d in ipairs(deps) do
        if state.visiting[d.name:lower()] then
            warn("dependencia circular ignorada: " .. d.name)
        else
            local ok, derr = state.install_named(d.name, d.cons, state, depth + 1)
            if not ok then
                state.visiting[key] = nil
                return nil, "dependencia '" .. d.name .. "' fallo: " .. tostring(derr)
            end
        end
    end

    local plan, perr, pkind = plan_files(rs)
    local guess_mode = false
    if not plan then
        if opts.guess and (pkind == "unsupported" or pkind == "empty") then
            guess_mode = true
        else
            state.visiting[key] = nil
            return nil, perr
        end
    end

    local work = mktmp()
    local root, how = fetch_sources(rs, name, ver, work)
    if not root then
        rm_rf(work)
        state.visiting[key] = nil
        return nil, "no pude obtener las fuentes: " .. tostring(how)
    end

    if guess_mode then
        local gplan, gerr = guess_files(root, rs.package)
        if not gplan then
            rm_rf(work)
            state.visiting[key] = nil
            return nil, "--guess: " .. tostring(gerr)
        end
        plan = gplan
        warn("instalacion ADIVINADA (--guess): " .. #plan .. " archivo(s) .lua de " .. rs.package .. "; revisa que funcione")
    end

    -- verificar que existen y detectar conflictos con archivos ajenos
    local owned = owned_files()
    local conflicts = {}
    for _, f in ipairs(plan) do
        if not exists(root .. "/" .. f.src) then
            rm_rf(work)
            state.visiting[key] = nil
            return nil, "falta '" .. f.src .. "' dentro del paquete descargado"
        end
        local dest = TREE .. "/" .. f.dest
        if exists(dest) and owned[f.dest] ~= key and not state.force then
            conflicts[#conflicts + 1] = f.dest
        end
    end
    if #conflicts > 0 then
        rm_rf(work)
        state.visiting[key] = nil
        return nil, "ya existen estos archivos que no son de este rock: " .. table.concat(conflicts, ", ") ..
            "  (usa --force para respaldarlos como .bak y reemplazarlos)"
    end

    local installed = {}
    for _, f in ipairs(plan) do
        local dest = TREE .. "/" .. f.dest
        if exists(dest) and owned[f.dest] ~= key then
            os.remove(dest .. ".bak")
            os.rename(dest, dest .. ".bak")
        end
        local ok, cerr = copy_file(root .. "/" .. f.src, dest)
        if not ok then
            rm_rf(work)
            state.visiting[key] = nil
            return nil, cerr
        end
        installed[#installed + 1] = f.dest
    end
    rm_rf(work)

    local depnames = {}
    for _, d in ipairs(deps) do depnames[#depnames + 1] = d.name:lower() end
    -- si se reinstala/actualiza, borrar archivos viejos que ya no existen
    local prev = db_get(key)
    if prev and prev.files then
        local keep = {}
        for _, f in ipairs(installed) do keep[f] = true end
        for _, f in ipairs(prev.files) do
            if not keep[f] then
                os.remove(TREE .. "/" .. f)
                prune_dirs(TREE .. "/" .. f)
            end
        end
    end
    db_put(key, {
        name = rs.package, version = ver, files = installed, deps = depnames,
        summary = type(rs.description) == "table" and rs.description.summary or nil,
        homepage = type(rs.description) == "table" and rs.description.homepage or nil,
        license = type(rs.description) == "table" and rs.description.license or nil,
        installed = os.time(),
    })
    write_file(meta("db/" .. key .. "-" .. ver .. ".rockspec"), rs_text)
    ensure_luapath()
    state.visiting[key] = nil
    say(indent .. paint("32", "OK") .. "  " .. rs.package .. " " .. ver .. "  (" .. #installed .. " archivo(s))")
    for _, f in ipairs(installed) do
        if f:match("^bin/") then
            say(indent .. "    ejecutar: lua shellrocks.lua run " .. f:match("bin/(.*)$"))
        end
    end
    return true
end

local function fetch_rockspec_text(name, ver)
    local cdir = meta("cache/rockspecs")
    local dest = cdir .. "/" .. name .. "-" .. ver .. ".rockspec"
    local ok, err = download(SERVER .. "/" .. name .. "-" .. ver .. ".rockspec", dest)
    if not ok then return nil, err end
    local text = read_file(dest)
    return text
end

local function install_named(name, cons, state, depth, explicit_ver)
    depth = depth or 0
    local indent = string.rep("  ", depth)
    local lname = name:lower()
    if PROVIDED[lname] then
        say(indent .. paint("32", "OK") .. "  " .. name .. " ya esta incluido (emulado en Lua puro en usr)")
        return true
    end
    local cur = db_get(lname)
    if cur and not state.force then
        if explicit_ver then
            if parse_ver(cur.version).raw == parse_ver(explicit_ver).raw then
                say(indent .. paint("32", "OK") .. "  " .. name .. " " .. cur.version .. " ya instalado")
                return true
            end
        elseif satisfies(parse_ver(cur.version), cons) then
            say(indent .. paint("32", "OK") .. "  " .. name .. " " .. cur.version .. " ya instalado")
            return true
        end
    end

    local ver = explicit_ver
    local real = name
    if not ver then
        local man, merr = get_manifest(state.refresh)
        if not man then return nil, merr end
        local rname, versions = manifest_lookup(man, name)
        if not rname then
            local sugg = {}
            for k in pairs(man.repository) do
                if k:lower():find(lname, 1, true) then sugg[#sugg + 1] = k end
            end
            table.sort(sugg)
            while #sugg > 8 do table.remove(sugg) end
            return nil, "no existe el rock '" .. name .. "' en " .. SERVER ..
                (#sugg > 0 and ("  (quizas: " .. table.concat(sugg, ", ") .. ")") or "")
        end
        real = rname
        ver = best_version(versions, cons)
        if not ver then return nil, "no hay version de '" .. name .. "' que cumpla las restricciones" end
    end
    say(indent .. "-> " .. real .. " " .. ver)
    local text, err = fetch_rockspec_text(real, ver)
    if not text then return nil, err end
    return install_rockspec(text, real, ver, state, depth)
end

local function new_state()
    local st = {
        force = opts.force and true or false,
        nodeps = opts["no-deps"] and true or false,
        refresh = opts.refresh and true or false,
        visiting = {},
    }
    st.install_named = function(n, c, s, d) return install_named(n, c, s, d) end
    return st
end

-- ---------------------------------------------------------------------------
-- luapath.lua: ayuda para que cualquier script encuentre los modulos
-- ---------------------------------------------------------------------------
ensure_luapath = function()
    local p = TREE .. "/luapath.lua"
    if exists(p) then return end
    write_file(p, [[
-- luapath.lua: anade esta carpeta a package.path
--   dofile("/ruta/a/usr/luapath.lua")   -- o:  require("luapath") si ya esta en el path
local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. dir .. "/?/init.lua;" .. package.path
return dir
]])
end

-- ---------------------------------------------------------------------------
-- comandos
-- ---------------------------------------------------------------------------
local commands = {}

function commands.install()
    local target = args[2]
    if not target then return nil, "uso: install <rock> [version]   |   install archivo.rockspec" end
    local state = new_state()

    -- rockspec local o por URL
    if target:match("%.rockspec$") then
        local text
        if target:match("^https?://") then
            local tmp = mktmp()
            local ok, err = download(target, tmp .. "/x.rockspec")
            if not ok then rm_rf(tmp) return nil, err end
            text = read_file(tmp .. "/x.rockspec")
            rm_rf(tmp)
        else
            text = read_file(abspath(target))
            if not text then return nil, "no encuentro " .. target end
        end
        local rs, err = parse_rockspec(text)
        if not rs then return nil, err end
        say("-> " .. rs.package .. " " .. rs.version .. " (rockspec local)")
        return install_rockspec(text, rs.package, rs.version, state, 0)
    end

    local name, ver = target, args[3]
    local n, v = target:match("^(.-)[@=](.+)$")
    if n then name, ver = n, v end
    return install_named(name, {}, state, 0, ver)
end
commands.build = commands.install

function commands.run()
    local name = args[2]
    if not name then return nil, "uso: run <script> [argumentos]   (scripts instalados con --bin)" end
    local path = TREE .. "/bin/" .. name
    if not exists(path) then
        return nil, "no existe bin/" .. name .. " (instalalo con: install <rock> --bin)"
    end
    local interp = (arg and arg[-1]) or "lua"
    local parts = { q(interp), "-e",
        q('package.path = "' .. TREE .. '/?.lua;' .. TREE .. '/?/init.lua;" .. package.path'), q(path) }
    for i = 3, #args do parts[#parts + 1] = q(args[i]) end
    return sh(table.concat(parts, " ")) or nil, "el script termino con error"
end

function commands.remove()
    local name = args[2]
    if not name then return nil, "uso: remove <rock>" end
    local key = name:lower()
    local rec = db_get(key)
    if not rec then return nil, "'" .. name .. "' no esta instalado" end
    if not opts.force then
        local users = {}
        for _, n in ipairs(db_names()) do
            local r = db_get(n)
            if r and r.deps then
                for _, d in ipairs(r.deps) do
                    if d == key then users[#users + 1] = n end
                end
            end
        end
        if #users > 0 then
            return nil, "lo necesitan: " .. table.concat(users, ", ") .. "  (usa --force para borrar igual)"
        end
    end
    for _, f in ipairs(rec.files or {}) do
        local path = TREE .. "/" .. f
        os.remove(path)
        if exists(path .. ".bak") then os.rename(path .. ".bak", path) end
        prune_dirs(path)
    end
    os.remove(db_path(key))
    os.remove(meta("db/" .. key .. "-" .. tostring(rec.version) .. ".rockspec"))
    say("Borrado " .. rec.name .. " " .. rec.version)
    return true
end
commands.uninstall = commands.remove

function commands.list()
    local names = db_names()
    say("Arbol: " .. TREE)
    say("")
    say("Instalados con luarocks:")
    if #names == 0 then say("  (ninguno)") end
    for _, n in ipairs(names) do
        local r = db_get(n)
        if r then say(string.format("  %-24s %-12s %d archivo(s)", r.name, r.version, #(r.files or {}))) end
    end
    local prov = {}
    for k in pairs(PROVIDED) do if k ~= "lua" then prov[#prov + 1] = k end end
    table.sort(prov)
    say("")
    say("Incluidos (emulados en Lua puro, no se instalan): " .. table.concat(prov, ", "))
    return true
end

function commands.search()
    local term = args[2]
    if not term then return nil, "uso: search <texto>" end
    local man, err = get_manifest(opts.refresh)
    if not man then return nil, err end
    local l = term:lower()
    local hits = {}
    for k, versions in pairs(man.repository) do
        if k:lower():find(l, 1, true) then hits[#hits + 1] = { k, versions } end
    end
    table.sort(hits, function(a, b) return a[1] < b[1] end)
    local limit = opts.all and #hits or 40
    for i = 1, math.min(#hits, limit) do
        local k, versions = hits[i][1], hits[i][2]
        local bv = best_version(versions, {}) or "?"
        local mark = db_get(k:lower()) and "  [instalado]" or (PROVIDED[k:lower()] and "  [incluido]" or "")
        say(string.format("%-30s %s%s", k, bv, mark))
    end
    if #hits == 0 then say("Sin resultados.") end
    if #hits > limit then say("... " .. (#hits - limit) .. " mas (usa --all)") end
    say("")
    say("Ojo: muchos rocks usan C y no se pueden instalar en a-Shell; luarocks te avisara al intentarlo.")
    return true
end

function commands.show()
    local name = args[2]
    if not name then return nil, "uso: show <rock>" end
    local rec = db_get(name:lower())
    if rec then
        say(rec.name .. " " .. rec.version .. (rec.summary and ("  -  " .. rec.summary) or ""))
        if rec.homepage then say("  web:      " .. rec.homepage) end
        if rec.license then say("  licencia: " .. rec.license) end
        if rec.deps and #rec.deps > 0 then say("  depende:  " .. table.concat(rec.deps, ", ")) end
        say("  archivos:")
        for _, f in ipairs(rec.files or {}) do say("    " .. f) end
        return true
    end
    if PROVIDED[name:lower()] then
        say(name .. ": incluido (emulado en Lua puro en tu carpeta usr)")
        return true
    end
    local man, err = get_manifest(opts.refresh)
    if not man then return nil, err end
    local rname, versions = manifest_lookup(man, name)
    if not rname then return nil, "no existe '" .. name .. "'" end
    local vs = {}
    for v in pairs(versions) do vs[#vs + 1] = v end
    table.sort(vs, function(a, b) return cmp_ver(parse_ver(a), parse_ver(b)) > 0 end)
    local bv = best_version(versions, {})
    local text = fetch_rockspec_text(rname, bv)
    local rs = text and parse_rockspec(text)
    say(rname .. " " .. bv .. "  (versiones: " .. table.concat(vs, ", ") .. ")")
    if rs and type(rs.description) == "table" then
        if rs.description.summary then say("  " .. rs.description.summary) end
        if rs.description.homepage then say("  web:      " .. rs.description.homepage) end
        if rs.description.license then say("  licencia: " .. rs.description.license) end
        local plan, perr = plan_files(rs)
        say("  en a-Shell: " .. (plan and "instalable (Lua puro)" or ("NO instalable - " .. perr)))
    end
    return true
end
commands.info = commands.show

function commands.path()
    ensure_luapath()
    say("Pon esto al inicio de tu script (o usa dofile del helper):")
    say("")
    say('  package.path = "' .. TREE .. '/?.lua;' .. TREE .. '/?/init.lua;" .. package.path')
    say("")
    say('  -- o bien:  dofile("' .. TREE .. '/luapath.lua")')
    say("")
    say("Si tu script esta en la misma carpeta que los modulos y lo ejecutas desde ahi, no hace falta nada.")
    return true
end

function commands.refresh()
    local man, err = get_manifest(true)
    if not man then return nil, err end
    local n = 0
    for _ in pairs(man.repository) do n = n + 1 end
    say("Indice actualizado: " .. n .. " rocks.")
    return true
end
commands.update = commands.refresh

function commands.doctor()
    local function check(label, ok, extra)
        say(string.format("  [%s] %s%s", paint(ok and "32" or "31", ok and "ok" or "!!"), label, extra and ("  " .. extra) or ""))
    end
    say("shellrocks.lua " .. VERSION)
    check("Lua " .. LUAV, true)
    check("curl", capture("curl --version 2>/dev/null"):match("curl") ~= nil)
    check("tar", sh("tar --version >/dev/null 2>&1") or sh("tar --help >/dev/null 2>&1"))
    check("unzip", sh("unzip -v >/dev/null 2>&1") or sh("unzip >/dev/null 2>&1"))
    check("ls -1A", #listdir(TREE) > 0, TREE)
    mkdirp(meta("tmp"))
    local probe = meta("tmp/probe")
    local w = write_file(probe, "x")
    check("escritura en el arbol", w and true or false)
    os.remove(probe)
    local code = capture("curl -sSL --max-time 20 -o /dev/null -w '%{http_code}' " .. q(SERVER .. "/manifest-" .. LUAV) .. " 2>/dev/null"):match("(%d%d%d)")
    check("red -> " .. SERVER, code == "200", "HTTP " .. tostring(code))
    local d = isdir(TREE)
    check("deteccion de carpetas", d)
    return true
end

local HELP = [[
shellrocks ]] .. VERSION .. [[  -  shellrocks - mini LuaRocks para a-Shell (solo rocks en Lua puro)

Uso:  lua shellrocks.lua <comando> [argumentos] [opciones]

Comandos:
  install <rock> [version]    instala un rock (y sus dependencias) desde luarocks.org
  install <x.rockspec>        instala desde un rockspec local o una URL
  remove <rock>               desinstala
  list                        rocks instalados y modulos ya incluidos
  search <texto>              busca en luarocks.org
  show <rock>                 detalles (indica si se puede instalar en a-Shell)
  run <script> [args]         ejecuta un script instalado con --bin (arma package.path solo)
  path                        como poner los modulos en package.path
  refresh                     vuelve a bajar el indice
  doctor                      revisa curl/tar/unzip/red

Opciones:
  --tree DIR      carpeta de instalacion (por defecto: donde esta este archivo)
  --server URL    servidor (por defecto https://luarocks.org)
  --force         reemplaza archivos existentes (deja respaldo .bak) / borra aunque dependan
  --no-deps       no instala dependencias
  --bin           tambien copia los scripts de linea de comandos (bin/); por defecto se omiten
  --guess         si el rockspec no sirve (make/cmake...), intenta instalar los .lua del repositorio
  --verbose       muestra los comandos que ejecuta y los errores de curl
  --progress      barra de progreso de curl
  --no-color      sin colores (tambien respeta NO_COLOR)

Ejemplos:
  lua shellrocks.lua install inspect
  lua shellrocks.lua install penlight
  lua shellrocks.lua search json
]]

local cmd = args[1]
if not cmd or opts.help or cmd == "help" or cmd == "ayuda" then
    io.write(HELP)
    os.exit(0)
end
if cmd == "version" or opts.version then
    say("shellrocks.lua " .. VERSION)
    os.exit(0)
end

local handler = commands[cmd]
if not handler then
    io.stderr:write("Comando desconocido: " .. cmd .. "\n\n" .. HELP)
    os.exit(1)
end

mkdirp(meta("db"))
local t0 = os.time()
local ok, err = handler()
if ok and (cmd == "install" or cmd == "build") then say("Listo en " .. (os.time() - t0) .. " s.") end
if not ok then
    io.stderr:write(paint("31", "Error") .. ": " .. tostring(err) .. "\n")
    os.exit(1)
end
os.exit(0)
