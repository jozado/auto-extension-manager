import test from "node:test"
import assert from "node:assert/strict"
import { execFileSync, spawnSync } from "node:child_process"
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs"
import { tmpdir } from "node:os"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

const REPO = join(dirname(fileURLToPath(import.meta.url)), "..")
const SCRIPT = join(REPO, "packaging/linux/extension-manager.sh")
const ID = "extension-manager@pepe.local"

const DEFAULT_POLICY = JSON.stringify(
  {
    policies: {
      DisableTelemetry: true,
      ExtensionSettings: {
        "uBlock0@raymondhill.net": { installation_mode: "normal_installed" },
      },
    },
  },
  null,
  4,
)

function makeXpi(dir, { signed = true } = {}) {
  const path = join(dir, `fake-${signed ? "ok" : "unsigned"}.xpi`)
  const py = `
import json, sys, zipfile
path, signed = sys.argv[1], sys.argv[2] == "1"
with zipfile.ZipFile(path, "w") as z:
    z.writestr("manifest.json", json.dumps({
        "version": "0.6.5.1",
        "browser_specific_settings": {"gecko": {"id": "extension-manager@pepe.local"}},
    }))
    if signed:
        z.writestr("META-INF/cose.sig", b"fake")
`
  execFileSync("python3", ["-c", py, path, signed ? "1" : "0"])
  return path
}

function addBrowser(root, relative, version, { policy = DEFAULT_POLICY, name = "Test", engine } = {}) {
  const dir = join(root, relative)
  mkdirSync(join(dir, "browser"), { recursive: true })
  mkdirSync(join(dir, "distribution"), { recursive: true })
  writeFileSync(join(dir, "application.ini"), `[App]\nName=${name}\nVersion=${version}\n`)
  if (engine) writeFileSync(join(dir, "platform.ini"), `[Build]\nMilestone=${engine}\n`)
  writeFileSync(join(dir, "browser/omni.ja"), "")
  if (policy !== null) {
    writeFileSync(join(dir, "distribution/policies.json"), policy)
  }
  return dir
}

function fixture(t, options = {}) {
  const root = mkdtempSync(join(tmpdir(), "em-installer-"))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  const dir = addBrowser(root, "usr/share/librewolf", options.version || "161.0", options)
  const xpi = makeXpi(root, options)
  return { root, dir, xpi, policy: join(dir, "distribution/policies.json") }
}

function run(root, args, env = {}) {
  return spawnSync("bash", [SCRIPT, "--root", root, ...args], {
    encoding: "utf8",
    env: { ...process.env, ...env },
  })
}

function addProfile(root, home, relative) {
  const profile = join(root, home, relative)
  const dir = join(profile, "extensions")
  mkdirSync(dir, { recursive: true })
  const xpi = join(dir, `${ID}.xpi`)
  writeFileSync(xpi, "fake")
  return { profile, xpi }
}

function readPolicy(path) {
  return JSON.parse(readFileSync(path, "utf8"))
}

function entryOf(path) {
  return readPolicy(path).policies.ExtensionSettings[ID]
}

test("instala sin perder los defaults y registra el estado", (t) => {
  const { root, xpi, policy } = fixture(t)
  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 0, result.stderr)

  const data = readPolicy(policy)
  assert.equal(data.policies.DisableTelemetry, true)
  assert.deepEqual(data.policies.ExtensionSettings["uBlock0@raymondhill.net"], {
    installation_mode: "normal_installed",
  })
  assert.equal(entryOf(policy).installation_mode, "normal_installed")
  assert.match(
    entryOf(policy).install_url,
    /usr\/local\/share\/extension-manager\/extension-manager-firefox\.xpi$/,
  )

  const state = JSON.parse(
    readFileSync(join(root, "usr/local/share/extension-manager/state.json"), "utf8"),
  )
  assert.equal(state.id, ID)
  assert.equal(state.targets.length, 1)
  assert.equal(state.targets[0].created, false)
  assert.equal(state.targets[0].diverted, false)
  assert.ok(existsSync(`${policy}.bak-extension-manager`))
})

test("es idempotente: repetir no duplica la entrada", (t) => {
  const { root, xpi, policy } = fixture(t)
  assert.equal(run(root, ["--xpi", xpi]).status, 0)
  assert.equal(run(root, ["--xpi", xpi]).status, 0)
  const settings = readPolicy(policy).policies.ExtensionSettings
  assert.deepEqual(Object.keys(settings).sort(), [
    ID,
    "uBlock0@raymondhill.net",
  ])
})

test("--check detecta la actualización que borró la entrada y --refresh la repone", (t) => {
  const { root, xpi, policy } = fixture(t)
  assert.equal(run(root, ["--xpi", xpi]).status, 0)

  const data = readPolicy(policy)
  delete data.policies.ExtensionSettings[ID]
  writeFileSync(policy, JSON.stringify(data, null, 4))

  const broken = run(root, ["--check"])
  assert.equal(broken.status, 1)
  assert.match(broken.stdout, /sin entrada/)

  assert.equal(run(root, ["--refresh"]).status, 0)
  assert.equal(run(root, ["--check"]).status, 0)
})

test("--uninstall quita la entrada y respeta el resto del fichero", (t) => {
  const { root, xpi, policy } = fixture(t)
  assert.equal(run(root, ["--xpi", xpi]).status, 0)
  assert.equal(run(root, ["--uninstall"]).status, 0)

  const data = readPolicy(policy)
  assert.equal(data.policies.ExtensionSettings[ID], undefined)
  assert.equal(data.policies.DisableTelemetry, true)
  assert.equal(
    existsSync(join(root, "usr/local/share/extension-manager/state.json")),
    false,
  )
})

test("crea el fichero de un navegador sin política y lo borra al desinstalar", (t) => {
  const { root, xpi } = fixture(t)
  const floorp = addBrowser(root, "opt/floorp", "141.0", { policy: null })
  const floorpPolicy = join(floorp, "distribution/policies.json")

  assert.equal(run(root, ["--xpi", xpi]).status, 0)
  assert.equal(entryOf(floorpPolicy).installation_mode, "normal_installed")

  assert.equal(run(root, ["--uninstall"]).status, 0)
  assert.equal(existsSync(floorpPolicy), false)
  assert.equal(existsSync(join(floorp, "distribution")), false)
})

test("un JSON roto aborta sin tocar el fichero", (t) => {
  const { root, xpi, policy } = fixture(t, { policy: "{roto" })
  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 1)
  assert.match(result.stderr, /JSON inválido/)
  assert.equal(readFileSync(policy, "utf8"), "{roto")
})

test("salta navegadores con motor anterior a 140", (t) => {
  const { root, xpi, policy } = fixture(t, { version: "128.0" })
  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 1)
  assert.match(result.stderr, /motor Gecko 128\.0.*140 o superior/)
  assert.equal(entryOf(policy), undefined)
})

test("usa la versión del motor (platform.ini), no la de la app", (t) => {
  const { root, xpi } = fixture(t)
  const floorp = addBrowser(root, "usr/lib/floorp", "12.21.2@160.0.1", {
    policy: null,
    name: "Floorp",
    engine: "160.0.1",
  })
  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 0, result.stderr)
  assert.equal(
    entryOf(join(floorp, "distribution/policies.json")).installation_mode,
    "normal_installed",
  )
})

test("salta un fork cuyo motor es anterior a 140 aunque la app parezca nueva", (t) => {
  const { root, xpi } = fixture(t)
  addBrowser(root, "usr/lib/floorp", "12.0", { policy: null, name: "Floorp", engine: "128.0" })
  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 0, result.stderr)
  assert.match(result.stderr, /Floorp usa el motor Gecko 128\.0/)
})

test("detecta un tarball extraído en un nivel de más", (t) => {
  const { root, xpi } = fixture(t)
  addBrowser(root, "opt/firefox/firefox", "141.0")
  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 0, result.stderr)
  assert.equal(
    entryOf(join(root, "opt/firefox/firefox/distribution/policies.json")).installation_mode,
    "normal_installed",
  )
})

test("no cuenta dos veces el enlace firefox -> floorp", (t) => {
  const { root, xpi } = fixture(t)
  const floorp = addBrowser(root, "usr/lib/floorp", "12.21.2", { policy: null, name: "Floorp", engine: "160.0.1" })
  symlinkSync("floorp", join(root, "usr/lib/floorp/firefox"))

  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 0, result.stderr)
  const state = JSON.parse(
    readFileSync(join(root, "usr/local/share/extension-manager/state.json"), "utf8"),
  )
  assert.deepEqual(
    state.targets.map((target) => target.policy).sort(),
    [
      join(root, "usr/share/librewolf/distribution/policies.json"),
      join(floorp, "distribution/policies.json"),
    ].sort(),
  )
})

test("si no hay navegadores nativos, explica Snap y Flatpak", (t) => {
  const root = mkdtempSync(join(tmpdir(), "em-installer-"))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  mkdirSync(join(root, "snap/firefox/current"), { recursive: true })
  const xpi = makeXpi(root)

  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 1)
  assert.match(result.stderr, /Snap o Flatpak/)
})

test("con /etc presente aborta, salvo con --system", (t) => {
  const { root, xpi } = fixture(t)
  const etcDir = join(root, "etc/firefox/policies")
  mkdirSync(etcDir, { recursive: true })
  const etcPolicy = join(etcDir, "policies.json")
  writeFileSync(etcPolicy, DEFAULT_POLICY)

  const refused = run(root, ["--xpi", xpi])
  assert.equal(refused.status, 1)
  assert.match(refused.stderr, /tiene prioridad/)

  assert.equal(run(root, ["--xpi", xpi, "--system"]).status, 0)
  assert.equal(entryOf(etcPolicy).installation_mode, "normal_installed")
})

test("rechaza un XPI sin firma", (t) => {
  const { root, xpi } = fixture(t, { signed: false })
  const result = run(root, ["--xpi", xpi])
  assert.equal(result.status, 1)
  assert.match(result.stderr, /no está firmado/)
})

test("el menú TUI arranca, muestra la comprobación y sale con q", (t) => {
  if (spawnSync("script", ["-V"]).status !== 0) {
    t.skip("script (util-linux) no disponible")
    return
  }
  const { root, xpi } = fixture(t)
  assert.equal(run(root, ["--xpi", xpi]).status, 0)

  const result = spawnSync(
    "script",
    ["-qec", `bash ${SCRIPT} --tui --root ${root} --xpi ${xpi}`, "/dev/null"],
    { input: "2\nqq", encoding: "utf8", timeout: 20000 },
  )
  assert.equal(result.status, 0, result.stderr)
  assert.match(result.stdout, /EXTENSION MANAGER/)
  assert.match(result.stdout, /Comprobación/)
})

test("--purge quita la copia del perfil si el navegador está cerrado", (t) => {
  const { root, xpi } = fixture(t)
  const home = "/home/tester"
  const { xpi: profileXpi } = addProfile(root, home, ".librewolf/abc.default")
  assert.equal(run(root, ["--xpi", xpi], { HOME: home }).status, 0)

  const result = run(root, ["--purge"], { HOME: home })
  assert.equal(result.status, 0, result.stderr)
  assert.equal(existsSync(profileXpi), false)
  assert.match(result.stdout, /Extensión quitada/)
})

test("--uninstall sin --purge deja la extensión en el perfil", (t) => {
  const { root, xpi } = fixture(t)
  const home = "/home/tester"
  const { xpi: profileXpi } = addProfile(root, home, ".librewolf/abc.default")
  assert.equal(run(root, ["--xpi", xpi], { HOME: home }).status, 0)

  const result = run(root, ["--uninstall"], { HOME: home })
  assert.equal(result.status, 0, result.stderr)
  assert.equal(existsSync(profileXpi), true)
  assert.match(result.stdout, /about:addons/)
})

test("--purge respeta un perfil con el navegador abierto", (t) => {
  const { root, xpi } = fixture(t)
  const home = "/home/tester"
  const { profile, xpi: profileXpi } = addProfile(root, home, ".librewolf/abc.default")
  symlinkSync(`127.0.0.1:+${process.pid}`, join(profile, "lock"))
  assert.equal(run(root, ["--xpi", xpi], { HOME: home }).status, 0)

  const result = run(root, ["--purge"], { HOME: home })
  assert.equal(result.status, 0, result.stderr)
  assert.equal(existsSync(profileXpi), true)
  assert.match(result.stderr, /navegador está abierto/)
  assert.match(result.stdout, /Cierra el navegador/)
})

test("la ayuda usa el visor con pie y sin paginador", (t) => {
  if (spawnSync("script", ["-V"]).status !== 0) {
    t.skip("script (util-linux) no disponible")
    return
  }
  const { root, xpi } = fixture(t)
  assert.equal(run(root, ["--xpi", xpi]).status, 0)

  const result = spawnSync(
    "script",
    ["-qec", `bash ${SCRIPT} --tui --root ${root} --xpi ${xpi}`, "/dev/null"],
    { input: "5Gqq", encoding: "utf8", timeout: 20000 },
  )
  assert.equal(result.status, 0, result.stderr)
  assert.match(result.stdout, /Ayuda y pasos siguientes/)
  assert.match(result.stdout, /QUÉ ES ESTO/)
  assert.match(result.stdout, /q volver/)
  assert.doesNotMatch(result.stdout, /\(END\)/)
})
