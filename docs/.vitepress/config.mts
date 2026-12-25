import { execSync } from 'node:child_process'
import { defineConfig } from 'vitepress'

function resolveLatestVersion(): string {
  try {
    const out = execSync('git tag -l "v*" --sort=-v:refname', { encoding: 'utf8' }).trim()
    const latest = out.split(/\r?\n/).find((t) => /^v\d+\.\d+\.\d+/.test(t.trim()))
    if (latest) return latest.trim()
  } catch {
    // Fallback when git metadata is unavailable
  }
  return 'v1.0.3'
}

const LATEST_VERSION = resolveLatestVersion()
const BASE = '/SecureVault-Mobile/'
const SITE_ORIGIN = 'https://novanjex.github.io'
const SITE_URL = `${SITE_ORIGIN}${BASE}`
const OG_IMAGE = `${SITE_URL}og-cover.png`

const softwareJsonLd = {
  '@context': 'https://schema.org',
  '@type': 'SoftwareApplication',
  name: '锁匣 (SecureVault Mobile)',
  alternateName: ['锁匣', 'SecureVault Mobile', 'SecureVault'],
  applicationCategory: 'SecurityApplication',
  operatingSystem: 'HarmonyOS NEXT, Android 8.0+, iOS 15.0+',
  softwareVersion: LATEST_VERSION.replace(/^v/, ''),
  isAccessibleForFree: true,
  offers: {
    '@type': 'Offer',
    price: '0',
    priceCurrency: 'CNY'
  },
  license: 'https://opensource.org/licenses/MIT',
  url: SITE_URL,
  downloadUrl: 'https://github.com/NovanJex/SecureVault-Mobile/releases/latest',
  codeRepository: 'https://github.com/NovanJex/SecureVault-Mobile',
  sameAs: [
    'https://github.com/NovanJex/SecureVault-Mobile',
    'https://novanjex.github.io/SecureVault/'
  ],
  description:
    '免费开源的手机本地加密密码管理器，原生支持 HarmonyOS NEXT、Android 与 iOS。无需注册账号、无官方服务器，内置两步验证器（2FA）与强密码生成器，支持坚果云/NAS WebDAV 双向加密同步与 KeePass (.kdbx) 互通。',
  featureList: [
    '本地 AES-256-GCM 与 Argon2id 离线加密存储',
    'HarmonyOS NEXT / Android / iOS 三端纯原生应用',
    '内置两步验证器 (TOTP 2FA) 与原生扫码录入',
    '随机强密码与易记助记词本地生成器',
    '面容/指纹/手势应用锁、防截屏与切后台自动模糊',
    '支持坚果云、Nextcloud 与家庭 NAS WebDAV 加密同步',
    '兼容 KeePass (.kdbx)、Chrome/Safari CSV 与 Bitwarden 导入导出'
  ],
  author: {
    '@type': 'Person',
    name: 'NovanJex',
    url: 'https://github.com/NovanJex'
  }
}

export default defineConfig({
  base: BASE,
  cleanUrls: true,
  lastUpdated: true,

  vite: {
    define: {
      __MOBILE_VERSION__: JSON.stringify(LATEST_VERSION)
    }
  },

  sitemap: {
    hostname: SITE_URL
  },

  head: [
    ['meta', { name: 'google-site-verification', content: 'oPx82KEtfIKjN_Qig2tjmX1rewfpQSQECjsO_9ekY34' }],
    ['meta', { name: 'msvalidate.01', content: '6738C01B7FE04F73F3CDB99DC5F00A0F' }],
    ['link', { rel: 'icon', type: 'image/svg+xml', href: `${BASE}logo.svg` }],
    ['meta', { name: 'theme-color', content: '#5b4cf0' }],
    ['meta', { property: 'og:type', content: 'website' }],
    ['meta', { property: 'og:site_name', content: '锁匣 · SecureVault Mobile' }],
    ['meta', { property: 'og:image', content: OG_IMAGE }],
    ['meta', { name: 'twitter:card', content: 'summary_large_image' }],
    ['meta', { name: 'twitter:image', content: OG_IMAGE }],
    ['script', { type: 'application/ld+json' }, JSON.stringify(softwareJsonLd)]
  ],

  transformHead({ pageData }) {
    const rel = pageData.relativePath
      .replace(/(^|\/)index\.md$/, '$1')
      .replace(/\.md$/, '')

    const isEn = rel === 'en' || rel.startsWith('en/')
    const zhRel = isEn ? rel.replace(/^en\/?/, '') : rel
    const enRel = zhRel ? `en/${zhRel}` : 'en/'

    const canonicalUrl = `${SITE_URL}${rel}`
    const zhUrl = `${SITE_URL}${zhRel}`
    const enUrl = `${SITE_URL}${enRel}`

    const title = pageData.frontmatter.title || pageData.title || (isEn ? 'SecureVault Mobile' : '锁匣')
    const description =
      pageData.frontmatter.description ||
      pageData.description ||
      (isEn
        ? 'Free, open-source offline password manager built natively for HarmonyOS NEXT, Android, and iOS.'
        : '免费开源的手机离线密码管理器，原生支持鸿蒙、Android 与 iOS，本地加密存储，无账号无广告。')

    return [
      ['link', { rel: 'canonical', href: canonicalUrl }],
      ['link', { rel: 'alternate', hreflang: 'zh-CN', href: zhUrl }],
      ['link', { rel: 'alternate', hreflang: 'en', href: enUrl }],
      ['link', { rel: 'alternate', hreflang: 'x-default', href: zhUrl }],
      ['meta', { property: 'og:locale', content: isEn ? 'en_US' : 'zh_CN' }],
      ['meta', { property: 'og:url', content: canonicalUrl }],
      ['meta', { property: 'og:title', content: title }],
      ['meta', { property: 'og:description', content: description }],
      ['meta', { name: 'twitter:title', content: title }],
      ['meta', { name: 'twitter:description', content: description }]
    ]
  },

  themeConfig: {
    logo: '/logo.svg',
    search: {
      provider: 'local'
    },
    socialLinks: [
      { icon: 'github', link: 'https://github.com/NovanJex/SecureVault-Mobile' }
    ]
  },

  locales: {
    root: {
      label: '简体中文',
      lang: 'zh-CN',
      title: '锁匣',
      titleTemplate: ':title — 锁匣手机密码管理器',
      description: '免费开源的手机本地加密密码管理器，原生支持鸿蒙、Android 与 iOS。无需注册账号，内置两步验证码与密码生成器，支持网盘 WebDAV 同步与 KeePass 互通。',
      themeConfig: {
        siteTitle: '锁匣 · SecureVault',
        nav: [
          { text: '首页', link: '/' }
        ],
        sidebar: {
          '/guide/': [
            {
              text: '使用指南',
              items: [
                { text: '下载与安装', link: '/guide/download' },
                { text: '多端同步与数据迁移', link: '/guide/webdav' },
                { text: '安全与隐私', link: '/guide/security' },
                { text: '更新日志', link: '/guide/changelog' }
              ]
            }
          ]
        },
        outline: { label: '本页目录' },
        docFooter: { prev: '上一页', next: '下一页' },
        lastUpdated: { text: '最后更新' },
        darkModeSwitchLabel: '外观',
        sidebarMenuLabel: '菜单',
        returnToTopLabel: '返回顶部',
        footer: {
          message: '免费开源 · 本地加密 · 离线优先',
          copyright: 'Copyright © 2026 NovanJex · SecureVault Mobile'
        }
      }
    },
    en: {
      label: 'English',
      lang: 'en-US',
      link: '/en/',
      title: 'SecureVault Mobile',
      titleTemplate: ':title — SecureVault Mobile',
      description: 'Free, open-source offline password manager built natively for HarmonyOS NEXT, Android, and iOS. No accounts, no cloud servers, with built-in 2FA and WebDAV sync.',
      themeConfig: {
        siteTitle: 'SecureVault Mobile',
        nav: [
          { text: 'Home', link: '/en/' }
        ],
        sidebar: {
          '/en/guide/': [
            {
              text: 'Guide',
              items: [
                { text: 'Download & Install', link: '/en/guide/download' },
                { text: 'Multi-Device Sync', link: '/en/guide/webdav' },
                { text: 'Security & Privacy', link: '/en/guide/security' },
                { text: 'Changelog', link: '/en/guide/changelog' }
              ]
            }
          ]
        },
        footer: {
          message: 'Free & Open Source · Locally Encrypted · Offline-First',
          copyright: 'Copyright © 2026 NovanJex · SecureVault Mobile'
        }
      }
    }
  }
})
