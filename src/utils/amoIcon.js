import { pickAmoIconUrl } from "./extensionIconPolicy"
import { blobToDataUrl } from "./utils"

const AMO_ORIGINS = ["https://addons.mozilla.org/*"]
const AMO_API = "https://addons.mozilla.org/api/v5/addons/addon/"

const permissionsApi = () => globalThis.browser?.permissions ?? globalThis.chrome?.permissions

/** Firefox 的 chrome.* 不 devuelve promesas, browser.* sí; se usa el que exista. */
export const hasAmoIconPermission = async () => {
  const api = permissionsApi()
  if (!api?.contains) return false
  try {
    return Boolean(await api.contains({ origins: AMO_ORIGINS }))
  } catch {
    return false
  }
}

/** Debe llamarse dentro del gesto del usuario: solo así permite pedir el permiso opcional. */
export const requestAmoIconPermission = async () => {
  const api = permissionsApi()
  if (!api?.request) return false
  try {
    return Boolean(await api.request({ origins: AMO_ORIGINS }))
  } catch {
    return false
  }
}

/**
 * Pide la ficha del addon a AMO y devuelve su icono como Data URL.
 *
 * Devuelve "" sin permiso, si el addon es unlisted (401: la API exige autenticación) o si el
 * GUID no está en AMO (404). Nunca lanza: el llamador siempre tiene el fallback de iniciales.
 */
export const fetchAmoIconDataUrl = async (id) => {
  if (!id || !(await hasAmoIconPermission())) return ""

  try {
    const response = await fetch(`${AMO_API}${encodeURIComponent(id)}/`, {
      headers: { Accept: "application/json" }
    })
    if (!response.ok) return ""

    const iconUrl = pickAmoIconUrl(await response.json())
    if (!iconUrl) return ""

    const image = await fetch(iconUrl)
    if (!image.ok) return ""

    return await blobToDataUrl(await image.blob())
  } catch {
    return ""
  }
}
