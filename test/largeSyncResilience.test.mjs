import assert from "node:assert/strict"
import test from "node:test"

import LZString from "lz-string"

// El módulo captura chrome.storage.sync al importarse, así que el doble de la
// API tiene que existir antes del import dinámico.
const state = new Map()
const ops = []
let removeGate = null

globalThis.chrome = {
  runtime: { lastError: undefined },
  storage: {
    sync: {
      QUOTA_BYTES: 102400,
      QUOTA_BYTES_PER_ITEM: 8192,
      MAX_ITEMS: 512,
      MAX_WRITE_OPERATIONS_PER_HOUR: 1800,
      MAX_WRITE_OPERATIONS_PER_MINUTE: 120,
      get(keys, callback) {
        const items = {}
        for (const key of keys ?? []) if (state.has(key)) items[key] = state.get(key)
        queueMicrotask(() => callback(items))
      },
      set(items, callback) {
        ops.push("set")
        for (const [key, value] of Object.entries(items)) state.set(key, value)
        queueMicrotask(() => callback())
      },
      remove(keys, callback) {
        ops.push("remove")
        const finish = () => {
          for (const key of keys ?? []) state.delete(key)
          callback()
        }
        queueMicrotask(() => (removeGate ? removeGate(finish) : finish()))
      }
    }
  }
}

const { default: largeSync } = await import("../src/storage/utils/LargeSyncStorage.js")

const chunk = (value) => LZString.compressToBase64(JSON.stringify(value))

test("reconstruct descarta solo la configuración con fragmentos perdidos", () => {
  const split = {
    "LS__setting.0": chunk({ darkMode: "auto" }),
    "LS__setting.meta": { key: "setting", min: 0, max: 1 },
    "LS__groups.0": "",
    "LS__groups.meta": { key: "groups", min: 0, max: 2 }
  }

  const restored = largeSync._core.reconstruct(split, ["setting", "groups"])

  assert.deepEqual(restored.setting, { darkMode: "auto" })
  assert.equal("groups" in restored, false)
})

test("split ignora valores undefined en lugar de escribir un fragmento vacío", () => {
  const split = largeSync._core.split({ groups: undefined, setting: { a: 1 } }, 8192)

  assert.deepEqual(Object.keys(split).sort(), ["LS__setting.0", "LS__setting.meta"])
})

test("set espera a que termine el remove antes de escribir", async () => {
  state.clear()
  ops.length = 0
  removeGate = (finish) => setTimeout(finish, 30)

  const order = []
  await new Promise((resolve, reject) => {
    largeSync.set({ setting: { a: 1 } }, (_items, error) => {
      if (error) reject(error)
      else resolve()
    })
    order.push("set-called")
  })

  assert.deepEqual(ops, ["remove", "set"])
  assert.equal(state.has("LS__setting.0"), true)
  removeGate = null
})

test("set devuelve el error de la API por el callback", async () => {
  state.clear()
  const originalSet = globalThis.chrome.storage.sync.set
  globalThis.chrome.storage.sync.set = (_items, callback) => {
    globalThis.chrome.runtime.lastError = { message: "QUOTA_BYTES quota exceeded" }
    queueMicrotask(() => {
      callback()
      globalThis.chrome.runtime.lastError = undefined
    })
  }

  const error = await new Promise((resolve) => {
    largeSync.set({ setting: { a: 1 } }, (_items, failure) => resolve(failure))
  })

  globalThis.chrome.storage.sync.set = originalSet
  assert.match(error.message, /QUOTA_BYTES/)
})
