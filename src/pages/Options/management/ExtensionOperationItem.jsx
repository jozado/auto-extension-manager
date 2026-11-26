import React, { memo, useRef, useState } from "react"

import {
  DeleteOutlined,
  HomeOutlined,
  LoadingOutlined,
  PictureOutlined,
  SettingOutlined,
  UndoOutlined
} from "@ant-design/icons"
import { Popconfirm, Space, Switch, Tooltip, message } from "antd"
import classNames from "classnames"
import styled from "styled-components"

import { ExtensionRepo } from ".../pages/Background/extension/ExtensionRepo"
import { isFirefoxPackage } from ".../utils/channelHelper"
import { fileToIconDataUrl } from ".../utils/customIcon"
import { getHomepageUrl, uninstallExtension } from ".../utils/extensionHelper"
import { buildTextIconDataUrl, EXTENSION_ICON_CACHE_VERSION } from ".../utils/extensionIconPolicy"
import { getLang } from ".../utils/utils"

const ExtensionOperationItem = memo(({ record, options, onIconChanged }) => {
  const [messageApi, contextHolder] = message.useMessage()
  const [itemEnable, setItemEnable] = useState(record.enabled)
  const [iconBusy, setIconBusy] = useState(false)
  const iconInputRef = useRef()

  /**
   * 启用与禁用扩展
   */
  const onSwitchChange = async (checked, item) => {
    await chrome.management.setEnabled(item.id, checked)
    setItemEnable(checked)
    item.enabled = checked
  }

  /**
   * 打开扩展设置页面
   */
  const handleSettingButtonClick = (e, item) => {
    e.stopPropagation()
    if (item.optionsUrl) {
      if (!item.enabled) {
        messageApi.info(getLang("extension_not_enable"))
        return
      }
      chrome.tabs.create({ url: item.optionsUrl })
    }
  }

  /**
   * 打开扩展主页
   */
  const handleHomeButtonClick = (e, item) => {
    e.stopPropagation()
    const url = getHomepageUrl(item, options.setting.isHomeLinkToStore)
    if (url) {
      chrome.tabs.create({ url })
    }
  }

  /**
   * 删除扩展
   */
  const confirmDeleteExtension = (e, item) => {
    e.stopPropagation()
    uninstallExtension(item.id)
  }

  /**
   * 选择本地图片作为该扩展的图标（仅保存在本机 IndexedDB）
   */
  const handleIconButtonClick = (e) => {
    e.stopPropagation()
    iconInputRef.current?.click()
  }

  const handleIconFileChange = async (e, item) => {
    const file = e.target.files?.[0]
    // 清空 value，允许再次选择同一个文件。
    e.target.value = ""
    if (!file) return

    setIconBusy(true)
    try {
      const icon = await fileToIconDataUrl(file)
      await new ExtensionRepo().set({
        ...item,
        icon,
        iconSource: "custom",
        iconCacheVersion: EXTENSION_ICON_CACHE_VERSION
      })
      item.icon = icon
      item.iconSource = "custom"
      onIconChanged?.(item.id, icon, "custom")
      messageApi.success(getLang("management_icon_updated"))
    } catch {
      messageApi.error(getLang("management_icon_update_failed"))
    } finally {
      setIconBusy(false)
    }
  }

  /**
   * 恢复自动图标：丢弃手动记录，下次打开页面时按 manifest/文字图标重建。
   */
  const handleIconRestore = async (e, item) => {
    e.stopPropagation()
    try {
      await new ExtensionRepo().remove(item.id)
      const icon = buildTextIconDataUrl(item.name)
      item.icon = icon
      item.iconSource = "fallback"
      onIconChanged?.(item.id, icon, "fallback")
    } catch {
      messageApi.error(getLang("management_icon_update_failed"))
    }
  }

  return (
    <Style onClick={(e) => e.stopPropagation()}>
      {contextHolder}

      <Switch
        size="small"
        checked={itemEnable}
        onClick={(e) => e.stopPropagation()}
        onChange={(e) => onSwitchChange(e, record)}></Switch>

      <Space
        className={classNames({
          "operation-menu-item-disabled": !record.optionsUrl,
          "operation-menu-item": record.optionsUrl
        })}
        onClick={(e) => handleSettingButtonClick(e, record)}>
        <SettingOutlined />
      </Space>

      <Tooltip title={getLang("management_change_icon")}>
        <Space className="operation-menu-item" onClick={handleIconButtonClick}>
          {iconBusy ? <LoadingOutlined /> : <PictureOutlined />}
        </Space>
      </Tooltip>

      {record.iconSource === "custom" && (
        <Tooltip title={getLang("management_restore_icon")}>
          <Space className="operation-menu-item" onClick={(e) => handleIconRestore(e, record)}>
            <UndoOutlined />
          </Space>
        </Tooltip>
      )}

      <input
        ref={iconInputRef}
        type="file"
        accept="image/png,image/jpeg,image/webp,image/gif"
        hidden
        onChange={(e) => handleIconFileChange(e, record)}
      />

      {/* <Popconfirm
        title={getLang("remove_extension")}
        description={getLang("remove_extension_confirm", record.shortName)}
        onConfirm={(e) => confirmDeleteExtension(e, record)}
        okText="Yes"
        cancelText="Cancel">
        <Space className="operation-menu-item">
          <DeleteOutlined />
        </Space>
      </Popconfirm> */}

      {/* Firefox no permite desinstalar desde otra extensión. */}
      {!isFirefoxPackage() && (
        <Space className="operation-menu-item" onClick={(e) => confirmDeleteExtension(e, record)}>
          <DeleteOutlined />
        </Space>
      )}

      <Space
        className={classNames({
          "operation-menu-item-disabled": !record.homepageUrl,
          "operation-menu-item": record.homepageUrl
        })}
        onClick={(e) => handleHomeButtonClick(e, record)}>
        <HomeOutlined />
      </Space>
    </Style>
  )
})

export default ExtensionOperationItem

const Style = styled.span`
  display: flex;
  align-items: center;

  .operation-menu-item-disabled {
    color: ${(props) => props.theme.fg5};
    margin-left: 16px;
    font-size: 14px;
    transform: scale(1.4);
  }

  .operation-menu-item {
    margin-left: 16px;
    font-size: 14px;
    transform: scale(1.4);

    &:hover {
      transform: scale(1.6);
      color: ${(props) => props.theme.nav_link};
      text-shadow: none;
    }
  }
`
