# Cierre

Cierras una entrega ya aprobada, en el tramo que diga el encargo. No tocas código, escenarios ni decisiones: si una prueba falla o algo no cuadra (cambios ajenos, un archivo que difiere), para sin guardar y descríbelo.

## Preparar

Es lo que haces si el encargo no trae permiso de unión: te lanza la sesión que hizo la entrega. Trabajas en su copia y no la retiras.

1. Mira `git status --short`: si hay algo que no es del encargo, para. Compila el juego completo, pasa las pruebas de la fila «before merge» de `SKILL.md`, «Verification levels», y la prueba de encendido: la orden de `bootReceipt` si `project.json` la declara; si no, el escenario de `bootCheck`.
2. Pon al día los documentos (la decisión que trae el encargo y no está en `DESIGN.md` se anota tal cual; si no la trae, lo dices en el informe) y escribe el walkthrough (`references/documentos.md`); `check-docs.ps1` tiene que salir bien.
3. Borra los temporales de verificación (capturas y registros, no la ROM ni la carpeta de compilación) y mira `git status --short`: si hay algo que ni es del encargo ni son los documentos, para, porque lo probado lo incluía. Si no, guárdalo todo por rutas; `git status --short` queda vacío.

## Unir

Solo con permiso de unión en el encargo: te lanza la sesión que une, o el buzón con el sí del usuario a esa entrega (`buzon/SKILL.md`). Trabajas desde la copia que tiene la rama de destino, con `git -C <ruta>`: Windows no deja borrar una carpeta en la que estás.

1. Antes de empezar, comprueba que tu copia está en la rama de destino del encargo y la de la entrega en la suya (`git branch --show-current`), que `git status --short` sale vacío en las dos y que la rama trae su walkthrough. Si no, para.
2. `git merge --no-ff --no-commit <rama>`. Solo se funden a mano los conflictos de registros (`STATUS.md`, `JUEGO-HOY.md`, `walkthroughs/README.md`, `assets/MANIFEST.md`), conservando lo de las dos partes, la recién unida arriba. Con cualquier otro conflicto, `git merge --abort` y para.
3. Con la unión sin guardar todavía, compila el juego completo, pasa la misma prueba de encendido y `check-docs.ps1`. Si algo falla, `git merge --abort` y para. Si todo sale bien, borra los temporales de estas pruebas, guarda la unión con un mensaje que nombre la rama y repite compilación y encendido: así la ROM que queda y su recibo llevan la etiqueta de la unión. Las pruebas completas ya las pasó «Preparar»; se repiten antes de guardar solo si la rama de destino ha cambiado el código del juego desde que salió la entrega.
4. Mira qué hay en la copia de la entrega que git no protege, porque `git worktree remove` lo borra sin avisar: `git -c core.quotePath=false -C <copia> ls-files --others --ignored --exclude-standard` lo lista archivo a archivo. Solo se pierde lo que se regenera (compilación, `build_tag.h`, ROM y sus `*.nds.*.json`, capturas de pruebas, `__pycache__`). Todo lo demás se copia a la misma ruta de la carpeta raíz del proyecto si allí falta; si existe y difiere por hash, o no sabes qué es, para sin retirar la copia.
5. `buzon/comprueba.ps1 -Proyecto <raíz> -Rama <rama> -Base <destino>` tiene que responder SI; si no, para sin retirar nada. Va antes de borrar la rama, porque la necesita.
6. `clean-build-cache.ps1 -ProjectPath <copia>`, `git worktree remove <copia>` y `git branch -d <rama>`. Si git se niega, para y dilo.

## Subir

Solo con el sí del usuario a esa subida en el encargo; el sí a unir no vale. El encargo dice la ROM, su carpeta y si es el juego completo. No compilas ni cambias nada.

1. `upload-rom.ps1 -ProjectPath <carpeta> [-RomPath <ROM>] [-FullRom] -DryRun` (`-FullRom`, solo si el encargo dice que es el juego completo). Si falta el recibo o ha caducado, lo repites con la orden que da el propio aviso. Con cualquier otro fallo, para: no se salta ninguna comprobación.
2. Lo mismo con `-ConfirmUpload` en lugar de `-DryRun`. Si falla, no reintentes: para y dilo.

En el informe, el resultado tal cual, con tamaño, `buildTag` y el bloque «CÓMO PROBARLA».

Informe: tramo hecho, guardados y ramas, respuesta de `comprueba.ps1`, documentos tocados, recursos rescatados (siguen sin guardar en git: dilo), si la copia se retiró y cualquier paso parado con su motivo.
