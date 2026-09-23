/**
 * 解密后的 Vault 明文（对应用户整本笔记本）。
 *
 * 与 Flutter 端 lib/models/vault.dart / packages/host/lib/vault.mjs 字段一致。
 * 两个关键约束：
 *   1. categories 默认值就是 4 个默认类目，与 Flutter 完全一致，
 *      避免首次启动类目为空导致 Home 顶部栏位显示不出来。
 *   2. tombstones 仅用于软删除同步，鸿蒙 MVP 暂不参与云同步（我们用云
 *      智能体独立的对话接口做同步），这里只保留字段占位以便未来对齐。
 */

import { Entry, entryFromJson, entryToJson } from './Entry'

export const DEFAULT_CATEGORIES: string[] = ['工作', '生活', '学习', '个人']

export interface Vault {
  version: number
  entries: Entry[]
  categories: string[]
}

export function defaultVault(): Vault {
  return {
    version: 1,
    entries: [],
    categories: DEFAULT_CATEGORIES.slice()
  }
}

export function vaultFromJson(json: Record<string, Object> | undefined): Vault {
  if (!json) return defaultVault()
  const rawEntries = json['entries'] as Array<Record<string, Object>> | undefined
  const entries: Entry[] = rawEntries ? rawEntries.map(entryFromJson) : []
  const rawCategories = json['categories'] as Array<string> | undefined
  // 与 Flutter 端 Vault.fromJson 行为一致：
  //   - categories 字段缺失 → 落回默认 4 个
  //   - categories 是显式空数组 → 尊重用户主动清空
  const categories = rawCategories === undefined ? DEFAULT_CATEGORIES.slice() : rawCategories
  return {
    version: Number(json['version'] ?? 1),
    entries: entries,
    categories: categories
  }
}

export function vaultToJson(v: Vault): Record<string, Object> {
  return {
    'version': v.version,
    'entries': v.entries.map(entryToJson),
    'categories': v.categories
  }
}
