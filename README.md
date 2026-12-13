# shellrocks

**Un mini LuaRocks para [a-Shell](https://holzschu.github.io/a-Shell_iOS/) (iOS).** *Shell + rocks.*
Instala librerías **en Lua puro** desde [luarocks.org](https://luarocks.org) con un solo archivo.

> *English:* a single-file, LuaRocks-compatible package installer for a-Shell on iOS. Installs pure-Lua rocks from luarocks.org using only `curl`, `tar` and `unzip`. See [English summary](#english).

## Por qué existe

El Lua de a-Shell corre en WebAssembly: **no puede cargar módulos en C** ni compilar. El LuaRocks oficial
asume `lfs`, un compilador y rutas de sistema, así que no sirve ahí. shellrocks hace solo lo que sí es posible:
descargar rocks de Lua puro y copiar sus módulos a una carpeta de tu `~/Documents`.

## Instalación

```sh
cd ~/Documents/usr            # o la carpeta que quieras como árbol de módulos
curl -L -o shellrocks.lua https://raw.githubusercontent.com/<tu-usuario>/shellrocks/main/shellrocks.lua
lua shellrocks.lua doctor     # revisa curl, tar, unzip, escritura y red
```

Atajo opcional: `alias shellrocks='lua ~/Documents/usr/shellrocks.lua'`

## Uso

```sh
lua shellrocks.lua search json
lua shellrocks.lua show penlight       # ¿es instalable en a-Shell?
lua shellrocks.lua install inspect
lua shellrocks.lua install penlight 1.13.1-1
lua shellrocks.lua install ./algo.rockspec
lua shellrocks.lua list
lua shellrocks.lua remove inspect
lua shellrocks.lua path                # cómo poner la carpeta en package.path
```

```sh
lua shellrocks.lua install algo --bin  # copia también los scripts de línea de comandos (bin/)
lua shellrocks.lua run algo arg1 --x   # ejecuta bin/algo con el package.path ya armado
lua shellrocks.lua install algo --guess  # si el rockspec usa make/cmake pero el repo es Lua puro
```

Opciones: `--tree DIR`, `--server URL`, `--force`, `--no-deps`, `--bin`, `--guess`, `--refresh`,
`--verbose` (muestra comandos y errores de curl, útil para depurar iOS), `--progress`, `--no-color` (o `NO_COLOR`).

### Tus módulos de a-Shell como rock

La carpeta `compat/` trae emulaciones en Lua puro de `socket.http`, `ssl.https`, `lfs`, `lsqlite3`, `cjson`,
`ltn12`, `mime`, `crypto`, `base64` y `shell`. Se instalan con un solo comando (en un árbol limpio, o con `--force`
si ya tienes esos archivos):

```sh
lua shellrocks.lua install https://raw.githubusercontent.com/<tu-usuario>/shellrocks/main/rocks/ashell-compat-0.2-1.rockspec
```

Incluye `dkjson` 2.5 de David Kolf (MIT), con su aviso de licencia intacto.

Los módulos se instalan en la carpeta donde está `shellrocks.lua` (o `--tree`), así que
`require("inspect")` funciona desde scripts en esa carpeta. Desde otro lado:
`dofile("<carpeta>/luapath.lua")`.

## Qué hace y qué no

| Hace | No hace |
|---|---|
| Resuelve versiones y dependencias (`>=`, `~>`, …) | Compilar C (rechaza esos rocks con un mensaje claro) |
| Descarga tarballs/zip, incl. GitHub/GitLab/Codeberg | Cargar `.so`/`.dll` |
| Nunca pisa archivos tuyos sin `--force` (deja `.bak` y lo restaura al desinstalar) | Instalar scripts `bin/` salvo con `--bin` (y se ejecutan con `run`) |
| Se niega a desinstalar lo que otro rock necesita | Árboles múltiples, firmas, `luarocks make/pack/upload` |
| Marca como "incluidos" módulos que emulas en Lua puro (`luasocket`, `lfs`, `lsqlite3`, `lua-cjson`, `luasec`, `dkjson`) | |

Para declarar más módulos como ya disponibles, ponlos (uno por línea) en `.luarocks/provided.txt`.

## Estado

Alfa. Probado con Lua 5.4 contra un servidor luarocks falso (`tests/offline`, 37 pruebas). **Se necesitan reportes de uso real en a-Shell.**

## Desarrollo

```sh
LUA=lua5.4 sh tests/offline/run.sh        # sin internet; necesita python3, curl, tar
lua tests/smoke_online.lua --clean        # contra luarocks.org (desde la carpeta del árbol)
```

Ver [CONTRIBUTING.md](CONTRIBUTING.md) y [CHANGELOG.md](CHANGELOG.md).

## English

shellrocks is a single-file package installer for a-Shell's WebAssembly Lua. It fetches the rockspec from
luarocks.org, resolves dependencies, downloads the sources and copies the pure-Lua modules into a tree.
Rocks that need a C compiler are rejected. Usage is the same as shown above (`lua shellrocks.lua install <rock>`).
Status: alpha; real-device reports welcome.

## Licencia

MIT, ver [LICENSE](LICENSE).

En palabras simples: cualquiera puede usar, copiar, modificar y redistribuir shellrocks, incluso en proyectos
comerciales, solo conservando el aviso de licencia. El software se entrega "tal cual", sin garantía, y los autores
no se hacen responsables de daños o problemas derivados de su uso. (Resumen informativo; el texto válido es el de `LICENSE`.)
