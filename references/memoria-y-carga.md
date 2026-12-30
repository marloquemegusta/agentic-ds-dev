# Memoria y carga

Qué cabe en una Nintendo DS y cuándo se puede leer del cartucho. Vale para todo contenido nuevo. El objetivo es la DS original: 4 MB de memoria y 67 MHz; una DSi tiene más de las dos cosas y engaña.

## Lo que hay

| Recurso | Tamaño | Qué recordar |
| :--- | :--- | :--- |
| Memoria principal | 4.096 KiB, unos 48 del sistema | Todo dato metido en el programa (`const` incluido) se copia aquí al encender y ocupa siempre |
| Cartucho | Decenas de MB | Lo de `nitrofiles/` no ocupa memoria hasta que se lee |

Memorias rápidas y de vídeo: `performance-architecture.md` §3. Qué banco de vídeo usa cada cosa se apunta en el `TECHNICAL.md` del juego.

Límites que condicionan el diseño y se deciden al principio:

- El 3D sale en una sola pantalla a la vez. Continuar un mundo 3D en la otra obliga a dibujarla por otro medio, o a 30 imágenes por segundo.
- Una pieza pintada en el fondo no se puede mover ni levantar por separado. Qué es objeto y qué es fondo se decide antes de hacer el arte.

## Tres cajas

| Caja | Qué va | Cuándo se llena |
| :--- | :--- | :--- |
| Fijo | Lo que se usa en todas partes: código, protagonista, interfaz, efectos comunes | Al encender |
| Depósito de zona | Lo que solo usan algunas salas o niveles: enemigos, decorado, arte de la zona | En la pantalla de carga; se vacía entero al cambiar de zona |
| Montón | Reservas de librerías, sonidos, archivos abiertos, picos pasajeros, menús | Lo estable al cargar; lo pasajero al usarlo |

Un juego pequeño puede vivir solo con la caja fija. En cuanto haya varias zonas o se pase de la mitad de la memoria, se montan las tres.

## Reglas

- **R1. Techo.** Fijo + reservas estables + zona más cargada + mayor pico pasajero ≤ 4.048 KiB. Se comprueba con el mapa de enlazado en cada compilación que añada datos, no cuando ya no cabe; si el mapa da otro límite (los 48 KiB del sistema suponen el ARM7 de serie), manda el mapa.
- **R2. Zona.** La peor combinación posible de cada zona cabe en su depósito y hay un escenario que la carga. Si no cabe, se recorta o se reparte.
- **R3. Montón.** En reposo, el mayor bloque libre es al menos el mayor pico pasajero (el bloque, no el total: la memoria se fragmenta). Una reserva que falla no cuelga el juego: sigue sin ese recurso.
- **R4. Archivos.** Mientras se juega no se abre ningún archivo: abrir cuesta 5-6 ms medidos en una DSi, un tercio del fotograma. Los que hagan falta (la música, por ejemplo) se abren en la pantalla de carga y se dejan abiertos.
- **R5. Lecturas.** Como mucho una por fotograma y de 4 KiB o menos, con adelanto sobre lo que se va a enseñar. Si no llega a tiempo, la animación espera. Lo comprimido, 2 KiB por fotograma.
- **R6. Fallo a la vista.** Si falta un archivo o la memoria no llega, el juego lo registra y no dibuja esa pieza; nunca usa un puntero vacío.

## Ahorros que han funcionado

- Máscaras de sombra a 1 bit por píxel.
- Arte con paleta (índices + colores): cambiar la luz o la variante es cambiar la paleta, no guardar otra copia.
- Recortar cada fotograma a su silueta en lugar de guardar la celda entera.
- Compresión por animación, descomprimiendo solo el fotograma que cambia, para lo que sale poco.
- Dimensionar las tablas reservadas con lo medido más un margen; suelen estar al doble.

Cómo se configuran `nitrofiles/` y el sonido: `nitrofs-audio.md`. ROM pequeña con solo los archivos que usa una prueba: `partial-rom.md`.
