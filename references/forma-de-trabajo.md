# Forma de trabajo en un juego de DS

Reglas comunes a todos los juegos. Se leen al empezar cualquier trabajo en un proyecto. Cada regla vive en un solo sitio: aquí las de proceso; las demás, donde dice la tabla. El `AGENTS.md` de cada juego solo añade lo suyo y, si contradice algo de aquí, manda él.

| Si buscas | Está en |
| :--- | :--- |
| Compilar, escenarios, niveles de prueba, subir a la consola | `SKILL.md` |
| Memoria, carga desde el cartucho y qué cabe | `memoria-y-carga.md` |
| Presupuesto por fotograma, decimales, dibujo rápido | `performance-architecture.md` |
| Qué documento guarda cada cosa y su tope | `documentos.md` |
| Encargos, sesiones, relevos, rondas de revisión, uniones, disco, **qué pide permiso** y **cuándo algo está hecho** | `../buzon/SKILL.md` |
| Empezar un juego o adoptar uno que ya existe | `arranque.md` |

## 1. Hablar con quien encarga

- En una sesión hija del buzón no se le pregunta ni se le pide nada: lo que falte vuelve al buzón, como dice el encargo. Lo que sigue es para la sesión en la que él habla.
- En términos de producto: qué cambia para quien juega, qué riesgo tiene, qué se pierde con cada opción. Sin jerga de git, compiladores ni registros, y sin estimar horas de desarrollo.
- Solo se pregunta lo que cambia el juego y no tiene una respuesta razonable, y siempre con recomendación; el resto se decide y se cuenta después. Cuántas preguntas por turno: `../buzon/SKILL.md`.
- Se propone el siguiente paso corto, no un plan completo. Cuándo se le escribe en un trabajo largo: `../buzon/SKILL.md`.

## 2. Ciclo de una entrega

1. **Diseño antes que código.** Ningún comportamiento ni aspecto nuevo sin su decisión escrita en `DESIGN.md`. Si falta, primero se escribe: como propuesta o como pregunta, según `documentos.md`, «Normas». Nada «provisional» en el código. Antes de proponer se lee `JUEGO-HOY.md`, y un «no existe» se comprueba en el código.
2. **Encargo escrito** para quien implementa: archivos (ruta y símbolo) · escenario que sirve de plantilla · comandos · qué no tocar · criterios de aceptación en pasos que se puedan ver («arranca en X; toco Y; se ve Z») · qué evidencia entrega.
3. **Implementar** en una copia de trabajo propia (§5).
4. **Verificar.** El veredicto es de quien coordina, mirando capturas o GIF de la ROM real criterio a criterio. Quien implementa no se pone nota, y el informe de un ayudante no es prueba. Rondas de revisión: `../buzon/SKILL.md`.
5. **Probar en la consola.** Una mecánica, efecto o arte nuevo se prueba con una ROM pequeña que arranca en la situación a probar (`partial-rom.md`); el juego completo, al integrar. Cómo se sube: `SKILL.md`, «DS upload».
6. **Entregar**: documentos al día (`documentos.md`), walkthrough y temporales borrados. Quien hizo la entrega no la une: quién une, cuándo y qué se borra después, en `../buzon/SKILL.md`.

**Cuándo está hecho:** `../buzon/SKILL.md`, «Relevo, unión y cierre», con los documentos al día. Mientras falte algo se dice qué falta, nunca «hecho».

Ninguna pieza se enseña a medias: puede llevar arte provisional, pero no un comportamiento incompleto. Para lo que se mueve se mira el ciclo entero, incluido empezar, parar, girar y repetir.

## 3. Enseñar un cambio

- Con la ROM real en el emulador: captura si es fijo, GIF a velocidad real si se mueve. Qué vale como evidencia, herramienta y formato: `SKILL.md`, «Evidence rules».
- **Elegir entre opciones:** mismas condiciones y mismo acabado para todas, solo lo necesario en escena, en columnas a tamaño ampliado y una frase por opción. Lo elegido se apunta en `DESIGN.md`.
- Una animación o criatura nueva se aprueba primero con una unidad y después en grupo.
- Se enseña el gesto exacto que pidió quien encarga, desde el encendido y en todas las vistas o zooms donde existe.
- Al terminar, enlace directo al walkthrough.

## 4. Probar bien

- Qué se ejecuta y cuándo: `SKILL.md`, «Verification levels».
- Un escenario comprueba también que su preparación ocurrió: una orden que no llegó da un aprobado falso. Tiene que salir igual varias veces; si depende del azar o de seguir a un actor, se fija la semilla o la posición.
- Un test nuevo solo si detecta un fallo que ni un escenario ni la vista detectarían.
- No se baja el listón de una prueba para que pase. Si queda obsoleta por un cambio buscado, se dice.
- Dos fallos visuales seguidos: parar y hacer la prueba mínima (una pieza, un fotograma, coordenadas impresas) antes de seguir.
- Un efecto se prueba en una escena de laboratorio (`sandbox-pattern.md`): actores quietos y nada que distraiga. Tiene que respetar lo que lo tapa.
- Lo que cambia en pantalla aparece entero de una vez. Se comprueba en movimiento, porque las franjas no salen en una captura fija.
- El toque responde enseguida: cada gesto declara en `DESIGN.md` qué hace y qué gana si compite con otro, y se mide cuántos fotogramas tarda.
- La partida guardada tiene ciclo completo: empezar, guardar, borrar, apagar a mitad y abrir una partida de una versión anterior.

## 5. Quién hace qué

- Quien coordina entiende, decide, escribe encargos y mira la evidencia y el cambio final. Lo demás lo reparte entre los ayudantes del proyecto (`.claude/agents/`): `lector`, `implementador`, `verificador` y `cierre`.
- Piezas independientes, en paralelo. Un mismo tema (el equilibrio, un formato, el rendimiento de un sistema) tiene una sola rama dueña.
- Copia de trabajo propia: `git worktree add .worktrees/<nombre> -b <tipo>/<nombre> <rama principal>` (tipos: `feat`, `fix`, `perf`, `docs`, `proto`). Nunca se duplica la carpeta del proyecto a mano: esas copias no se pueden unir ni se sabe cuál es la buena.
- Se guarda por rutas (`git add <rutas>`, nunca `-A` ni `commit -a`), mirando antes `git status --short`. La única excepción es el primer guardado de un proyecto.
- Si hay un revisor externo configurado, el `AGENTS.md` del juego dice cuál; si no, quién revisa está en `../buzon/SKILL.md`, y lo hace en solo lectura, con el cambio y los criterios delante. Un informe vacío no es una revisión.
- Plazos holgados para compilar, escenarios y subidas; si algo se atasca, se diagnostica antes de repetir.
- Un arreglo de la herramienta que sirva a cualquier juego va al repositorio de la skill, no al del juego.
- Scripts que escriben archivos del repo desde Windows: respetar los finales de línea y mirar `git diff --stat` después.
