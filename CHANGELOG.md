# Changelog

## 0.2.0 (sin publicar)
- `run <script>`: ejecuta scripts `bin/` con `package.path` armado (los argumentos pasan tal cual).
- `--guess`: instala los `.lua` de rocks con build `make`/`cmake`/etc. si el repo no tiene C; ignora `tests/`, `docs/`, etc.
- `compat/` + `rocks/ashell-compat-0.2-1.rockspec`: las emulaciones de a-Shell como rock instalable.
- Índice ligero en caché (un renglón por rock) en vez de re-parsear el manifest de varios MB; se borra el manifest pesado.
- Salida: colores (desactivables), `--verbose`, `--progress`, tiempo total de instalación.
- GitHub: prueba variantes del tag (`v1.2` / `1.2`) antes de fallar.

## 0.1.0 (sin publicar)
- Primera versión: `install`, `remove`, `list`, `search`, `show`, `path`, `refresh`, `doctor`.
- Rechazo claro de rocks con C; scripts `bin/` opcionales (`--bin`).
- Protección de archivos del usuario (`--force` + `.bak`).
