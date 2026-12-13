package = "ashell-compat"
version = "0.2-1"
source = {
   url = "git+https://github.com/<tu-usuario>/shellrocks.git",
   tag = "v0.2.0",
}
description = {
   summary = "Emulaciones en Lua puro de socket, lfs, lsqlite3, cjson, crypto y mas para a-Shell",
   detailed = [[
Reemplazos escritos en Lua puro (usando curl, sqlite3 y comandos de a-Shell) de modulos que normalmente
son C: socket.http, ssl.https, lfs, lsqlite3, cjson, ltn12, mime, ademas de crypto, base64 y shell.
Incluye dkjson 2.5 de David Kolf (MIT), con su aviso de licencia intacto.
Instalar en un arbol limpio, o con --force si ya tienes estos archivos.]],
   homepage = "https://github.com/<tu-usuario>/shellrocks",
   license = "MIT",
}
dependencies = { "lua >= 5.3" }
build = {
   type = "builtin",
   modules = {
      base64 = "compat/base64.lua",
      crypto = "compat/crypto.lua",
      dkjson = "compat/dkjson.lua",
      lfs = "compat/lfs.lua",
      lsqlite3 = "compat/lsqlite3.lua",
      cjson = "compat/cjson.lua",
      ltn12 = "compat/ltn12.lua",
      mime = "compat/mime.lua",
      shell = "compat/shell.lua",
      socket = "compat/socket.lua",
      ["socket.http"] = "compat/socket/http.lua",
      ["socket.url"] = "compat/socket/url.lua",
      ["ssl.https"] = "compat/ssl/https.lua",
   },
}
