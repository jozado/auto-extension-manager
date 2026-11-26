export interface ExtensionRecord extends chrome.management.ExtensionInfo {
  recordUpdateTime: number
  installDate?: number
  updateDate?: number
  state?: "install" | "uninstall"
  /**
   * 图标缓存的来源。
   *
   * manifest：来自 management.ExtensionInfo.icons；amo：API oficial de AMO（requiere el permiso
   * opcional addons.mozilla.org）；fallback：管理 API 没有可读取的图标时，基于扩展名称生成；
   * custom：用户在管理页面手动选择，优先级最高且不随扩展版本变化被覆盖。该字段只在新版本
   * 缓存写入时产生，旧缓存没有该字段。
   */
  iconSource?: "manifest" | "amo" | "fallback" | "custom"
  /** 图标缓存格式版本；版本变化时在下次打开前台页面自动重取。 */
  iconCacheVersion?: number
  icon?: string
  // 扩展安装的渠道，通常就是 Chrome / Edge 两个应用商店
  channel?: "Chrome" | "Edge" | "Development"
  needUpdateIcon?: boolean
}
