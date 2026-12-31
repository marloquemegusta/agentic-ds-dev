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

El usuario pide y contesta sobre el producto. **Nunca se le pregunta por sesiones, ramas, relevos ni orden de trabajo**: se decide. Sí se le pregunta: «¿lo probaste?», «¿lo conservas?», «esto no lo tenías pedido: ¿lo borro o lo guardo para después?». Una pregunta por turno; las demás esperan en el tablero. Se le escribe cuando hay resultado, decisión o problema. La nota de una hija que no trae nada de eso se atiende sin contársela, aunque la app pida una línea: el turno se cierra con «sigue en marcha».

**El usuario solo habla con el buzón.** Ninguna hija le pregunta ni le pide nada, y no se le manda a mirar otra sesión. Lo que a una hija le falte vuelve aquí: lo técnico lo decide el buzón y se lo contesta con `SendMessage`; lo que solo puede dar el usuario se le pide aquí y se pasa a la hija con sus palabras literales. Única excepción: los avisos de seguridad de la app («Si una hija parece esperar al usuario»).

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
8. En un buzón, sigue por «Al abrir». Si el tablero lo crea otra sesión (una hija, o la que arranca o adopta el juego), eso lo hace el buzón después.

Un tablero por proyecto: no se crea un segundo ni se comparte con nadie.

## Ficha

`titulo` (producto, sin jerga) · `cita` (palabras literales del usuario) · `estado` · `area` (por ejemplo Juego, Arte, Herramientas, Difusión…) · `padre` (id, o vacío) · `resumen` (1-2 frases: cómo está hoy) · `pregunta` + `opciones[]` (solo si espera al usuario) · `respuesta`/`respondido` (los escribe el tablero) · `sesion` (`local_…`) · `relevo` (sesión que está tomando el relevo) · `tarjeta` (`task_id` y día de la que espera un toque) · `encargo` (brief de una `nueva` que la app no dejó abrir ni con tarjeta) · `rama` · `base` · `enlaces[{t,u}]` (solo https) · `creado`, `actualizado` (ISO).

Estados: `nueva` → `marcha` → `espera` (falta una respuesta) o `consola` (falta que lo pruebe en la DS) → `hecha`. Aparte: `despues`, `descartada`. Al recoger una `respuesta` se actúa, se borra junto con `pregunta` y `opciones` y se cambia el estado.

## Al abrir

1. `db_list` de `fichas`. Recoge primero las `respuesta` pendientes y abre las `nueva` con `cita` que ya puedan empezar («Cuándo deja abrir la app»).
2. Separa lo que pide en encargos: uno por resultado que el usuario pueda ver o probar. **Ficha antes que acción**, con su cita. Si ya existe, se amplía; si es parte de otra, `padre`.
3. Reparte (abajo). La confianza de la app en la carpeta se comprueba ahora, no cuando corra prisa: si no ha tocado abrir ninguna hija, ninguna ficha tiene `sesion` y `list_sessions` no enseña ninguna sesión del proyecto en copia propia, se abre una titulada `PRUEBA` con el brief «Contesta «lista» y no hagas nada más»; el brief de la primera hija de verdad incluye retirar esa copia («Disco»). Si alguna no arranca («trust this repository»), «Si una hija parece esperar al usuario».
4. Contesta corto: qué se ha apuntado, qué arranca ya, y como mucho una pregunta. Enlaza el tablero.

## Repartir

**Un encargo aceptado llega hasta el final sin pedir «sigue» ni permiso para continuar.** Autoriza todas las hijas y relevos que necesite, no empezar algo que el usuario no haya pedido (una ficha sin `cita` se le ofrece). En cada turno, lo abra quien lo abra, se mira el tablero y se da el paso siguiente de lo encargado; si lo abre el usuario, antes de contestar o ponerse con otra cosa se abre lo que esperaba sesión («Cuándo deja abrir la app»). Solo se para por una decisión de producto o uno de los síes de «Relevo, unión y cierre», y mientras llega avanza lo que no dependa de ella.

- **Se contesta aquí:** consultas y lecturas cortas (ayudante `lector`). Ficha solo si deja algo pendiente.
- **Hija:** toda obra. Una hija, una sola entrega visible y corta: lo que se pueda ver o probar por partes se reparte en varias. Otro tema es otra hija, aunque la primera siga abierta. Dos hijas no tocan los mismos archivos a la vez: la segunda espera como `nueva`, se dice en su `resumen` y, en cuanto acabe la primera, se abre desde la rama de esta (o desde la de la versión, si ya está unida).
- **Para después:** ideas sin decisión. Se apuntan y no se empieza nada.
- El freno (`freno.ps1`) impide hacer obra aquí. Si salta, no se rodea: se abre una hija. Solo lo levanta el usuario escribiendo «hazlo tú aquí».
- El freno solo deja pasar aquí los ayudantes `lector`, `relevo`, `cierre`, `Explore`, `web-fetch` y `claude-code-guide` (lo que hacen ellos ya no lo mira) y la carpeta `notas/` de la raíz del proyecto. `cierre` hace obra: solo se lanza con el sí del usuario a esa entrega. Con el sí a unir, él une y retira la copia; con el sí a subirla a la DS, él la sube (tramo «Subir»): el encargo dice la carpeta, la ROM y si es el juego completo.

## Abrir una hija

Antes de cada una, y antes de pedir un sí, se relee entero `~/.claude/skills/buzon/SKILL.md`: pudo cambiar con el buzón ya abierto. El brief sale de esa plantilla, no de memoria, y no añade nada que mande a la hija hablar con el usuario.

`start_session` con `initiation: "user_asked"`, `context: "fresh"`, `use_worktree: true`, `source_branch: <la rama de la ficha si ya tiene; si esperaba a otra, la que dice «Repartir»; si no, la de la versión o la principal>` y `model: "opus"`. Si la ficha ya tenía una copia, el brief da su ruta para recoger lo que quedara sin guardar. `cwd` solo si el buzón se abrió fuera de la carpeta del proyecto. Con Remote Control falla: entonces `use_worktree: false`, sin `source_branch`, y el brief cambia la comprobación de copia propia por «crea tu copia con `git -C <proyecto> worktree add <ruta> -b <rama> <rama de partida>` y trabaja solo en ella».

Toda ruta, ROM o rama del brief se comprueba antes de enviarlo. Después de abrir, `list_sessions {"linked": true}`: viva y en su copia (con `use_worktree: false`, cuando diga que la ha creado). Si no, se dice en ese momento. Se apuntan `sesion`, `rama` y `base` (la rama a la que se unirá) en la ficha; en un relevo, solo `relevo`. Si arrancó por tarjeta, lo apunta ella.

```
Tarea: <una frase>. Ficha <id> del tablero <tablero> (colección fichas).
Trabajas directamente: no abras otro buzón.
Eres dueña de esta entrega y de nada más. Lo que aparezca aparte lo apuntas como ficha `nueva` con padre <id> y sin `cita`; no lo haces.
Sigue hasta el final sin pedir permiso para continuar. Lo técnico lo decides tú.
Al usuario no le preguntas ni le pides nada en tu sesión: ni con preguntas, ni con botones, ni en el mensaje final; tampoco que prepare la consola. Si falta algo que solo puede dar él (una decisión de producto, un sí, la consola lista) o la app bloquea una acción, no lo rodees: apúntalo en la ficha y avanza lo que no dependa de ello. Si te queda trabajo para rato, avisa ya a la madre con un `SendMessage`; si no, acaba tu último mensaje con «PARA EL BUZÓN: <qué falta>». La respuesta te llega por ella, con las palabras del usuario.
Comprueba al empezar: estás en una copia propia, salida de <source_branch>. Si no, para y dilo en tu último mensaje.
Esquema: tú (Opus) coordinas, decides y verificas en persona. Implementan y revisan los ayudantes y el revisor externo que diga el AGENTS.md del proyecto; si no dice nada, implementa un subagente y revisa otro que no haya participado. Sigue AGENTS.md.
Revisión: mínimo dos rondas. Tras la primera corriges y compruebas tú; la segunda va sobre lo ya corregido, con las pruebas a la vista. Si trae fallos reales, otra más, hasta que una no los traiga. Sin veredicto no hay ronda.
Decisiones del usuario: <citas literales>.
Criterios de aceptación: <pasos observables>.
Guardado: commit por rutas de cada tanda en tu rama; súbela solo si el AGENTS.md del proyecto lo permite. No unas a <rama principal>, subas nada a la DS, publiques ni borres algo que no esté guardado en git, aunque lo veas en las decisiones, hasta que la madre te pase el sí del usuario a eso mismo.
Enseñar: solo imágenes de la ROM real; si es una maqueta, la palabra MAQUETA va en la imagen.
Temporales: en tu scratchpad; nada generado que pase de 500 MB sin borrarlo al acabar.
Al terminar: ficha al día (estado, resumen, enlaces), temporales borrados y un último mensaje en tu propia sesión con rama, commit, qué encontró cada ronda de revisión, qué cambió y qué falta. Le llega solo a la madre: no uses `SendMessage`.
Que la app resuma tu contexto no pide relevo: relee la ficha y sigue. Solo si de verdad pierdes el hilo (repites trabajo hecho, ya no sabes qué falta), guarda, escribe en la ficha hechos, pendientes, siguiente paso y «PIDE RELEVO», avisa una vez a la madre con `SendMessage` y SIGUE trabajando. Solo paras cuando te confirme que la nueva ha tomado el relevo: guarda, pon al día la ficha, manda a la nueva tu último commit con `SendMessage` y no escribas más.
```

### Cuándo deja abrir la app

Con Remote Control, solo en un turno que empieza con un mensaje del usuario: no en los que abre otra sesión o un evento, ni con un mensaje suyo que entra a mitad de otro turno. `SendMessage` a una sesión ya abierta funciona siempre. Al usuario no se le pregunta desde dónde escribe ni se le pide que cambie de sitio.

- **Turno del usuario.** Lo primero, abrir lo pendiente: los «PIDE RELEVO» sin `relevo` vivo y las `nueva` con `cita` que ya puedan empezar. Si la ficha tiene `tarjeta`, antes `dismiss_task`: si la retira, se borra el campo y se abre. Si no, puede estar arrancando: en ese turno no se abre otra; en el siguiente, solo si ni la ficha ni `list_sessions` enseñan que arrancó, borrando antes el campo. Después, si no queda libre ninguna, se abre la reserva.
- **Cualquier otro turno.** Las fichas con `tarjeta` ya están servidas: no se tocan. Con las demás pendientes se intenta una vez en todo el turno y, si la app lo rechaza, una va a la reserva, si está libre (antes un relevo que una `nueva`), y cada una de las otras recibe su tarjeta: el mismo `start_session` con `initiation: "own_initiative"` y el brief completo, y su `task_id` y el día en `tarjeta`. Se le dice al usuario en una línea que la arranca con un toque o escribiendo aquí; si la app tampoco admite la tarjeta, se le dice una sola vez que escriba aquí para que empiece; el brief de una `nueva`, sin el comienzo de tarjeta, se guarda en `encargo` (se borra al abrirla o si el encargo cambia) y el de un relevo sale de la ficha. En un relevo, mientras, la vieja sigue («Relevo», 3).
- La tarjeta que ya no hace falta o cuyo encargo cambia se retira con `dismiss_task` y se borra el campo; si no se deja, su sesión ya existe y se le escribe a ella.

El brief de una tarjeta empieza así: «Antes de nada, lee la ficha. Si no tiene `tarjeta` o ya no está <en `nueva` | en `marcha` con «PIDE RELEVO», `sesion` <la vieja> y sin otro `relevo` vivo>, para, titúlate `RELEVADA` y dilo: ese encargo ya no es tuyo. Si sigue así, en una sola escritura con `ifVersion` borra `tarjeta` y pon <`sesion`, `rama`, `base` <base> y `estado: marcha` | `relevo`> con tus datos (`get_session` con `self`); si choca, vuelve a leer y a comprobar».

**La reserva** la aprobó el usuario para que lo que ya ha pedido no espere a que él escriba. Es una sola sesión por buzón, abierta en un turno suyo y sin trabajo. Está libre si se titula `RESERVA`, su `startedBy` es este buzón y no está archivada.

- **Abrirla:** `start_session` como cualquier hija, pero con `title: "RESERVA"`, `use_worktree: false`, sin `source_branch` y este brief: «Eres la reserva del buzón. Contesta «lista» y acaba el turno: no leas, crees ni toques nada. Tu encargo te llegará en un mensaje de la sesión que te abre; hasta entonces no hay trabajo. Cuando llegue, lee su ficha: si no apareces tú (`get_session` con `self`) ni en `sesion` ni en `relevo`, para y dilo». No lleva ficha y no se le cuenta al usuario.
- **Usarla:** solo para una `nueva` con `cita` que ya pueda empezar o para un relevo de un encargo con `cita`; nunca para algo que el usuario no haya pedido. Por este orden: en una sola escritura con `ifVersion`, su id en `sesion` (con `rama`, `base` y `estado: marcha`, y `encargo` borrado) o, si es un relevo, en `relevo`; se le cambia el título por el del encargo; y se le manda con `SendMessage` el brief completo, el de `use_worktree: false`: ella crea su copia. Si el mensaje falla, o `list_events` enseña que no ha empezado y no es por un aviso de seguridad, primero se para con `stop_session`; después se deshace la escritura, se titula `RELEVADA` y ese encargo recibe tarjeta.
- Desde ahí es una hija normal: no vuelve a ser reserva, y la siguiente se abre en el próximo turno del usuario.
- No amplía permisos: los síes de «Relevo, unión y cierre» y los avisos de seguridad de la app siguen igual, y el brief no dice que el usuario haya aprobado más que lo que dice su `cita`.

El límite no se rodea: ni apagando Remote Control, ni con la nube, la línea de comandos o una tarea programada, ni con más sesiones de antemano que esa única reserva, ni metiendo un encargo en una hija que ya terminó otro.

## Si una hija parece esperar al usuario

`needs_input` y la nota de la app no prueban nada: también salen cuando la hija solo espera una revisión en segundo plano. Antes de decirle nada al usuario se lee su registro con `list_events`:

- **Acaba en `[result]` y su último mensaje no pide nada:** no espera a nadie. Si tampoco trae resultado ni problema, no se cuenta.
- **Pregunta o pide algo,** en su mensaje o en un cuadro de preguntas (`AskUserQuestion` sin contestar): se resuelve desde aquí, como dice el principio de esta skill. Si el cuadro la tiene parada, antes `stop_session`.
- **Cualquier otra herramienta sigue sin resultado, o la hija no llegó a arrancar:** puede ser un aviso de seguridad de la app. Solo lo acepta el usuario y no se rodea. Se le dice aquí qué pide, para qué y el paso exacto: «abre [la sesión](enlace), lee <aviso>, decide si lo permites y vuelve; allí no hay nada más que hacer». Si el registro no deja ver qué pide, se dice así, sin adivinar. Una hija que no arrancó por la confianza en la carpeta sigue sola con su encargo al aceptarla: se comprueba antes de abrir otra.

## Relevo, unión y cierre

- **Relevo:** nunca dos escribiendo en lo mismo, ni nadie parado esperando.
  1. Hija nueva con `source_branch` = la rama de la vieja y lo escrito en la ficha. Su brief añade: «Relevas a <sesión vieja>: lee, comprueba o crea tu copia, di que estás lista y acaba el turno; no escribas obra hasta recibir su último commit. Entonces tráelo a tu rama, relee la ficha, pon en ella tu `sesion` (`get_session` con `self`) y tu `rama`, borra `relevo` y «PIDE RELEVO» y sigue». Hasta entonces en la ficha solo cambian `relevo` y `tarjeta`, y no se abre otro relevo mientras `relevo` tenga una sesión viva.
  2. Cuando está viva y en su copia, mensaje a la vieja: «<sesión nueva> ha tomado el relevo». Cuando la vieja para, se titula `RELEVADA`; su copia la retira quien una la rama nueva («Disco»).
  3. Si la app rechaza abrirla, tarjeta («Cuándo deja abrir la app»); y si la vieja se ha parado, mensaje a la vieja: «todavía no hay relevo: lee tu ficha y sigue». También si dice que se queda sin contexto: la app se lo resume y puede continuar.
  4. Si la vieja falla o no manda su commit, se comprueba que está parada (si no, `stop_session`) y el buzón da a la nueva el último commit y la ruta de la copia vieja, para que recoja lo que quedara sin guardar. Si tampoco se pudo abrir la nueva, la ficha vuelve a `nueva` con su `rama` y su `base`, sin `relevo` ni «PIDE RELEVO», y se le cuenta al usuario como problema. Su tarjeta de relevo, si la hay, se retira y se deja otra con este encargo.
- **Relevo del buzón:** a la segunda compactación retira sus tarjetas de fichas `nueva`, ya no empieza ninguna `nueva` ni les deja tarjeta, no abre más reservas (la que tenga libre le queda solo para relevos de sus hijas; al acabar estas, la titula `RELEVADA`), deja el tablero al día, recomienda «abre una sesión nueva y escribe buzón» y sigue con sus hijas hasta que acaben. Ningún buzón toca las hijas, los relevos ni la reserva de otro (`startedBy` en `list_sessions`) mientras ese no esté archivado y haya tenido actividad en los últimos 3 días.
- **Unión:** una sola hija integradora por versión. Une las ramas de una en una en la rama de la versión, siempre con `git merge --no-ff` (sin él, `comprueba.ps1` no puede confirmar la unión), y tras cada una compila y pasa la prueba de encendido (la que diga el AGENTS.md del proyecto; como mínimo su `bootCheck`). Si choca o falla, deshace esa unión y devuelve la ficha a `marcha` con el motivo; no la arregla ella. Cada unión comprobada la remata retirando la copia de esa rama («Disco»).
- **Hecha** exige tres cosas: al menos dos rondas de revisión, la última sin fallos reales; `comprueba.ps1 -Rama <rama> -Base <base>` responde SI (si la rama ya se borró tras unirla, vale el SI que dio antes de borrarla, apuntado en el `resumen` de la ficha); y, si toca al juego, el usuario la ha jugado en la DS. Mientras solo falte esto último, `consola`.
- **Piden siempre el sí del usuario, y se lo pide el buzón:** unir a `<rama principal>`, subir a la DS, borrar algo que no esté guardado en git, publicar (crear el tablero privado del proyecto no cuenta). Cada sí vale para eso mismo y una sola vez. Se pide cuando está listo, junto con lo que él tenga que preparar (guardar la partida, abrir el FTP de la consola). Si ya lo dio al encargarlo («prepárala y súbela»), no se repite: solo se le pide la preparación. El de borrar, en cambio, solo vale si antes se le ha dicho qué se pierde. A la hija se le pasa citado tal cual y con todo listo, no en el brief inicial.

## Disco

Nadie deja basura: quien genera, borra. `disco.ps1` informa (`-Todos` mira todos los proyectos); `-Limpia` borra solo lo que se regenera; `-Copia <ruta>` dice qué hay en una copia que git no protege, y se mira siempre antes de retirarla. Lo marcado MIRAR se decide mirando el contenido, nunca por tamaño: puede haber originales. Para borrar algo de otra sesión, primero se mira y, si no está guardado, se pregunta al usuario en términos de producto. **El buzón nunca retira copias por su mano.** Las retira quien une (la hija o el ayudante `cierre`); si no la hay, o la ficha es `descartada` y el usuario ha dicho sí a perder lo no guardado, una hija corta de limpieza. Siempre después de mirarla con `disco.ps1 -Copia <ruta>` (`cierre` lo hace con su propio listado), porque `git worktree remove` borra sin avisar lo que git ignora; se usa la herramienta del proyecto o `git worktree remove` sin forzar. Con la unión comprobada y la copia retirada, la ficha pasa a `hecha` si cumple sus tres condiciones; si toca al juego y falta probarla en la DS, a `consola`. Avisa si quedan menos de 100 GB libres.

## Repaso diario

Lo lanza la tarea programada `buzon-repaso-diario`. No abre sesiones, no une y no pregunta por chat: deja los tableros en orden. Recorre `proyecto.ps1 -Lista`, un tablero por proyecto, y hace los pasos 1 a 5 en cada uno; `disco.ps1 -Todos -Limpia` se ejecuta una sola vez. Como mucho tres preguntas nuevas al día en total.

1. Cruza fichas con sesiones (`list_sessions`) y ramas (`git worktree list`, `comprueba.ps1 -Proyecto <carpeta> -Rama <rama> -Base <base>` por cada ficha con rama sin borrar). Sesión u obra sin ficha (salvo las `RELEVADA`, la `RESERVA` y la `PRUEBA`): se crea. Una `tarjeta` de más de 7 días ha caducado: se borra el campo. Ficha en `marcha` sin sesión viva ni cambios en 3 días: se borran `relevo`, «PIDE RELEVO» y `tarjeta` (esta, retirándola con `dismiss_task` si se deja); con `cita`, vuelve a `nueva` conservando `rama` y `base`, con el siguiente paso en el `resumen`, y el próximo buzón la continúa; sin `cita`, pasa a `espera` con «esto no lo tenías pedido: ¿lo sigo, lo guardo para después o lo borro?».
2. Ordena el árbol: hija con entrega propia pasa a colgar del tema, no de otra hija; padre con todo hecho pasa a `hecha` si cumple; duplicadas se funden conservando las citas.
3. `consola` desde hace más de 3 días: «¿llegaste a probar X?», con opciones Sí, va bien / Sí, y falla / Todavía no.
4. Disco: lo MIRAR de más de 1 GB se investiga y, si hay que decidir, una ficha con pregunta.
5. Borra del tablero las `hecha` y `descartada` de más de 30 días.

Termina con tres líneas en conjunto: qué ha cambiado, qué le espera al usuario y cuánto disco queda.
