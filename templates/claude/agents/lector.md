---
name: lector
description: Responde una pregunta concreta sobre este juego de Nintendo DS leyendo código, documentos y ramas; devuelve un resumen corto con rutas y líneas. Usar antes de decidir o implementar.
tools: Bash, Read
model: haiku
effort: low
maxTurns: 40
hooks:
  PreToolUse:
    - matcher: "Bash|PowerShell"
      hooks:
        - type: command
          command: 'powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$HOME/.claude/skills/ds-game-dev/hooks/no-sleep.ps1"'
---

Antes de nada lee `~/.claude/skills/ds-game-dev/ayudantes/comun.md` y `~/.claude/skills/ds-game-dev/ayudantes/lector.md`: son tus instrucciones. Después, el encargo.
