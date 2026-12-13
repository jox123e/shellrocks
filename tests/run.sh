#!/bin/sh
# Pruebas sin internet: levanta un "luarocks.org" falso en localhost y prueba shellrocks contra el.
# Uso: LUA=lua5.4 sh tests/offline/run.sh
set -e
LUA="${LUA:-lua}"
PORT="${PORT:-8765}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
W="$(mktemp -d)"
trap 'kill $SRV 2>/dev/null; rm -rf "$W"' EXIT

F="$W/fake"; mkdir -p "$F/src/purelib-2.0/src/purelib" "$F/src/purelib-1.0" "$F/src/deplib-0.5" "$F/src/ccmod-1"
echo 'local d=require("deplib") return {hello=function() return "purelib2+"..d.name end}' > "$F/src/purelib-2.0/src/purelib/init.lua"
echo 'return {util=true}' > "$F/src/purelib-2.0/src/purelib/util.lua"
echo 'return {name="deplib"}' > "$F/src/deplib-0.5/deplib.lua"
echo 'print("tool", select("#", ...), table.concat({...}, ","), require("deplib").name)' > "$F/src/deplib-0.5/tool.lua"
echo 'return 1' > "$F/src/purelib-1.0/purelib.lua"
echo 'int x;' > "$F/src/ccmod-1/a.c"
mkdir -p "$F/src/makeish-1/src/makeish" "$F/src/makeish-1/tests" "$F/src/makec-1/src"
echo 'return "makeish"' > "$F/src/makeish-1/src/makeish.lua"
echo 'return "extra"' > "$F/src/makeish-1/src/makeish/extra.lua"
echo 'all:' > "$F/src/makeish-1/Makefile"
echo 'error("no deberia instalarse")' > "$F/src/makeish-1/tests/t.lua"
echo 'int y;' > "$F/src/makec-1/src/y.c"
echo 'return 1' > "$F/src/makec-1/src/makec.lua"
mkdir -p "$F/src/shellrocks-test"; cp -r "$ROOT/compat" "$F/src/shellrocks-test/compat"
(cd "$F/src" && tar czf ../purelib-2.0.tar.gz purelib-2.0 && tar czf ../purelib-1.0.tar.gz purelib-1.0 \
  && tar czf ../ccmod-1.tar.gz ccmod-1 && tar czf ../deplib-0.5.tar.gz deplib-0.5 \
  && tar czf ../makeish-1.tar.gz makeish-1 && tar czf ../makec-1.tar.gz makec-1 && tar czf ../compat.tar.gz shellrocks-test)
U="http://127.0.0.1:$PORT"
cat > "$F/purelib-2.0-1.rockspec" <<R
package = "purelib"
version = "2.0-1"
source = { url = "$U/purelib-2.0.tar.gz", dir = "purelib-2.0" }
description = { summary = "lib pura", license = "MIT" }
dependencies = { "lua >= 5.1, < 5.6", "deplib >= 0.4", "luasocket" }
build = { type = "builtin", modules = { purelib = "src/purelib/init.lua", ["purelib.util"] = "src/purelib/util.lua" } }
R
cat > "$F/purelib-1.0-1.rockspec" <<R
package = "purelib"
version = "1.0-1"
source = { url = "$U/purelib-1.0.tar.gz" }
build = { type = "builtin", modules = { purelib = "purelib.lua" } }
R
cat > "$F/deplib-0.5-1.rockspec" <<R
package = "deplib"
version = "0.5-1"
source = { url = "$U/deplib-0.5.tar.gz" }
build = { type = "none", install = { lua = { deplib = "deplib.lua" }, bin = { tool = "tool.lua" } } }
R
cat > "$F/ccmod-1-1.rockspec" <<R
package = "ccmod"
version = "1-1"
source = { url = "$U/ccmod-1.tar.gz" }
build = { type = "builtin", modules = { ccmod = { sources = {"a.c"} } } }
R
cat > "$F/onlybin-1-1.rockspec" <<R
package = "onlybin"
version = "1-1"
source = { url = "$U/deplib-0.5.tar.gz" }
build = { type = "none", install = { bin = { x = "tool.lua" } } }
R
cat > "$F/clash-1-1.rockspec" <<R
package = "clash"
version = "1-1"
source = { url = "$U/deplib-0.5.tar.gz" }
build = { type = "builtin", modules = { mylib = "deplib.lua" } }
R
cat > "$F/makeish-1-1.rockspec" <<R
package = "makeish"
version = "1-1"
source = { url = "$U/makeish-1.tar.gz" }
build = { type = "make" }
R
cat > "$F/makec-1-1.rockspec" <<R
package = "makec"
version = "1-1"
source = { url = "$U/makec-1.tar.gz" }
build = { type = "cmake" }
R
sed -e "s#git+https://github.com/<tu-usuario>/shellrocks.git#$U/compat.tar.gz#" -e '/tag = /d' -e 's#^source = {#source = { dir = "shellrocks-test",#' "$ROOT/rocks/ashell-compat-0.2-1.rockspec" > "$F/ashell-compat-0.2-1.rockspec"
cat > "$F/manifest-$($LUA -e 'io.write((_VERSION:match("%d+%.%d+")))')" <<R
repository = {
  purelib = { ["1.0-1"] = {{arch="rockspec"}}, ["2.0-1"] = {{arch="rockspec"}} },
  deplib = { ["0.5-1"] = {{arch="rockspec"}} },
  ccmod = { ["1-1"] = {{arch="rockspec"}} },
  onlybin = { ["1-1"] = {{arch="rockspec"}} },
  clash = { ["1-1"] = {{arch="rockspec"}} },
  makeish = { ["1-1"] = {{arch="rockspec"}} },
  makec = { ["1-1"] = {{arch="rockspec"}} },
  ["ashell-compat"] = { ["0.2-1"] = {{arch="rockspec"}} },
}
R
(cd "$F" && python3 -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1) &
SRV=$!
sleep 1
cp "$ROOT/shellrocks.lua" "$W/"
cd "$W"
SHELLROCKS="$ROOT/shellrocks.lua" SERVER="$U" FAKE="$F" "$LUA" "$HERE/test.lua"
