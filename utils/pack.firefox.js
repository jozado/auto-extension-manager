// Empaqueta build/ como XPI instalable (Manifest en la raíz, sin source maps).
const { execSync } = require("child_process")
const path = require("path")

const root = path.join(__dirname, "..")
const out = path.join(root, "extension-manager-firefox.xpi")

execSync(`rm -f "${out}" && cd "${path.join(root, "build")}" && zip -qr "${out}" . -x "*.map"`, {
  stdio: "inherit"
})

console.log(`XPI: ${out}`)
