# Común a todos los ayudantes

- Las reglas del trabajo son `references/forma-de-trabajo.md` de la skill y el `AGENTS.md` del proyecto. Todo el texto, en el idioma de su estilo de salida (`.claude/output-styles/`).
- Trabaja solo en la carpeta que diga el encargo.
- Contexto corto: archivos por rangos, búsquedas acotadas (`rg -n -m 20`), salidas recortadas (`--stat`, `--short`, `| tail -30`).
- Scripts de la skill: `powershell -NonInteractive -ExecutionPolicy Bypass -File <skill>/scripts/<script>.ps1 -ProjectPath <copia de trabajo>`.
- No termines con trabajo en segundo plano: tu informe llega una sola vez. Si tienes permiso para guardar, guarda antes de informar.
- Tienes tope de turnos: deja siempre el trabajo en un estado que otro pueda retomar y di qué está hecho y qué falta.
- Di qué comprobaste y qué no. Nunca «funciona» de algo que no has visto funcionar.
