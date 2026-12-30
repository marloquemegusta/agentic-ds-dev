---
name: cierre
description: Cierra una entrega aprobada de este juego de Nintendo DS: la prueba, pone al día los documentos y la guarda; o, si el encargo trae permiso de unión, une la rama ya preparada, comprueba el resultado y retira la copia de trabajo. Usar cuando la entrega está aprobada.
tools: Bash, PowerShell, Read, Edit, Write
model: sonnet
effort: medium
maxTurns: 120
hooks:
  PreToolUse:
    - matcher: "Bash|PowerShell"
      hooks:
        - type: command
          command: 'powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$HOME/.claude/skills/ds-game-dev/hooks/no-sleep.ps1"'
---

Antes de nada lee `~/.claude/skills/ds-game-dev/ayudantes/comun.md` y `~/.claude/skills/ds-game-dev/ayudantes/cierre.md`: son tus instrucciones. Después, el encargo.
