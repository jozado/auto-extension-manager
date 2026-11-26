import { validateIconFile } from "./extensionIconPolicy"
import { blobToDataUrl } from "./utils"

/** 64 px 足够覆盖 16–64 px 的列表、弹窗和规则视图，同时让本地缓存保持很小。 */
const ICON_SIZE = 64

/**
 * 把用户选择的图片转成 64x64 的 PNG Data URL（居中裁切，保持比例）。
 *
 * 只在具备 DOM 的页面调用：Options/Popup 可用 `createImageBitmap` 与
 * `OffscreenCanvas`。返回 Data URL 而不是 Blob URL，以便和自动图标一起长期
 * 保存在 IndexedDB 中。
 */
export const fileToIconDataUrl = async (file) => {
  validateIconFile(file)

  const bitmap = await createImageBitmap(file)
  try {
    const canvas = new OffscreenCanvas(ICON_SIZE, ICON_SIZE)
    const context = canvas.getContext("2d")
    if (!context) throw new Error("无法创建图标画布")

    const scale = Math.max(ICON_SIZE / bitmap.width, ICON_SIZE / bitmap.height)
    const width = bitmap.width * scale
    const height = bitmap.height * scale
    context.imageSmoothingQuality = "high"
    context.drawImage(bitmap, (ICON_SIZE - width) / 2, (ICON_SIZE - height) / 2, width, height)

    return await blobToDataUrl(await canvas.convertToBlob({ type: "image/png" }))
  } finally {
    bitmap.close?.()
  }
}
