<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { withBase } from 'vitepress'

import vaultZh from '../../../../screenshots/promo-vault-zh.png'
import vaultEn from '../../../../screenshots/promo-vault-en.png'
import totpZh from '../../../../screenshots/promo-totp-zh.png'
import totpEn from '../../../../screenshots/promo-totp-en.png'
import genZh from '../../../../screenshots/promo-generator-zh.png'
import genEn from '../../../../screenshots/promo-generator-en.png'
import settingsZh from '../../../../screenshots/promo-settings-zh.png'
import settingsEn from '../../../../screenshots/promo-settings-en.png'

declare const __MOBILE_VERSION__: string

const props = defineProps<{
  lang: 'zh' | 'en'
}>()

const MOBILE_VERSION = __MOBILE_VERSION__
const MOBILE_DL = `https://github.com/NovanJex/SecureVault-Mobile/releases/download/${MOBILE_VERSION}`
const DESKTOP_SITE = 'https://novanjex.github.io/SecureVault/'

const isZh = computed(() => props.lang === 'zh')

type DetectedOS = 'harmony' | 'android' | 'ios' | 'other'
const detectedOS = ref<DetectedOS>('other')

onMounted(() => {
  if (typeof navigator === 'undefined') return
  const ua = navigator.userAgent || ''
  if (/OpenHarmony|HarmonyOS/i.test(ua)) {
    detectedOS.value = 'harmony'
  } else if (/Android/i.test(ua)) {
    detectedOS.value = 'android'
  } else if (/iPhone|iPad|iPod/i.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)) {
    detectedOS.value = 'ios'
  } else {
    detectedOS.value = 'other'
  }
})

const heroPrimaryCta = computed(() => {
  if (detectedOS.value === 'harmony') {
    return {
      label: isZh.value ? '下载 HarmonyOS 版' : 'Download for HarmonyOS',
      href: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_HarmonyOS_Unsigned.hap`,
      isDirect: true
    }
  }
  if (detectedOS.value === 'android') {
    return {
      label: isZh.value ? '下载 Android 版' : 'Download for Android',
      href: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_Android.apk`,
      isDirect: true
    }
  }
  if (detectedOS.value === 'ios') {
    return {
      label: isZh.value ? '下载 iOS 版' : 'Download for iOS',
      href: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_iOS_Unsigned.ipa`,
      isDirect: true
    }
  }
  return {
    label: isZh.value ? '下载手机版' : 'Download Mobile',
    href: '#downloads',
    isDirect: false
  }
})

function scrollToSection(id: string, e: MouseEvent) {
  const el = document.getElementById(id)
  if (!el) return
  e.preventDefault()
  el.scrollIntoView({ behavior: 'smooth', block: 'start' })
}

const copy = computed(() => {
  if (isZh.value) {
    return {
      brandName: '锁匣',
      brandSub: 'SecureVault · Mobile',
      navFeatures: '功能',
      navStory: '关于',
      navLangLabel: 'EN',
      navLangHref: withBase('/en/'),
      navDocsLabel: '指南',
      navDocsHref: withBase('/guide/download'),
      navCtaLabel: '免费下载',
      h1Line1: '免费开源、本地加密',
      h1Line2: '手机密码管理器。',
      lead: '不用注册账号，不上传官方服务器。为鸿蒙、Android 与 iOS 各自原生打造，把账号密码、银行卡和两步验证码安稳留在自己手机里。',
      ctaPrimary: '免费下载',
      ctaSecondary: '查看开源代码',
      githubUrl: 'https://github.com/NovanJex/SecureVault-Mobile',
      heroFootnote: '支持 HarmonyOS NEXT · Android · iOS · 永久免费无广告',
      imgs: {
        vault: vaultZh,
        totp: totpZh,
        gen: genZh,
        settings: settingsZh
      },
      chapters: [
        {
          id: 'vault',
          title: '不联网，也随时能翻出来。',
          body: '登录账号、银行卡、证件号码和私密笔记，全部加密存在手机本地。出门在地铁或飞机上没信号，照样能秒搜复制；误删会先留在回收站，改密码自动保留最近 5 次历史。',
          detail: '本地加密 · 文件夹与收藏 · 到期提醒',
          img: vaultZh,
          reverse: false
        },
        {
          id: 'totp',
          title: '验证码，不必再另装一个 App。',
          body: '扫一下二维码就能把两步验证码收进锁匣，30 秒倒计时清清楚楚，点一下直接复制。换新手机时跟着加密备份或网盘同步一起带走，再也不怕验证器丢失。',
          detail: '内置两步验证 · 原生扫码 · 随备份迁移',
          img: totpZh,
          reverse: true
        },
        {
          id: 'generator',
          title: '好密码随手生成，切出去自动防窥。',
          body: '注册新账号时顺手生成强密码或易记英文单词短语，自动避开容易看混的字母数字。平时切出应用画面立刻模糊上锁，默认禁止截屏和录屏，在外面查密码更安心。',
          detail: '本地随机生成 · 切后台自动模糊 · 防截屏录屏',
          img: genZh,
          reverse: false
        }
      ],
      platformsTitle: '三个系统，三套各自原生。',
      platformsSub: `点击对应按钮直接下载 ${MOBILE_VERSION} 安装包，全部由公开源码自动构建。`,
      platforms: [
        {
          os: 'Android',
          req: 'Android 8.0 及以上',
          desc: '接入系统安全芯片与指纹/面容快速解锁，正式签名安装包，下载后直接安装。',
          btn: `下载 APK`,
          url: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_Android.apk`
        },
        {
          os: 'HarmonyOS NEXT',
          req: 'HarmonyOS 5.0 及以上',
          desc: '纯血鸿蒙原生界面，系统硬件保护解锁密钥，直接调用系统扫码不多要权限。',
          btn: `下载 HAP`,
          url: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_HarmonyOS_Unsigned.hap`
        },
        {
          os: 'iOS',
          req: 'iOS 15.0 及以上',
          desc: 'Face ID / Touch ID 与系统钥匙串融合，上滑切应用瞬时原生毛玻璃遮挡。',
          btn: `下载 IPA`,
          url: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_iOS_Unsigned.ipa`
        }
      ],
      desktopNote: '也在电脑上使用？锁匣桌面端支持 Windows / macOS / Linux / 鸿蒙 PC，通过你自己的网盘或 NAS 就能与手机加密互通。',
      desktopLink: '访问桌面端官网',
      letterTitle: '为什么做锁匣',
      letterP1:
        '市面上的密码工具，要么按年订阅收费，要么必须把所有密码存进厂商服务器。我只是想在自己手机上用一款干净、离线、三端原生顺手的工具，于是写了锁匣，并把它作为公益开源项目分享出来。',
      letterP2:
        '不需要注册账号，没有广告和统计，数据始终留在你自己的设备或网盘里。',
      promises: [
        { k: '永久免费无广告', v: '公益开源项目，核心功能不设会员与内购。' },
        { k: '全部代码公开', v: '加密与同步逻辑完全透明，任何人可查验。' },
        { k: '数据自由带走', v: '支持 KeePass (.kdbx) 与加密备份随时迁移。' }
      ],
      footerTagline: '免费开源 · 本地加密 · 离线优先',
      footerLinks: [
        { label: '安装说明', href: withBase('/guide/download') },
        { label: '多端同步', href: withBase('/guide/webdav') },
        { label: '安全与隐私', href: withBase('/guide/security') },
        { label: '更新日志', href: withBase('/guide/changelog') }
      ]
    }
  }

  return {
    brandName: 'SecureVault',
    brandSub: 'Mobile',
    navFeatures: 'Features',
    navStory: 'About',
    navLangLabel: '中文',
    navLangHref: withBase('/'),
    navDocsLabel: 'Guide',
    navDocsHref: withBase('/en/guide/download'),
    navCtaLabel: 'Download',
    h1Line1: 'Free, open-source',
    h1Line2: 'mobile password manager.',
    lead: 'No accounts, no official cloud servers. Crafted natively for HarmonyOS NEXT, Android, and iOS so your logins, cards, and 2FA codes stay safely on your phone.',
    ctaPrimary: 'Download Free',
    ctaSecondary: 'View Source on GitHub',
    githubUrl: 'https://github.com/NovanJex/SecureVault-Mobile',
    heroFootnote: 'HarmonyOS NEXT · Android · iOS · Free forever, no ads',
    imgs: {
      vault: vaultEn,
      totp: totpEn,
      gen: genEn,
      settings: settingsEn
    },
    chapters: [
      {
        id: 'vault',
        title: 'Offline by default. Always within reach.',
        body: 'Logins, bank cards, IDs, and private notes stay encrypted locally on your device. Search and copy instantly even with no signal — deleted items rest in Trash, and password edits keep the last 5 versions.',
        detail: 'Local encryption · Folders & favorites · Expiry reminders',
        img: vaultEn,
        reverse: false
      },
      {
        id: 'totp',
        title: 'Two-factor codes, without a second app.',
        body: 'Scan a QR code to store 2FA tokens right beside your passwords, with a clear 30-second countdown and one-tap copy. Everything travels with your encrypted backup when you switch phones.',
        detail: 'Built-in 2FA · Native QR scan · Backed up with your vault',
        img: totpEn,
        reverse: true
      },
      {
        id: 'generator',
        title: 'Strong passwords on tap. Private in public.',
        body: 'Generate strong random passwords or memorable word passphrases locally, with ambiguous characters excluded. Switch apps and your vault blurs immediately, with screenshot blocking on by default.',
        detail: 'Local generation · Instant background blur · Screenshot blocking',
        img: genEn,
        reverse: false
      }
    ],
    platformsTitle: 'Three platforms. Three real native apps.',
    platformsSub: `Click to download ${MOBILE_VERSION} directly, built from public source.`,
    platforms: [
      {
        os: 'Android',
        req: 'Android 8.0+',
        desc: 'Hardware keystore protection, fast fingerprint or face unlock, and signed release APKs ready to install.',
        btn: 'Download APK',
        url: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_Android.apk`
      },
      {
        os: 'HarmonyOS NEXT',
        req: 'HarmonyOS 5.0+',
        desc: 'Native HarmonyOS interface with hardware key protection and system QR scanning without extra camera permissions.',
        btn: 'Download HAP',
        url: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_HarmonyOS_Unsigned.hap`
      },
      {
        os: 'iOS',
        req: 'iOS 15.0+',
        desc: 'Face ID / Touch ID paired with Keychain custody and native frosted blur in the app switcher.',
        btn: 'Download IPA',
        url: `${MOBILE_DL}/SecureVault_${MOBILE_VERSION}_iOS_Unsigned.ipa`
      }
    ],
    desktopNote: 'Also on desktop? SecureVault Desktop for Windows, macOS, Linux, and HarmonyOS PC shares the exact same encrypted vault format.',
    desktopLink: 'Desktop Website',
    letterTitle: 'Why SecureVault exists',
    letterP1:
      'Most password managers either charge recurring subscriptions or centralize everyone’s vaults on company servers. I simply wanted a clean, offline, genuinely native tool on my own phone — so I built SecureVault and made it open source.',
    letterP2:
      'No account signups, no ads, and no telemetry. Your passwords stay on your own device or private cloud.',
    promises: [
      { k: 'Free forever, no ads', v: 'An open-source project with no paywalls or subscriptions.' },
      { k: 'Fully auditable code', v: 'Core encryption and sync logic are completely public.' },
      { k: 'Zero lock-in', v: 'Export to KeePass (.kdbx) or encrypted backup anytime.' }
    ],
    footerTagline: 'Free & Open Source · Locally Encrypted · Offline-First',
    footerLinks: [
      { label: 'Install Guide', href: withBase('/en/guide/download') },
      { label: 'Sync Guide', href: withBase('/en/guide/webdav') },
      { label: 'Security & Privacy', href: withBase('/en/guide/security') },
      { label: 'Changelog', href: withBase('/en/guide/changelog') }
    ]
  }
})
</script>

<template>
  <div class="ed-home">
    <!-- Custom Centered 3-Column Mobile Product Navbar -->
    <header class="ed-nav">
      <div class="ed-wrap ed-nav-inner">
        <a class="ed-brand" :href="isZh ? withBase('/') : withBase('/en/')">
          <img :src="withBase('/logo.svg')" alt="" class="ed-brand-ico" />
          <span class="ed-brand-name">{{ copy.brandName }}</span>
          <span class="ed-brand-sub">{{ copy.brandSub }}</span>
        </a>

        <nav class="ed-nav-center" aria-label="Primary">
          <a href="#features" @click="scrollToSection('features', $event)">{{ copy.navFeatures }}</a>
          <a href="#about" @click="scrollToSection('about', $event)">{{ copy.navStory }}</a>
          <a :href="copy.navDocsHref">{{ copy.navDocsLabel }}</a>
        </nav>

        <div class="ed-nav-right">
          <a class="ed-nav-lang" :href="copy.navLangHref">{{ copy.navLangLabel }}</a>
          <a class="ed-nav-cta" href="#downloads" @click="scrollToSection('downloads', $event)">{{ copy.navCtaLabel }}</a>
        </div>
      </div>
    </header>

    <!-- Hero: Calm Editorial Typography + Clean Device Still-Life -->
    <section class="ed-hero">
      <div class="ed-wrap ed-hero-wrap">
        <div class="ed-hero-text">
          <h1>
            {{ copy.h1Line1 }}<br />
            {{ copy.h1Line2 }}
          </h1>
          <p class="ed-lead">{{ copy.lead }}</p>

          <div class="ed-hero-actions">
            <a
              class="ed-btn-primary"
              :href="heroPrimaryCta.href"
              @click="!heroPrimaryCta.isDirect && scrollToSection('downloads', $event)"
            >
              {{ heroPrimaryCta.label }}
            </a>
            <a class="ed-btn-secondary" :href="copy.githubUrl" target="_blank" rel="noreferrer">
              <svg class="ed-gh-ico" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                <path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/>
              </svg>
              <span>{{ copy.ctaSecondary }}</span>
            </a>
          </div>

          <p class="ed-footnote">{{ copy.heroFootnote }}</p>
        </div>

        <div class="ed-hero-visual" aria-hidden="true">
          <div class="ed-phone ed-phone-main">
            <img :src="copy.imgs.vault" alt="" />
          </div>
          <div class="ed-phone ed-phone-side">
            <img :src="copy.imgs.settings" alt="" />
          </div>
        </div>
      </div>
    </section>

    <!-- Editorial Chapters: Alternating Real Phone Stories -->
    <section id="features" class="ed-chapters">
      <div class="ed-wrap">
        <article
          v-for="ch in copy.chapters"
          :key="ch.id"
          :class="['ed-chapter', { reverse: ch.reverse }]"
        >
          <div class="ed-chapter-media">
            <div class="ed-phone ed-phone-story">
              <img :src="ch.img" :alt="ch.title" />
            </div>
          </div>

          <div class="ed-chapter-copy">
            <h2>{{ ch.title }}</h2>
            <p class="ed-chapter-body">{{ ch.body }}</p>
            <p class="ed-chapter-detail">{{ ch.detail }}</p>
          </div>
        </article>
      </div>
    </section>

    <!-- Swiss-Style Ruled Platform & Direct Download List -->
    <section id="downloads" class="ed-platforms">
      <div class="ed-wrap">
        <div class="ed-platforms-head">
          <h2>{{ copy.platformsTitle }}</h2>
          <p>{{ copy.platformsSub }}</p>
        </div>

        <div class="ed-rule-list">
          <div v-for="p in copy.platforms" :key="p.os" class="ed-rule-row">
            <div class="ed-rule-os">
              <strong>{{ p.os }}</strong>
              <span>{{ p.req }}</span>
            </div>
            <p class="ed-rule-desc">{{ p.desc }}</p>
            <div class="ed-rule-act">
              <a class="ed-dl-link" :href="p.url">{{ p.btn }}</a>
            </div>
          </div>
        </div>

        <div class="ed-desktop-note">
          <span>{{ copy.desktopNote }}</span>
          <a class="ed-desktop-btn" :href="DESKTOP_SITE" target="_blank" rel="noreferrer">{{ copy.desktopLink }}</a>
        </div>
      </div>
    </section>

    <!-- Human Note: Why SecureVault Exists -->
    <section id="about" class="ed-letter-sec">
      <div class="ed-wrap">
        <div class="ed-letter">
          <div class="ed-letter-main">
            <h2>{{ copy.letterTitle }}</h2>
            <p>{{ copy.letterP1 }}</p>
            <p>{{ copy.letterP2 }}</p>
          </div>

          <ul class="ed-letter-promises">
            <li v-for="item in copy.promises" :key="item.k">
              <strong>{{ item.k }}</strong>
              <span>{{ item.v }}</span>
            </li>
          </ul>
        </div>
      </div>
    </section>

    <!-- Dedicated Product Footer -->
    <footer class="ed-footer">
      <div class="ed-wrap ed-footer-inner">
        <div class="ed-footer-brand">
          <div class="ed-footer-logo">
            <img :src="withBase('/logo.svg')" alt="" class="ed-brand-ico" />
            <span class="ed-brand-name">{{ copy.brandName }}</span>
            <span class="ed-brand-sub">{{ copy.brandSub }}</span>
          </div>
          <p>{{ copy.footerTagline }} · Copyright © 2026 NovanJex</p>
        </div>

        <nav class="ed-footer-nav" aria-label="Footer">
          <a v-for="l in copy.footerLinks" :key="l.href" :href="l.href">{{ l.label }}</a>
        </nav>
      </div>
    </footer>
  </div>
</template>
