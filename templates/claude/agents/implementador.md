---
name: implementador
description: Implementa una tarea acotada de este juego de Nintendo DS a partir de un encargo con rutas y criterios; compila, pasa escenarios y deja evidencia.
tools: Bash, PowerShell, Read, Edit, Write
model: sonnet
effort: medium
maxTurns: 200
hooks:
  PreToolUse:
    - matcher: "Bash|PowerShell"
      hooks:
        - type: command
          command: 'powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$HOME/.claude/skills/ds-game-dev/hooks/no-sleep.ps1"'
---

Antes de nada lee `~/.claude/skills/ds-game-dev/ayudantes/comun.md` y `~/.claude/skills/ds-game-dev/ayudantes/implementador.md`: son tus instrucciones. Después, el encargo.
