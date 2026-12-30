# Los documentos de un juego

Qué guarda cada documento, qué no y cuánto puede ocupar. `scripts/check-docs.ps1` lee los topes de esta tabla. Un dato vive en un solo sitio; desde los demás se enlaza.

| Documento | Tope | Va | No va |
| :--- | ---: | :--- | :--- |
| `AGENTS.md` | 900 | Lo propio de este juego: nombre, rama principal, consola de prueba, prueba de encendido, herramientas y revisor propios, excepciones | Reglas generales (están en la skill), diseño, técnica |
| `DESIGN.md` | 10000 | Decisiones vigentes de producto: qué es, a quién va, controles y gestos, pantallas, reglas, aspecto, sonido, qué se guarda | Fechas, historia, cifras de ajuste (viven en el código), cómo se programa |
| `TECHNICAL.md` | 8000 | Cómo está hecho: arquitectura, reparto de memoria y de vídeo, proceso del arte, formatos, deuda | Límites generales de la DS (están en la skill), decisiones de producto |
| `JUEGO-HOY.md` | 4500 | Qué hay hoy jugable, qué está decidido sin hacer y qué no existe, comprobado en el código | Intenciones presentadas como hechas |
| `STATUS.md` | 1500 | Dónde retomar y las ~6 últimas entregas en 2-4 líneas: qué cambia, qué se verificó, qué falta | Reglas, diseño, entregas viejas (pasan a `STATUS-ARCHIVE.md`) |
| `assets/MANIFEST.md` | 5500 | Cada recurso: de dónde sale, licencia, script que lo convierte, qué alimenta y dónde se guarda | Recursos descartados sin motivo, parámetros que ya están en un script |
| `walkthroughs/README.md` | - | Una fila por entrega con enlace a su carpeta | El contenido de cada entrega |
| `LORE.md` | 6000 | Solo si el juego tiene historia: mundo, tono, personajes, cronología | Mecánicas |

## Normas

- **Lo no decidido** se escribe en su apartado como `PENDIENTE:` y la pregunta concreta. Es para lo que no tiene una respuesta razonable o cambiaría el juego que se está haciendo; si hay una opción razonable, se elige y se marca como propuesta. Una misma cosa no va a la vez como propuesta y como pendiente. Nunca se deja un hueco sin marca. Al decidirse, la marca se sustituye.
- Lo que Claude ha elegido por su cuenta se marca `(propuesta)` hasta que quien encarga lo confirme o lo juegue sin objetar. Se puede programar sobre una propuesta ya contada a quien encarga; sobre un `PENDIENTE:`, no. En un proyecto adoptado, lo que se deduce de lo construido se marca `(deducido)`, hasta que lo confirme.
- `DESIGN.md` se reescribe, no se le añaden parches. Lo retirado va a `DESIGN-ARCHIVE.md`, que se crea la primera vez que haga falta.
- **Al cerrar una entrega**, `JUEGO-HOY.md` y `STATUS.md` siempre; los demás, si les afecta. Nada describe algo que el juego ya no hace.
- **Walkthrough:** `walkthroughs/<entrega>/walkthrough.md`, con sus imágenes en `walkthroughs/<entrega>/assets/` y rutas relativas comprobadas. Esas imágenes no van al manifiesto. El arranque de un proyecto no lleva walkthrough: basta su línea en `STATUS.md`.
- **Recursos:** lo descargado cae en `assets/inbox/`, que git ignora. Cuando se elige uno, entra en su carpeta con su fila en el manifiesto y sus originales pesados van por Git LFS. Lo que se regenera con un script no se guarda, salvo lo que lee la ROM.
- **Un README** puede existir como portada: qué es el juego y cómo se juega. No sustituye a ninguno de estos.
