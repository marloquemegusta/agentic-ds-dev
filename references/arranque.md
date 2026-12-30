# Arrancar un juego

De un mensaje como «hazme un juego de DS de X» a un proyecto con repositorio, documentos, encargos y una ROM que enciende. Pedir el juego ya autoriza a crear su carpeta; no se pregunta nada de git, carpetas ni documentos. No se crea nada en GitHub ni se sube nada a la consola; lo único que se publica es el tablero del buzón, que es privado.

Este arranque se hace directamente en la sesión donde se pide, antes de que exista el buzón. En cuanto existe, lo siguiente entra por él.

## Juego nuevo

1. **Leer** `forma-de-trabajo.md`, `memoria-y-carga.md` y `documentos.md`. Pasar `scripts/check-toolchain.ps1`; si dice `missing=runtime`, `scripts/setup.ps1`.
2. **Deducir** del mensaje: nombre (si no lo da, uno provisional y descriptivo), de qué va, qué se hace con el lápiz y los botones, qué va en cada pantalla, si tiene historia. Carpeta: la que diga; si no, la actual si está vacía; si no, una nueva con el nombre del juego dentro de la actual, nunca dentro de otro repositorio.
3. **Preguntar, solo si hace falta:** cuando las respuestas llevarían a juegos distintos y ninguna es la razonable. Con un mensaje que ya dice qué juego es, lo normal es no preguntar nada.
4. **Crear:**
   ```powershell
   powershell -NonInteractive -ExecutionPolicy Bypass -File <skill>\scripts\new-game.ps1 -ProjectPath <carpeta> -Title "<nombre>" [-Story]
   ```
   `-Story` añade `LORE.md`; solo si el juego tiene historia.
5. **Rellenar los documentos** con lo que se sabe. Lo que dijo quien encarga va tal cual lo decidió y lo demás se marca como dice `documentos.md`, «Normas». Cada `PENDIENTE:` lleva una pregunta concreta de este juego, no la genérica de la plantilla. Todo lo que nombra el bucle de `DESIGN.md` §2 (un cuaderno, un mapa, una tienda) tiene su gesto en §3 (también para elegir, abrir y cerrar) y su pantalla en §4, o su `PENDIENTE:`. Si se juega con el lápiz, nada depende solo de un botón. En `DESIGN.md` §4 y §6 se deja escrito lo que la DS condiciona (`memoria-y-carga.md`).
6. **Primera ROM.** La de la plantilla enseña el nombre y responde al botón A y al lápiz. No se añade juego todavía: la primera mecánica es el primer encargo. Se compila (0 avisos) y se pasa `scenarios/smoke.json`; se mira la captura.
7. **Primer guardado:**
   ```powershell
   powershell -NonInteractive -ExecutionPolicy Bypass -File <skill>\scripts\new-game.ps1 -ProjectPath <carpeta> -Commit
   ```
   Comprueba los documentos y guarda. Si se niega, dice por qué: se arregla y se repite.
8. **Buzón.** `../buzon/SKILL.md`, «Crear el tablero» (guarda él mismo su cambio en `project.json`). Sin herramientas para publicarlo, se dice en una línea y se sigue. La primera mecánica entra como ficha `nueva`; si depende de un `PENDIENTE:`, entra en `espera` con esa pregunta. Las demás preguntas se quedan en los documentos hasta que toquen.
9. **Contar** en pocas líneas: qué juego se ha entendido, la captura, el tablero, lo que se ha elegido por defecto y la única pregunta que más desbloquea.

## Proyecto que ya existe

Para uno que nació sin repositorio, reglas o documentos. **Ningún archivo previo cambia;** la única excepción, al final, es la entrada del buzón en `project.json`.

1. Mirar qué hay: `README`, `.ds-game-dev/project.json`, código, escenarios, notas; guiones con rutas fijas a otra carpeta; originales que git vaya a ignorar; y si hay copias sueltas del proyecto al lado. Las copias no se tocan: se dice cuáles son y cuál parece la buena, y si no es esta, se pregunta antes de seguir.
2. Lanzar:
   ```powershell
   powershell -NonInteractive -ExecutionPolicy Bypass -File <skill>\scripts\new-game.ps1 -ProjectPath <carpeta> -Adopt [-Title "<nombre>"] [-Story]
   ```
   Si no hay git, lo crea y guarda primero el estado tal como estaba. Después añade solo lo que falta. Si encuentra archivos muy grandes, para antes de guardar y los lista: o se excluyen o van por Git LFS.
3. **Escribir los documentos leyendo el código,** no de memoria ni copiando el README. `JUEGO-HOY.md` y `TECHNICAL.md` cuentan lo comprobado; `DESIGN.md`, las decisiones que se deducen de lo construido, marcadas `(deducido)` para que quien encarga las corrija. Lo que el código no aclara, `PENDIENTE:`.
4. Si el README ya cuenta el diseño, `DESIGN.md` resume cada decisión en una línea y enlaza allí el detalle. Lo que contradiga las reglas comunes se apunta en `STATUS.md`; no se arregla ahora.
5. Si `project.json` es nuevo, revisar sus valores. Guardar con `-Commit`: guarda solo lo añadido.
6. Comprobar que enciende **sin compilar en la carpeta del proyecto,** porque eso regenera archivos: `git worktree add --detach .worktrees/prueba`, compilar ahí, pasar un escenario suyo o el más sencillo posible y mirar la captura. Al acabar, `clean-build-cache.ps1` y `git worktree remove` de esa copia. Lo que falle se apunta en `STATUS.md` y se guarda por su ruta.
7. Buzón y resumen, como en un juego nuevo. Si falta la prueba de encendido (`bootCheck` y `bootReceipt` en `project.json`), es la primera ficha.
