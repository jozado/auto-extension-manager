import assert from "node:assert/strict"
import test from "node:test"

import {
  ACCEPTED_ICON_TYPES,
  EXTENSION_ICON_CACHE_VERSION,
  MAX_ICON_FILE_BYTES,
  buildTextIconDataUrl,
  getManifestIconCandidates,
  pickAmoIconUrl,
  shouldRefreshExtensionIcon,
  validateIconFile
} from "../src/utils/extensionIconPolicy.ts"

test("old icon caches are refreshed once after the cache format upgrade", () => {
  assert.equal(
    shouldRefreshExtensionIcon({
      icon: "data:image/png;base64,old",
      version: "1.0"
    }),
    true
  )

  assert.equal(
    shouldRefreshExtensionIcon({
      icon: "data:image/png;base64,current",
      iconSource: "manifest",
      iconCacheVersion: EXTENSION_ICON_CACHE_VERSION,
      version: "1.0"
    }),
    false
  )

  assert.equal(
    shouldRefreshExtensionIcon({
      icon: "data:image/png;base64,old-favicon",
      iconSource: "favicon",
      iconCacheVersion: 2,
      version: "1.0"
    }),
    true
  )
})

test("force and installed extension version changes refresh current caches", () => {
  const record = {
    icon: "data:image/png;base64,current",
    iconSource: "manifest",
    iconCacheVersion: EXTENSION_ICON_CACHE_VERSION,
    version: "1.0"
  }

  assert.equal(shouldRefreshExtensionIcon(record, true, "1.0"), true)
  assert.equal(shouldRefreshExtensionIcon(record, false, "2.0"), true)
  assert.equal(shouldRefreshExtensionIcon(record, false, "1.0"), false)
  assert.equal(shouldRefreshExtensionIcon({ ...record, state: "uninstall" }, false, "1.0"), true)
})

test("manifest icon candidates prefer the smallest sufficient size then smaller fallbacks", () => {
  const extension = {
    icons: [
      { size: 16, url: "16.png" },
      { size: 256, url: "256.png" },
      { size: 48, url: "48.png" },
      { size: 128, url: "128.png" }
    ]
  }

  assert.deepEqual(getManifestIconCandidates(extension, 64), [
    "128.png",
    "256.png",
    "48.png",
    "16.png"
  ])
  assert.deepEqual(getManifestIconCandidates({ name: "action-only" }, 128), [])
})

test("text fallback is a stable SVG data URL and supports unicode names", () => {
  const first = buildTextIconDataUrl("  标签管理器")
  const second = buildTextIconDataUrl("  标签管理器")

  assert.equal(first, second)
  assert.match(first, /^data:image\/svg\+xml;charset=utf-8,/)
  assert.match(decodeURIComponent(first), />标<\/text>/)
  assert.equal(buildTextIconDataUrl(""), "")
})

test("a user-selected icon survives version changes and forced rebuilds", () => {
  const custom = {
    icon: "data:image/png;base64,custom",
    iconSource: "custom",
    iconCacheVersion: EXTENSION_ICON_CACHE_VERSION,
    version: "1.0"
  }

  assert.equal(shouldRefreshExtensionIcon(custom, false, "2.0"), false)
  assert.equal(shouldRefreshExtensionIcon(custom, true, "1.0"), false)
  // 卸载后的记录仍然清理，避免列表长期显示已删除扩展的图标。
  assert.equal(shouldRefreshExtensionIcon({ ...custom, state: "uninstall" }, false, "1.0"), true)
  // 没有图标的自定义记录按普通缺失处理。
  assert.equal(shouldRefreshExtensionIcon({ ...custom, icon: "" }, false, "1.0"), true)
})

test("AMO icon URLs are accepted only from the official addons host", () => {
  assert.equal(
    pickAmoIconUrl({
      icon_url: "https://addons.mozilla.org/user-media/addon_icons/607/607454-64.png?modified=x"
    }),
    "https://addons.mozilla.org/user-media/addon_icons/607/607454-64.png?modified=x"
  )
  assert.equal(pickAmoIconUrl({ icon_url: "https://evil.example.com/icon.png" }), "")
  assert.equal(pickAmoIconUrl({ icon_url: "http://addons.mozilla.org/icon.png" }), "")
  assert.equal(pickAmoIconUrl({ icon_url: "" }), "")
  assert.equal(pickAmoIconUrl({}), "")
  assert.equal(pickAmoIconUrl(null), "")
})

test("icon files are validated before decoding", () => {
  assert.equal(validateIconFile({ type: "image/png", size: 1024 }).type, "image/png")
  assert.equal(ACCEPTED_ICON_TYPES.includes("image/svg+xml"), false)
  assert.throws(() => validateIconFile(null), /未选择/)
  assert.throws(() => validateIconFile({ type: "image/svg+xml", size: 1024 }), /不支持的图标格式/)
  assert.throws(
    () => validateIconFile({ type: "image/png", size: MAX_ICON_FILE_BYTES + 1 }),
    /超过 2 MB/
  )
})
