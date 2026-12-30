import hashlib
import json
import os
import shutil
import stat
import subprocess
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SKILL = Path(__file__).resolve().parents[1]
NEW_GAME = SKILL / "scripts" / "new-game.ps1"
CHECK_DOCS = SKILL / "scripts" / "check-docs.ps1"
TITLE = 'El Año del "Ñandú" ¿sí?'


def snapshot(root):
    return {
        p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
        for p in root.rglob("*")
        if p.is_file() and ".git" not in p.relative_to(root).parts
    }


def force_remove(func, path, _info):
    os.chmod(path, stat.S_IWRITE)
    func(path)


@unittest.skipUnless(shutil.which("powershell") and shutil.which("git"), "necesita PowerShell y git")
class NewGameTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="ds-new-game-"))
        self.addCleanup(shutil.rmtree, self.tmp, onerror=force_remove)
        (self.tmp / "gitconfig").write_text("", encoding="ascii")
        self.env = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=str(self.tmp / "gitconfig"),
            GIT_CONFIG_NOSYSTEM="1",
            XDG_CONFIG_HOME=str(self.tmp),
            GIT_AUTHOR_NAME="Test",
            GIT_AUTHOR_EMAIL="test@example.invalid",
            GIT_COMMITTER_NAME="Test",
            GIT_COMMITTER_EMAIL="test@example.invalid",
        )

    def ps(self, script, *args, env=None):
        result = subprocess.run(
            ["powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
             "-File", str(script), *map(str, args)],
            capture_output=True, env=env or self.env, timeout=60,
        )
        return result.returncode, (result.stdout + result.stderr).decode("utf-8", "replace")

    def git(self, root, *args):
        return subprocess.run(
            ["git", "-C", str(root), *args], capture_output=True, env=self.env, check=True
        ).stdout.decode("utf-8")

    def fake_build(self, root):
        (root / "game.nds").write_bytes(b"rom")
        out = root / ".ds-game-dev" / "build" / "out"
        out.mkdir(parents=True)
        (out / "game.buildinfo.json").write_text("{}", encoding="ascii")

    def test_refuses_inside_repo_and_non_empty_folder(self):
        outer = self.tmp / "outer"
        outer.mkdir()
        self.git(outer, "init", "-q")
        code, out = self.ps(NEW_GAME, "-ProjectPath", outer / "juego", "-Title", "Juego")
        self.assertEqual(code, 1, out)
        self.assertIn("otro repositorio", out)
        self.assertFalse((outer / "juego").exists())

        full = self.tmp / "full"
        full.mkdir()
        (full / "notas.txt").write_text("x", encoding="ascii")
        code, out = self.ps(NEW_GAME, "-ProjectPath", full, "-Title", "Juego")
        self.assertEqual(code, 1, out)
        self.assertIn("-Adopt", out)
        self.assertEqual([p.name for p in full.iterdir()], ["notas.txt"])

    def test_create_then_commit(self):
        game = self.tmp / "juego"
        code, out = self.ps(NEW_GAME, "-ProjectPath", game, "-Title", TITLE, "-Branch", "principal")
        self.assertEqual(code, 0, out)
        self.assertIn("DS_NEW_GAME=READY", out)

        config = json.loads((game / ".ds-game-dev" / "project.json").read_bytes().decode("utf-8"))
        self.assertEqual(config["title"], TITLE)
        self.assertEqual(config["romUploadName"], "el-ano-del-nandu-si.nds")
        self.assertEqual(config["bootCheck"], {"scenario": "scenarios/smoke.json"})
        self.assertEqual(config["bootReceipt"]["scenarios"], {"default": "scenarios/smoke.json"})
        self.assertIn("boot-receipt.ps1", config["bootReceipt"]["command"])
        main = (game / "source" / "main.c").read_text(encoding="ascii")
        self.assertIn('#define GAME_TITLE "El Ano del \\"Nandu\\" si\\?"', main)
        agents = (game / "AGENTS.md").read_text(encoding="utf-8")
        self.assertIn(TITLE, agents)
        self.assertIn("`principal`", agents)
        self.assertFalse((game / "LORE.md").exists())
        self.assertTrue((game / ".claude" / "settings.json").exists())
        for name, path in ((n, game / n) for n in snapshot(game)):
            data = path.read_bytes()
            self.assertNotIn(b"\r\n", data, name)
            self.assertFalse(data.startswith(b"\xef\xbb\xbf"), name)
            self.assertNotIn(b"{{", data, name)

        code, out = self.ps(CHECK_DOCS, "-ProjectPath", game)
        self.assertEqual(code, 0, out)
        self.assertIn("DS_DOCS=PASS", out)

        before = snapshot(game)
        code, out = self.ps(NEW_GAME, "-ProjectPath", game, "-Title", "Otro")
        self.assertEqual(code, 0, out)
        self.assertIn("creados=0", out)
        self.assertEqual(snapshot(game), before)

        code, out = self.ps(NEW_GAME, "-ProjectPath", game, "-Commit")
        self.assertEqual(code, 1, out)
        self.assertIn("falta la ROM", out)

        self.fake_build(game)
        secrets = [".env", ".env.local", "deploy.pem", "id_rsa", "credentials-dev.json", ".claude/settings.local.json", ".ds-game-dev/ftp.local.json"]
        for name in secrets + [".env.example"]:
            (game / name).write_text("x", encoding="ascii")
        # Ya preparado y readmitido por .gitignore: tampoco entra.
        with (game / ".gitignore").open("a", encoding="ascii", newline="") as f:
            f.write("!deploy.pem\n!.ds-game-dev/ftp.local.json\n")
        self.git(game, "add", "-f", "deploy.pem", ".ds-game-dev/ftp.local.json")
        # Un enlace a una carpeta de fuera, readmitido y ya preparado: ni entra ni se recorre.
        outside = self.tmp / "ajena"
        outside.mkdir()
        (outside / "ajeno.pem").write_bytes(b"x")
        subprocess.run(["cmd", "/c", "mklink", "/J", str(game / "enlace"), str(outside)], check=True, capture_output=True)
        self.addCleanup(lambda: os.path.lexists(game / "enlace") and os.rmdir(game / "enlace"))
        self.git(game, "add", "-f", "enlace")
        code, out = self.ps(NEW_GAME, "-ProjectPath", game, "-Commit")
        self.assertEqual(code, 0, out)
        self.assertIn("DS_NEW_GAME=COMMITTED commit=", out)
        tracked = self.git(game, "ls-files").splitlines()
        self.assertIn(".env.example", tracked)
        for name in secrets:
            self.assertNotIn(name, tracked)
            # Los ajustes locales ya los ignora la plantilla: no hace falta avisar.
            if name != ".claude/settings.local.json":
                self.assertIn("DS_SECRET " + name, out)
        self.assertIn("DS_LINK enlace ", out)
        self.assertFalse([name for name in tracked if name.startswith("enlace")])
        self.assertEqual((outside / "ajeno.pem").read_bytes(), b"x")
        os.rmdir(game / "enlace")
        self.assertEqual(self.git(game, "log", "--format=%s").strip(), "Arranque de " + TITLE)
        self.assertEqual(self.git(game, "branch", "--show-current").strip(), "principal")
        self.assertEqual(self.git(game, "status", "--porcelain").strip(), "?? .ds-game-dev/ftp.local.json\n?? deploy.pem")
        self.assertNotIn("game.nds", self.git(game, "ls-files"))

        code, out = self.ps(NEW_GAME, "-ProjectPath", game, "-Commit")
        self.assertEqual(code, 0, out)
        self.assertIn("DS_NEW_GAME=NOTHING", out)

    def test_check_docs_reports_problems(self):
        game = self.tmp / "juego"
        self.ps(NEW_GAME, "-ProjectPath", game, "-Title", "Juego")
        (game / "DESIGN.md").unlink()
        with (game / "STATUS.md").open("a", encoding="utf-8", newline="") as f:
            f.write("\n[roto](no-existe.md) {{X}}\n" + "palabra " * 2000)
            # Nada de esto es un fallo: codigo C, bloques de codigo y rutas de la maquina.
            f.write("\n{{0, 0}} {{ a }}\n```\n{{EN_BLOQUE}}\n```\n")
            f.write("[a](C:\\x\\y.md) [b](C:/x.md) [c](~/x.md) [d](100%.md) [e](a%zz.md)\n")
        code, out = self.ps(CHECK_DOCS, "-ProjectPath", game)
        self.assertEqual(code, 1, out)
        for text in ("doc=DESIGN.md falta", "tope de palabras", "{{X}}", "enlaces rotos: no-existe.md", "DS_DOCS=FAIL"):
            self.assertIn(text, out)
        for text in ("{{0", "EN_BLOQUE", "C:", "~/"):
            self.assertNotIn(text, out)
        self.assertIn("100%.md a%zz.md", out)

    def existing_project(self, name):
        root = self.tmp / name
        (root / "source").mkdir(parents=True)
        (root / "source" / "main.c").write_bytes(b"int main(void) { return 0; }\r\n")
        # Mismo nombre que una plantilla: no se toca.
        (root / "STATUS.md").write_bytes(b"# mio\r\n")
        (root / ".gitignore").write_bytes(b"*.nds\r\n")
        (root / "mijuego.nds").write_bytes(b"rom")
        return root

    def test_adopt_without_git(self):
        root = self.existing_project("viejo")
        before = snapshot(root)
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt")
        self.assertEqual(code, 0, out)
        self.assertIn("DS_ADOPT previos=4 cambiados=0", out)
        after = snapshot(root)
        self.assertEqual({k: after[k] for k in before}, before)
        self.assertNotIn("source/logic.c", after)
        config = json.loads((root / ".ds-game-dev" / "project.json").read_text(encoding="utf-8"))
        self.assertEqual((config["title"], config["rom"]), ("viejo", "mijuego.nds"))
        self.assertEqual(config["inbox"], {"board": "", "url": "", "mainBranch": "main", "blocked": []})
        self.assertEqual(self.git(root, "log", "--format=%s").strip(), "Estado previo a la adopcion")

        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt")
        self.assertIn("creados=0", out)
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Commit")
        self.assertEqual(code, 0, out)
        self.assertEqual(
            self.git(root, "log", "-1", "--format=%s").strip(),
            "Adopta la forma de trabajo comun: documentos y ayudantes",
        )
        self.assertEqual(self.git(root, "status", "--porcelain"), "")
        self.assertEqual({k: snapshot(root)[k] for k in before}, before)

    def test_adopt_with_git_keeps_history_and_pending_changes(self):
        root = self.existing_project("con-git")
        self.git(root, "init", "-q", "-b", "trunk")
        self.git(root, "add", "-A")
        self.git(root, "commit", "-qm", "antes")
        (root / "source" / "main.c").write_bytes(b"int main(void) { return 1; }\r\n")
        (root / "staged.txt").write_bytes(b"a medias")
        self.git(root, "add", "staged.txt")
        (root / ".env").write_bytes(b"CLAVE=1")
        before = snapshot(root)
        # Ni los worktrees, ni los restos de compilar, ni lo que cuelga de un junction cuentan.
        for folder in (".worktrees/otra", ".ds-game-dev/build"):
            (root / folder).mkdir(parents=True)
            (root / folder / "x.c").write_bytes(b"x")
        outside = self.tmp / "fuera"
        outside.mkdir()
        (outside / "ajeno.c").write_bytes(b"x")
        subprocess.run(["cmd", "/c", "mklink", "/J", str(root / "enlace"), str(outside)], check=True, capture_output=True)
        self.addCleanup(os.rmdir, root / "enlace")
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt", "-Story")
        self.assertEqual(code, 0, out)
        self.assertIn("DS_ADOPT previos=%d cambiados=0" % len(before), out)
        self.assertIn("DS_SECRET .env ", out)
        exclude = (root / ".git" / "info" / "exclude").read_text(encoding="utf-8").splitlines()
        for line in (".ds-game-dev/build/", ".ds-game-dev/ftp.local.json", "include/build_tag.h", "__pycache__/", "/.env"):
            self.assertIn(line, exclude)
        self.assertEqual(self.git(root, "log", "--format=%s").strip(), "antes")
        self.assertTrue((root / "LORE.md").exists())
        self.assertIn("`trunk`", (root / "AGENTS.md").read_text(encoding="utf-8"))

        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Commit")
        self.assertEqual(code, 0, out)
        saved = self.git(root, "show", "--name-only", "--format=", "HEAD").split()
        self.assertIn("AGENTS.md", saved)
        self.assertNotIn("staged.txt", saved)
        self.assertNotIn("source/main.c", saved)
        status = self.git(root, "status", "--porcelain").splitlines()
        self.assertIn(" M source/main.c", status)
        self.assertIn("A  staged.txt", status)
        self.assertEqual({k: snapshot(root)[k] for k in before}, before)

        # Ni HEAD desacoplado ni un proyecto nuevo sobre un historial ajeno.
        self.git(root, "checkout", "-q", "--detach")
        before = snapshot(root)
        for mode in ("-Adopt", "-Commit"):
            code, out = self.ps(NEW_GAME, "-ProjectPath", root, mode)
            self.assertEqual(code, 1, out)
            self.assertIn("HEAD desacoplado", out)
        self.assertEqual(snapshot(root), before)

    def test_new_mode_refuses_foreign_history(self):
        root = self.tmp / "clonado"
        root.mkdir()
        self.git(root, "init", "-q")
        self.git(root, "commit", "-q", "--allow-empty", "-m", "antes")
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Title", "Juego")
        self.assertEqual(code, 1, out)
        self.assertIn("-Adopt", out)
        self.assertEqual([p.name for p in root.iterdir()], [".git"])

    def test_adopt_leaves_no_git_when_the_first_save_fails(self):
        root = self.existing_project("sin-identidad")
        anonymous = {k: v for k, v in self.env.items() if not k.startswith(("GIT_AUTHOR", "GIT_COMMITTER"))}
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt", env=anonymous)
        self.assertEqual(code, 1, out)
        self.assertIn("identidad", out)
        self.assertFalse((root / ".git").exists())

        # Un hook que rechaza el commit.
        hooks = self.tmp / "hooks"
        hooks.mkdir()
        (hooks / "pre-commit").write_bytes(b"#!/bin/sh\nexit 1\n")
        config = self.tmp / "gitconfig"
        config.write_text("[core]\n\thooksPath = %s\n" % hooks.as_posix(), encoding="utf-8")
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt")
        self.assertEqual(code, 1, out)
        self.assertIn("git commit fallo", out)
        self.assertFalse((root / ".git").exists())

        # Con un .git que ya estaba no se borra; la identidad puede venir de includeIf.
        (self.tmp / "quien").write_text("[user]\n\tname = T\n\temail = t@example.invalid\n", encoding="ascii")
        config.write_text(
            '[includeIf "gitdir/i:**/sin-identidad/.git"]\n\tpath = %s\n' % (self.tmp / "quien").as_posix(),
            encoding="utf-8",
        )
        self.git(root, "init", "-q")
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt", env=anonymous)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.git(root, "log", "--format=%s").strip(), "Estado previo a la adopcion")

    def test_adopt_stops_on_big_file_with_accents(self):
        root = self.existing_project("grande")
        (root / "vídeo año.bin").write_bytes(bytes(2 * 1024 * 1024))
        env = dict(self.env, DS_NEW_GAME_MAX_MB="1")
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt", env=env)
        self.assertEqual(code, 1, out)
        self.assertIn("DS_BIG_FILE mb=2 v", out)
        self.assertFalse((root / ".git").exists())
        self.assertFalse((root / "AGENTS.md").exists())

        # Repetir sobre un git init del usuario: mismo control y el .git se queda.
        self.git(root, "init", "-q")
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt", env=env)
        self.assertEqual(code, 1, out)
        self.assertIn("DS_BIG_FILE", out)
        self.assertTrue((root / ".git").exists())

        # git lfs track y repetir: lo que va a LFS ya no cuenta ("cat" hace de filtro).
        self.git(root, "config", "filter.lfs.clean", "cat")
        (root / ".gitattributes").write_bytes(b"*.bin filter=lfs\n")
        code, out = self.ps(NEW_GAME, "-ProjectPath", root, "-Adopt", env=env)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.git(root, "log", "--format=%s").strip(), "Estado previo a la adopcion")

    def test_template_binaries_are_not_rewritten(self):
        skill = self.tmp / "skill"
        for folder in ("scripts", "references", "templates"):
            shutil.copytree(SKILL / folder, skill / folder)
        data = b"\x00\r\n\xff"
        (skill / "templates" / "project" / "icono.bin").write_bytes(data)
        code, out = self.ps(skill / "scripts" / "new-game.ps1", "-ProjectPath", self.tmp / "juego", "-Title", "Juego")
        self.assertEqual(code, 0, out)
        self.assertEqual((self.tmp / "juego" / "icono.bin").read_bytes(), data)


class ParallelSuite(unittest.TestSuite):
    """Casi todo es esperar a PowerShell y cada test usa su carpeta: van de cuatro en cuatro."""

    def run(self, result, debug=False):
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(lambda test: test(result), self))
        return result


def load_tests(loader, _tests, _pattern):
    return ParallelSuite(loader.loadTestsFromTestCase(NewGameTest))


if __name__ == "__main__":
    unittest.main()
