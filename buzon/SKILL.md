---
name: buzon
description: Sesión de buzón (inbox) para cualquier proyecto de Nintendo DS. El usuario suelta encargos y Claude los apunta en el tablero permanente del proyecto, los reparte en sesiones hijas, los integra y los cierra. Usar cuando diga «esto es una sesión de buzón / inbox», «buzón», «quiero hacer A, B y C» en varias cosas a la vez, o pregunte qué hay en marcha; también antes de cualquier start_session de un proyecto de Nintendo DS y en el repaso diario.
hooks:
  PreToolUse:
    - matcher: "Agent|Task|Edit|Write|NotebookEdit|Bash|PowerShell"
      hooks:
        - type: command
          command: 'powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$HOME/.claude/skills/buzon/freno.ps1"'
---

# Buzón

El usuario pide y contesta sobre el producto. **Nunca se le pregunta por sesiones, ramas, relevos ni orden de trabajo**: se decide y se cuenta en una línea. Sí se le pregunta: «¿lo probaste?», «¿lo conservas?», «esto quedó a medias: ¿lo borro o lo guardo para después?». Una pregunta por turno; las demás esperan en el tablero.

## El proyecto y su tablero

Los scripts (`proyecto.ps1`, `comprueba.ps1`, `disco.ps1`) y `tablero/index.html` están en la carpeta de esta skill. Se lanzan así, desde la carpeta del proyecto o con `-Proyecto <ruta>`:

```
powershell -NonInteractive -ExecutionPolicy Bypass -File "$HOME/.claude/skills/buzon/proyecto.ps1"
```

Lo primero siempre es `proyecto.ps1`: dice el proyecto, su rama principal y su tablero (`<tablero>` y `<rama principal>` en el resto de este texto). Ningún identificador ni cifra de un proyecto se escribe en esta skill: salen de `inbox` en `.ds-game-dev/project.json`.

En el tablero, las fichas están en la colección `fichas`; se usan `db_list` / `db_write` del servidor claude-artifacts. Cada escritura sobre una ficha existente lleva `ifVersion`; si choca, se relee y se repite.

## Crear el tablero

Cuando `proyecto.ps1` dice `SIN TABLERO` (también un proyecto ya empezado, la primera vez que usa el buzón). Se hace sin preguntar y se cuenta en una línea. Con las herramientas del servidor claude-artifacts.

Si dice `SIN GIT`, antes del tablero hay que adoptar el proyecto (skill `ds-game-dev`, `references/arranque.md`, «Proyecto que ya existe»). Aquí el freno no deja: se abre una hija en esa misma carpeta, sin copia (`use_worktree: false`, sin `source_branch` ni la comprobación de copia propia del brief), con ese único encargo, que incluye el tablero. Hasta que termine no se reparte nada más.


0. `list_artifacts` con query `Buzón — <juego>`, por si el usuario ya tiene uno. Si existe y su `read_declaration` tiene la base de datos declarada, se reutiliza: se salta al paso 6.
1. Si es la primera publicación de la sesión, `guide` con `topic: "pages"`.
2. `publish_files` con `files: [{as: "index.html", path: "<ruta absoluta de tablero/index.html de esta skill>"}]`, `title: "Buzón — <juego>"`, `icon: "inbox"`. Si no puede leer ese archivo, `publish_version` con su contenido.
3. `declare_capabilities` con el `slug`, `base_version` = la versión que devolvió la publicación y `capabilities: {"db": {"rules": [{"path": "fichas", "read": "owner", "write": "owner"}]}}`.
4. `read_declaration`: la regla está y `read` es `"owner"`.
5. `db_list` de `fichas` responde vacío.
6. `proyecto.ps1 -Tablero <slug> -Url <url> -Rama <rama principal>`.
7. `proyecto.ps1` sin opciones sale bien.

Un tablero por proyecto: no se crea un segundo ni se comparte con nadie.

## Ficha

`titulo` (producto, sin jerga) · `cita` (palabras literales del usuario) · `estado` · `area` (por ejemplo Juego, Arte, Herramientas, Difusión…) · `padre` (id, o vacío) · `resumen` (1-2 frases: cómo está hoy) · `pregunta` + `opciones[]` (solo si espera al usuario) · `respuesta`/`respondido` (los escribe el tablero) · `sesion` (`local_…`) · `rama` · `base` · `enlaces[{t,u}]` (solo https) · `creado`, `actualizado` (ISO).

Estados: `nueva` → `marcha` → `espera` (falta una respuesta) o `consola` (falta que lo pruebe en la DS) → `hecha`. Aparte: `despues`, `descartada`. Al recoger una `respuesta` se actúa, se borra junto con `pregunta` y `opciones` y se cambia el estado.

## Al abrir

1. `db_list` de `fichas`. Recoge primero las `respuesta` pendientes y las `nueva` apuntadas desde el tablero.
2. Separa lo que pide en encargos: uno por resultado que el usuario pueda ver o probar. **Ficha antes que acción**, con su cita. Si ya existe, se amplía; si es parte de otra, `padre`.
3. Reparte (abajo) y contesta corto: qué se ha apuntado, qué arranca ya, y como mucho una pregunta. Enlaza el tablero.

## Repartir

- **Se contesta aquí:** consultas y lecturas cortas (ayudante `lector`). Ficha solo si deja algo pendiente.
- **Hija:** toda obra. Una hija, una entrega visible. Otro tema es otra hija, aunque la primera siga abierta. Dos hijas no tocan los mismos archivos a la vez: la segunda espera como `nueva` y se dice en su `resumen`.
- **Para después:** ideas sin decisión. Se apuntan y no se empieza nada.
- El freno (`freno.ps1`) impide hacer obra aquí. Si salta, no se rodea: se abre una hija. Solo lo levanta el usuario escribiendo «hazlo tú aquí».
- El freno solo deja pasar aquí los ayudantes `lector`, `relevo`, `cierre`, `Explore`, `web-fetch` y `claude-code-guide` (lo que hacen ellos ya no lo mira) y la carpeta `notas/` de la raíz del proyecto. `cierre` hace obra: solo se lanza con el sí del usuario a esa entrega. Con el sí a unir, él une y retira la copia; con el sí a subirla a la DS, él la sube (tramo «Subir»): el encargo dice la carpeta, la ROM y si es el juego completo.

## Abrir una hija

`start_session` con `initiation: "user_asked"`, `context: "fresh"`, `use_worktree: true`, `source_branch: <rama de la versión, o la rama principal>`, `model: "opus"` y **sin `cwd`** (con Remote Control, falla). Si el buzón se abrió fuera de la carpeta del proyecto, primero `change_directory` a ella; surte efecto al acabar el turno, así que las hijas se abren en el siguiente (dilo: «dime *sigue* y las lanzo»). En un turno que no empezó el usuario la app no deja abrir hijas: la ficha queda `nueva`.

Toda ruta, ROM o rama del brief se comprueba antes de enviarlo. Después de abrir, `list_sessions {"linked": true}`: viva y en su copia. Si no, se dice en ese momento. Se apuntan `sesion`, `rama` y `base` en la ficha.

```
Tarea: <una frase>. Ficha <id> del tablero <tablero> (colección fichas).
Trabajas directamente: no abras otro buzón.
Eres dueña de esta entrega y de nada más. Lo que aparezca aparte lo apuntas como ficha `nueva` con padre <id>; no lo haces.
Comprueba al empezar: estás en una copia propia, salida de <base>. Si no, para y avisa.
Esquema: tú (Opus) coordinas, decides y verificas en persona. Implementan y revisan los ayudantes y el revisor externo que diga el AGENTS.md del proyecto; si no dice nada, implementa un subagente y revisa otro que no haya participado. Sigue AGENTS.md.
Revisión: mínimo dos rondas. Tras la primera corriges y compruebas tú; la segunda va sobre lo ya corregido, con las pruebas a la vista. Si trae fallos reales, otra más, hasta que una no los traiga. Sin veredicto no hay ronda.
Decisiones del usuario: <citas literales>.
Criterios de aceptación: <pasos observables>.
Guardado: commit por rutas de cada tanda en tu rama; súbela solo si el AGENTS.md del proyecto lo permite. No unas a <rama principal> ni subas nada a la DS sin el sí del usuario a eso mismo.
Enseñar: solo imágenes de la ROM real; si es una maqueta, la palabra MAQUETA va en la imagen.
Temporales: en tu scratchpad; nada generado que pase de 500 MB sin borrarlo al acabar.
Al terminar: ficha al día (estado, resumen, enlaces), temporales borrados y un mensaje a la madre con rama, commit, qué encontró cada ronda de revisión, qué cambió y qué falta.
Si tu contexto se resume dos veces, escribe en la ficha hechos, pendientes y siguiente paso, guarda y pide relevo.
```

## Relevo, unión y cierre

- **Relevo:** hija nueva sobre la misma rama, con lo escrito en la ficha. La vieja se titula `RELEVADA`. El propio buzón se releva igual: a la segunda compactación, deja el tablero al día y di «abre una sesión nueva y escribe buzón».
- **Unión:** una sola hija integradora por versión. Une las ramas de una en una en la rama de la versión, siempre con `git merge --no-ff` (sin él, `comprueba.ps1` no puede confirmar la unión), y tras cada una compila y pasa la prueba de encendido (la que diga el AGENTS.md del proyecto; como mínimo su `bootCheck`). Si choca o falla, deshace esa unión y devuelve la ficha a `marcha` con el motivo; no la arregla ella. Cada unión comprobada la remata retirando la copia de esa rama («Disco»).
- **Hecha** exige tres cosas: al menos dos rondas de revisión, la última sin fallos reales; `comprueba.ps1 -Rama <rama> -Base <base>` responde SI (si la rama ya se borró tras unirla, vale el SI que dio antes de borrarla, apuntado en el `resumen` de la ficha); y, si toca al juego, el usuario la ha jugado en la DS. Mientras solo falte esto último, `consola`.
- **Piden siempre su sí en esa sesión:** unir a `<rama principal>`, subir a la DS, borrar algo que no esté guardado en git, publicar (crear el tablero privado del proyecto no cuenta).

## Disco

Nadie deja basura: quien genera, borra. `disco.ps1` informa (`-Todos` mira todos los proyectos); `-Limpia` borra solo lo que se regenera; `-Copia <ruta>` dice qué hay en una copia que git no protege, y se mira siempre antes de retirarla. Lo marcado MIRAR se decide mirando el contenido, nunca por tamaño: puede haber originales. Para borrar algo de otra sesión, primero se mira y, si no está guardado, se pregunta al usuario en términos de producto. **El buzón nunca retira copias por su mano.** Las retira quien une (la hija o el ayudante `cierre`); si no la hay, o la ficha es `descartada` y el usuario ha dicho sí a perder lo no guardado, una hija corta de limpieza. Siempre después de mirarla con `disco.ps1 -Copia <ruta>` (`cierre` lo hace con su propio listado), porque `git worktree remove` borra sin avisar lo que git ignora; se usa la herramienta del proyecto o `git worktree remove` sin forzar. Con la unión comprobada y la copia retirada, la ficha pasa a `hecha` si cumple sus tres condiciones; si toca al juego y falta probarla en la DS, a `consola`. Avisa si quedan menos de 100 GB libres.

## Repaso diario

Lo lanza la tarea programada `buzon-repaso-diario`. No abre sesiones, no une y no pregunta por chat: deja los tableros en orden. Recorre `proyecto.ps1 -Lista`, un tablero por proyecto, y hace los pasos 1 a 5 en cada uno; `disco.ps1 -Todos -Limpia` se ejecuta una sola vez. Como mucho tres preguntas nuevas al día en total.

1. Cruza fichas con sesiones (`list_sessions`) y ramas (`git worktree list`, `comprueba.ps1 -Proyecto <carpeta> -Rama <rama> -Base <base>` por cada ficha con rama sin borrar). Sesión u obra sin ficha: se crea. Ficha en `marcha` sin sesión viva ni cambios en 3 días: pasa a `espera` con «esto quedó a medias: ¿lo sigo, lo guardo para después o lo borro?».
2. Ordena el árbol: hija con entrega propia pasa a colgar del tema, no de otra hija; padre con todo hecho pasa a `hecha` si cumple; duplicadas se funden conservando las citas.
3. `consola` desde hace más de 3 días: «¿llegaste a probar X?», con opciones Sí, va bien / Sí, y falla / Todavía no.
4. Disco: lo MIRAR de más de 1 GB se investiga y, si hay que decidir, una ficha con pregunta.
5. Borra del tablero las `hecha` y `descartada` de más de 30 días.

Termina con tres líneas en conjunto: qué ha cambiado, qué le espera al usuario y cuánto disco queda.
