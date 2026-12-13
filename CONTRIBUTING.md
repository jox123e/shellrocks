# Contribuir

- Un solo archivo (`shellrocks.lua`), Lua 5.3/5.4, sin dependencias: solo `curl`, `tar`, `unzip`, `ls`, `mkdir`, `rm` (lo que trae a-Shell).
- Nada de `io.popen` con comandos que a-Shell no tenga; cita siempre las rutas con `q()`.
- Antes de un PR: `LUA=lua5.4 sh tests/offline/run.sh` debe pasar. Si agregas una función, agrega una prueba en `tests/offline/test.lua`.
- Si reportas un bug de a-Shell, incluye la salida de `lua shellrocks.lua doctor` y tu versión de iOS/a-Shell.
