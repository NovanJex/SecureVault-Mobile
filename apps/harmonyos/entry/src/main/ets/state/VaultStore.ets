import { promptAction } from '@kit.ArkUI';
import { ToastHud, ToastLevel } from '../components/ToastHud';
import { fileIo } from '@kit.CoreFileKit';
import { RustCoreBridge } from '../bridge/RustCoreBridge';
import { t, tf } from '../i18n/AppI18n';
import { SecurityService, UpdateCheckResult } from '../services/SecurityService';
import { MOBILE_RELEASES_API_URL, MOBILE_REPO_URL } from '../components/UiTheme';
import {
  ALL_FOLDER_FILTER,
  AppScreen,
  AutoLockOption,
  DEFAULT_FOLDER,
  evaluatePasswordStrength,
  formatUpdatedAt,
  HomeTab,
  ImportParseResult,
  ImportSourceKey,
  ImportStrategy,
  ItemType,
  KdfType,
  MergeConflict,
  MergeStats,
  normalizeFolderName,
  ParsedOtpUri,
  PasswordHistoryEntry,
  StandaloneTotp,
  ThemeMode,
  ThemePreference,
  VaultFolder,
  VaultItem,
  WebDavSnapshot,
  WebDavStat,
  WebDavStoredConfig
} from '../models/VaultModels';

interface LocalMeta {
  hasVault: boolean;
  saltB64: string;
  kdfType?: KdfType;
  requireUnlock: boolean;
  bioFaceOn: boolean;
  bioFingerOn: boolean;
  gestureOn: boolean;
  gesturePattern: string;
  gestureFailCount?: number;
  autoLock: AutoLockOption;
  privacyMask: boolean;
  theme: ThemeMode;
  themePref?: ThemePreference;
  navStyle?: 'classic' | 'floating';
  webdavConfigured: boolean;
  webdavAutoSync?: boolean;
  webdavLastSync?: string;
  webdavUrl?: string;
  webdavUser?: string;
  webdavLocalDirty?: boolean;
  webdavSnapshot?: WebDavSnapshot;
  cachedKeyB64: string;
  wrappedKeyB64?: string;
  bioWrappedKeyB64?: string;
  lastUpdateCheckAt?: number;
  latestReleaseVersion?: string;
  latestReleaseUrl?: string;
}

interface DecryptAttempt {
  keyB64: string;
  plain: string;
  kdf: KdfType;
}

interface ParsedVaultFile {
  salt: string;
  cipher: string;
  isLegacy: boolean;
}

interface PendingWebDavOnboarding {
  url: string;
  username: string;
  password: string;
}

function copyRecord(src: Record<string, Object>): Record<string, Object> {
  const out: Record<string, Object> = {};
  const keys = Object.keys(src);
  for (let i = 0; i < keys.length; i++) {
    const k = keys[i];
    out[k] = src[k];
  }
  return out;
}

function asStr(rec: Record<string, Object>, key: string): string {
  const v = rec[key];
  return typeof v === 'string' ? v : '';
}

function asOptStr(rec: Record<string, Object>, key: string): string | undefined {
  const v = rec[key];
  return typeof v === 'string' && v.length > 0 ? v : undefined;
}

function asBool(rec: Record<string, Object>, key: string): boolean {
  const v = rec[key];
  return typeof v === 'boolean' ? v : false;
}

function normalizeItemType(raw: string): ItemType {
  if (raw === 'card' || raw === 'note' || raw === 'identity') {
    return raw;
  }
  return 'login';
}

export function normalizeWebDavUrlPreview(raw: string): string {
  const u = raw.trim();
  if (u.length === 0) {
    return '';
  }
  if (u.endsWith('/')) {
    return `${u}vault.enc`;
  }
  const schemeIdx = u.indexOf('://');
  const after = schemeIdx >= 0 ? u.slice(schemeIdx + 3) : u;
  const idx = after.lastIndexOf('/');
  if (idx === -1) {
    return `${u}/vault.enc`;
  }
  const last = after.slice(idx + 1);
  if (last.length === 0) {
    return `${u}vault.enc`;
  }
  return last.includes('.') ? u : `${u}/vault.enc`;
}

export function extractUrlHost(raw: string): string {
  const u = raw.trim();
  const schemeIdx = u.indexOf('://');
  if (schemeIdx < 0) {
    return '';
  }
  const rest = u.slice(schemeIdx + 3);
  const slashIdx = rest.indexOf('/');
  return slashIdx >= 0 ? rest.slice(0, slashIdx) : rest;
}

export function isValidWebDavUrl(raw: string): boolean {
  const u = raw.trim();
  if (u.length === 0) {
    return false;
  }
  const lower = u.toLowerCase();
  if (lower.startsWith('https://')) {
    const rest = u.slice(8);
    const slashIdx = rest.indexOf('/');
    const authority = slashIdx >= 0 ? rest.slice(0, slashIdx) : rest;
    return authority.length > 0 && !authority.includes('@');
  }
  if (lower.startsWith('http://')) {
    const rest = lower.slice(7);
    const slashIdx = rest.indexOf('/');
    const authority = slashIdx >= 0 ? rest.slice(0, slashIdx) : rest;
    if (authority.includes('@')) {
      return false;
    }
    const hostOnly = authority.startsWith('[')
      ? (authority.indexOf(']') >= 0 ? authority.slice(0, authority.indexOf(']') + 1) : authority)
      : authority.split(':')[0];
    return hostOnly === 'localhost' || hostOnly === '127.0.0.1' || hostOnly === '[::1]';
  }
  return false;
}

@ObservedV2
export class VaultStore {
  @Trace screen: AppScreen = 'onboarding';
  @Trace hasVault: boolean = false;
  @Trace activeTab: HomeTab = 'vault';
  @Trace items: VaultItem[] = [];
  @Trace folders: string[] = [];
  @Trace standaloneTotps: StandaloneTotp[] = [];

  @Trace activeCat: string = 'all';
  @Trace activeFolder: string = ALL_FOLDER_FILTER;
  @Trace searchQuery: string = '';
  @Trace totpSearch: string = '';

  @Trace requireUnlock: boolean = false;
  @Trace bioFaceOn: boolean = false;
  @Trace bioFingerOn: boolean = false;
  @Trace gestureOn: boolean = false;
  @Trace gesturePattern: string = '';
  @Trace gestureFailCount: number = 0;
  @Trace autoLock: AutoLockOption = '5 分钟';
  @Trace privacyMask: boolean = true;
  @Trace showPrivacyOverlay: boolean = false;
  @Trace theme: ThemeMode = 'light';
  @Trace themePreference: ThemePreference = 'system';
  @Trace navStyle: 'classic' | 'floating' = 'classic';
  @Trace latestReleaseVersion: string = '';
  @Trace latestReleaseUrl: string = '';
  private lastUpdateCheckAt: number = 0;
  private updateCheckInFlight: boolean = false;
  private systemIsDark: boolean = false;

  // WebDAV reactive state
  @Trace webdavConfigured: boolean = false;
  @Trace webdavAutoSync: boolean = true;
  @Trace webdavLastSync: string = '';
  @Trace webdavUrl: string = '';
  @Trace webdavUser: string = '';
  @Trace webdavSyncing: boolean = false;
  @Trace showWebDavConflict: boolean = false;
  @Trace pendingMergeConflicts: MergeConflict[] = [];
  @Trace showRemotePwdPrompt: boolean = false;

  // Generator history per mode (max 6 each)
  @Trace genRandomHistory: string[] = [];
  @Trace genBip39History: string[] = [];

  // Toast HUD (legacy fields kept inactive; native promptAction.showToast is used)
  @Trace toastMsg: string = '';
  @Trace toastIsWarn: boolean = false;
  @Trace toastVisible: boolean = false;

  private dataDir: string = '';
  private cacheDir: string = '';
  private masterKeyB64: string = '';
  private wrappedKeyB64: string = '';
  private bioWrappedKeyB64: string = '';
  private keyWrapInFlight: boolean = false;
  private bioHuksUnsupported: boolean = false;
  private saltB64: string = '';
  private kdfType: KdfType = 'argon2id';
  private folderRecords: VaultFolder[] = [];
  private extraPayloadFields: Record<string, Object> = {};
  private tombstones: Record<string, string> = {};
  private pendingMergedJson: string = '';
  private webdavLocalDirty: boolean = false;
  private webdavSnapshot: WebDavSnapshot = { etag: '', lastModified: '', size: 0 };
  private syncDebounceTimer: number = -1;

  // Pending remote download when salt differs or onboarding restore
  private pendingRemoteContent: string = '';
  private pendingRemoteStat: WebDavStat | null = null;
  private pendingRemoteMergeNeeded: boolean = false;
  private pendingOnboardingWebDav: PendingWebDavOnboarding | null = null;

  private sanitizeReleaseUrl(raw: string): string {
    const fallback = `${MOBILE_REPO_URL}/releases`;
    const trimmed = raw.trim();
    return trimmed.startsWith(`${MOBILE_REPO_URL}/`) ? trimmed : fallback;
  }

  private sweepTempFiles(): void {
    const dirs: string[] = [];
    if (this.cacheDir.length > 0) {
      dirs.push(this.cacheDir);
    }
    if (this.dataDir.length > 0 && this.dataDir !== this.cacheDir) {
      dirs.push(this.dataDir);
    }
    for (let i = 0; i < dirs.length; i++) {
      const dir = dirs[i];
      try {
        const names: string[] = fileIo.listFileSync(dir);
        for (let j = 0; j < names.length; j++) {
          const name = names[j];
          if (
            name.startsWith('import_tmp_') ||
            name.startsWith('keyfile_tmp_') ||
            name.startsWith('totp_import_') ||
            name.startsWith('SecureVault_')
          ) {
            SecurityService.deleteTempFile(`${dir}/${name}`);
          }
        }
      } catch (_) {
        // Ignore directory listing errors
      }
    }
  }

  init(filesDir: string, cacheDir: string = ''): void {
    this.dataDir = filesDir;
    this.cacheDir = cacheDir.length > 0 ? cacheDir : filesDir;
    this.sweepTempFiles();
    const meta = this.readMeta();
    if (!meta || !meta.hasVault) {
      this.hasVault = false;
      this.screen = 'onboarding';
      this.applyResolvedTheme();
      return;
    }
    this.saltB64 = meta.saltB64;
    this.hasVault = this.saltB64.length > 0;
    this.wrappedKeyB64 = meta.wrappedKeyB64 ?? '';
    this.bioWrappedKeyB64 = meta.bioWrappedKeyB64 ?? '';
    this.kdfType = meta.kdfType ?? 'argon2id';
    this.requireUnlock = meta.requireUnlock;
    this.bioFaceOn = meta.bioFaceOn;
    this.bioFingerOn = meta.bioFingerOn;
    this.gestureOn = meta.gestureOn;
    this.gesturePattern = meta.gesturePattern;
    this.gestureFailCount = typeof meta.gestureFailCount === 'number' ? meta.gestureFailCount : 0;
    if (this.gesturePattern.length >= 4 && !SecurityService.isHashedGesturePattern(this.gesturePattern)) {
      try {
        this.gesturePattern = SecurityService.hashGesturePattern(this.gesturePattern);
        this.saveMeta();
      } catch (_) {
        // Keep legacy value in memory if hashing fails on init
      }
    }
    this.autoLock = meta.autoLock;
    this.privacyMask = meta.privacyMask;
    if (meta.themePref === 'system' || meta.themePref === 'light' || meta.themePref === 'dark') {
      this.themePreference = meta.themePref;
    } else if (meta.theme === 'dark') {
      this.themePreference = 'dark';
    } else {
      this.themePreference = 'system';
    }
    this.applyResolvedTheme();
    this.navStyle = meta.navStyle === 'floating' ? 'floating' : 'classic';
    this.lastUpdateCheckAt = typeof meta.lastUpdateCheckAt === 'number' ? meta.lastUpdateCheckAt : 0;
    const cachedVer = typeof meta.latestReleaseVersion === 'string' ? meta.latestReleaseVersion.trim() : '';
    const cachedUrl = typeof meta.latestReleaseUrl === 'string' ? meta.latestReleaseUrl.trim() : '';
    if (cachedVer.length > 0 && SecurityService.isVersionNewer(cachedVer, SecurityService.getAppVersion())) {
      this.latestReleaseVersion = cachedVer;
      this.latestReleaseUrl = this.sanitizeReleaseUrl(cachedUrl);
    } else {
      this.latestReleaseVersion = '';
      this.latestReleaseUrl = '';
    }
    this.webdavConfigured = meta.webdavConfigured;
    this.webdavAutoSync = meta.webdavAutoSync ?? true;
    this.webdavLastSync = meta.webdavLastSync ?? '';
    this.webdavUrl = meta.webdavUrl ?? '';
    this.webdavUser = meta.webdavUser ?? '';
    this.webdavLocalDirty = meta.webdavLocalDirty ?? false;
    if (meta.webdavSnapshot) {
      this.webdavSnapshot = meta.webdavSnapshot;
    }
    this.syncWebDavMetaFromRustConfig();

    if (!this.requireUnlock) {
      if (this.wrappedKeyB64.length > 0) {
        this.screen = 'unlock';
        void this.autoUnlockFromHuks(meta.cachedKeyB64.length > 0);
      } else if (meta.cachedKeyB64.length > 0) {
        // One-time migration from legacy plaintext cachedKeyB64 into HUKS-wrapped key
        this.masterKeyB64 = meta.cachedKeyB64;
        try {
          this.loadAndDecryptVault();
          this.screen = 'home';
          void this.persistWrappedMasterKey();
          this.onVaultUnlocked();
        } catch (_) {
          this.masterKeyB64 = '';
          this.saveMeta();
          this.screen = 'unlock';
        }
      } else {
        this.screen = 'unlock';
      }
    } else {
      if (meta.cachedKeyB64.length > 0) {
        this.saveMeta();
      }
      this.screen = 'unlock';
    }
  }

  private async autoUnlockFromHuks(scrubLegacyCachedKey: boolean): Promise<void> {
    try {
      const unwrapped = await SecurityService.unwrapKeyWithHuks(this.wrappedKeyB64);
      if (unwrapped.length === 0) {
        if (scrubLegacyCachedKey) {
          this.saveMeta();
        }
        return;
      }
      this.masterKeyB64 = unwrapped;
      this.loadAndDecryptVault();
      if (scrubLegacyCachedKey) {
        this.saveMeta();
      }
      this.screen = 'home';
      this.onVaultUnlocked();
    } catch (_) {
      this.masterKeyB64 = '';
      this.screen = 'unlock';
    }
  }

  getDataDir(): string {
    return this.dataDir;
  }

  getTempPath(fileName: string): string {
    const baseDir = this.cacheDir.length > 0 ? this.cacheDir : this.dataDir;
    return `${baseDir}/${fileName}`;
  }

  private syncWebDavMetaFromRustConfig(): void {
    try {
      const stored = RustCoreBridge.getWebdavConfig(this.dataDir);
      if (stored && stored.url.length > 0) {
        this.webdavConfigured = true;
        this.webdavUrl = stored.url;
        this.webdavUser = stored.username;
      }
    } catch (_) {
      // Ignore if config.json does not exist yet
    }
  }

  private metaPath(): string {
    return `${this.dataDir}/suoxia_meta.json`;
  }

  private readMeta(): LocalMeta | null {
    try {
      if (!fileIo.accessSync(this.metaPath())) {
        return null;
      }
      const content = fileIo.readTextSync(this.metaPath());
      return JSON.parse(content) as LocalMeta;
    } catch (_) {
      return null;
    }
  }

  async checkForUpdates(force: boolean = false): Promise<UpdateCheckResult | null> {
    if (this.updateCheckInFlight) {
      return null;
    }
    const now = Date.now();
    const cooldownMs = 24 * 60 * 60 * 1000;
    if (!force && this.lastUpdateCheckAt > 0 && now - this.lastUpdateCheckAt < cooldownMs) {
      return null;
    }
    this.updateCheckInFlight = true;
    try {
      const currentVersion = SecurityService.getAppVersion();
      const res = await SecurityService.checkLatestRelease(
        currentVersion,
        MOBILE_RELEASES_API_URL,
        `${MOBILE_REPO_URL}/releases`
      );
      if (res.status === 'update_available') {
        const displayVer = res.latestVersion.startsWith('v') || res.latestVersion.startsWith('V')
          ? res.latestVersion
          : `v${res.latestVersion}`;
        this.latestReleaseVersion = displayVer;
        this.latestReleaseUrl = this.sanitizeReleaseUrl(res.releaseUrl);
        this.lastUpdateCheckAt = Date.now();
        this.saveMeta();
      } else if (res.status === 'up_to_date') {
        this.latestReleaseVersion = '';
        this.latestReleaseUrl = '';
        this.lastUpdateCheckAt = Date.now();
        this.saveMeta();
      }
      return res;
    } finally {
      this.updateCheckInFlight = false;
    }
  }

  saveMeta(): void {
    if (this.dataDir.length === 0) {
      return;
    }
    this.hasVault = this.saltB64.length > 0;
    const needsQuickUnlockKey = !this.requireUnlock || this.gestureOn || this.bioFaceOn || this.bioFingerOn;
    if (!needsQuickUnlockKey) {
      this.wrappedKeyB64 = '';
      this.bioWrappedKeyB64 = '';
    }
    const meta: LocalMeta = {
      hasVault: this.hasVault,
      saltB64: this.saltB64,
      kdfType: this.kdfType,
      requireUnlock: this.requireUnlock,
      bioFaceOn: this.bioFaceOn,
      bioFingerOn: this.bioFingerOn,
      gestureOn: this.gestureOn,
      gesturePattern: this.gesturePattern,
      gestureFailCount: this.gestureFailCount,
      autoLock: this.autoLock,
      privacyMask: this.privacyMask,
      theme: this.theme,
      themePref: this.themePreference,
      navStyle: this.navStyle,
      webdavConfigured: this.webdavConfigured,
      webdavAutoSync: this.webdavAutoSync,
      webdavLastSync: this.webdavLastSync,
      webdavUrl: this.webdavUrl,
      webdavUser: this.webdavUser,
      webdavLocalDirty: this.webdavLocalDirty,
      webdavSnapshot: this.webdavSnapshot,
      cachedKeyB64: '',
      wrappedKeyB64: this.wrappedKeyB64,
      bioWrappedKeyB64: this.bioWrappedKeyB64,
      lastUpdateCheckAt: this.lastUpdateCheckAt,
      latestReleaseVersion: this.latestReleaseVersion,
      latestReleaseUrl: this.latestReleaseUrl,
    };
    const tmpPath = `${this.metaPath()}.tmp`;
    const file = fileIo.openSync(
      tmpPath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    try {
      fileIo.writeSync(file.fd, JSON.stringify(meta));
      fileIo.fsyncSync(file.fd);
    } finally {
      fileIo.closeSync(file);
    }
    fileIo.renameSync(tmpPath, this.metaPath());
    const useBioBoundOnly = this.requireUnlock && !this.gestureOn && (this.bioFaceOn || this.bioFingerOn);
    if (needsQuickUnlockKey && this.masterKeyB64.length > 0 && !this.keyWrapInFlight) {
      if ((useBioBoundOnly && !this.bioHuksUnsupported && this.bioWrappedKeyB64.length === 0) || ((!useBioBoundOnly || this.bioHuksUnsupported) && this.wrappedKeyB64.length === 0)) {
        void this.persistWrappedMasterKey();
      }
    }
  }

  private async persistWrappedMasterKey(): Promise<void> {
    if (this.keyWrapInFlight) {
      return;
    }
    this.keyWrapInFlight = true;
    try {
      const needsQuickUnlockKey = !this.requireUnlock || this.gestureOn || this.bioFaceOn || this.bioFingerOn;
      if (!needsQuickUnlockKey) {
        this.wrappedKeyB64 = '';
        this.bioWrappedKeyB64 = '';
        this.saveMeta();
        return;
      }
      if (this.masterKeyB64.length === 0) {
        this.saveMeta();
        return;
      }
      const useBioBoundOnly = this.requireUnlock && !this.gestureOn && (this.bioFaceOn || this.bioFingerOn);
      if (useBioBoundOnly && !this.bioHuksUnsupported) {
        const bioWrapped = await SecurityService.wrapKeyWithBioHuks(this.masterKeyB64);
        if (bioWrapped.length > 0) {
          this.bioWrappedKeyB64 = bioWrapped;
          this.wrappedKeyB64 = '';
          this.saveMeta();
          return;
        }
        this.bioHuksUnsupported = true;
      }
      const wrapped = await SecurityService.wrapKeyWithHuks(this.masterKeyB64);
      if (wrapped.length > 0) {
        this.wrappedKeyB64 = wrapped;
      }
      this.bioWrappedKeyB64 = '';
      this.saveMeta();
    } finally {
      this.keyWrapInFlight = false;
    }
  }

  hasBioBoundKey(): boolean {
    return this.bioWrappedKeyB64.startsWith('huksbio1:');
  }

  getBioWrappedKeyB64(): string {
    return this.bioWrappedKeyB64;
  }

  async unlockWithBioHuksKey(unwrappedKey: string, minRevealDelayMs: number = 260): Promise<boolean> {
    const startedAt = Date.now();
    if (unwrappedKey.length === 0) {
      this.showToast(t('生物识别密钥已失效，请使用主密码解锁'), true);
      return false;
    }
    this.masterKeyB64 = unwrappedKey;
    try {
      this.loadAndDecryptVault();
    } catch (_) {
      this.masterKeyB64 = '';
      this.showToast(t('快捷解锁密钥已失效，请使用主密码解锁'), true);
      return false;
    }
    const remainMs = minRevealDelayMs - (Date.now() - startedAt);
    if (remainMs > 0) {
      await new Promise<void>((resolve) => setTimeout(resolve, remainMs));
    }
    if (this.screen !== 'unlock') {
      return true;
    }
    this.resetGestureFailCount();
    this.screen = 'home';
    this.onVaultUnlocked();
    return true;
  }

  private async unwrapAndLoadForQuickUnlock(): Promise<boolean> {
    if (this.masterKeyB64.length === 0) {
      const meta = this.readMeta();
      const wrapped = this.wrappedKeyB64.length > 0
        ? this.wrappedKeyB64
        : (meta?.wrappedKeyB64 ?? '');
      if (wrapped.length > 0) {
        const unwrapped = await SecurityService.unwrapKeyWithHuks(wrapped);
        if (unwrapped.length > 0) {
          this.masterKeyB64 = unwrapped;
        }
      }
      if (this.masterKeyB64.length === 0 && meta && meta.cachedKeyB64.length > 0) {
        this.masterKeyB64 = meta.cachedKeyB64;
      }
      if (this.masterKeyB64.length === 0) {
        this.showToast(t('请先使用主密码解锁一次以激活快捷解锁'), true);
        return false;
      }
      try {
        this.loadAndDecryptVault();
      } catch (_) {
        this.masterKeyB64 = '';
        this.showToast(t('快捷解锁密钥已失效，请使用主密码解锁'), true);
        return false;
      }
    }
    return this.masterKeyB64.length > 0;
  }

  private parseVaultFileContent(raw: string): ParsedVaultFile {
    const trimmed = raw.trim();
    const colonIdx = trimmed.indexOf(':');
    if (colonIdx > 0) {
      return {
        salt: trimmed.slice(0, colonIdx),
        cipher: trimmed.slice(colonIdx + 1),
        isLegacy: false,
      };
    }
    return {
      salt: this.saltB64,
      cipher: trimmed,
      isLegacy: true,
    };
  }

  private async tryDeriveAndDecryptAsync(
    password: string,
    saltB64: string,
    cipher: string,
    preferredKdf?: KdfType
  ): Promise<DecryptAttempt> {
    const first: KdfType = preferredKdf ?? 'argon2id';
    const second: KdfType = first === 'argon2id' ? 'pbkdf2' : 'argon2id';
    try {
      const k1 = await RustCoreBridge.deriveMasterKeyAsync(password, saltB64, first);
      const p1 = RustCoreBridge.decryptVault(cipher, k1);
      return { keyB64: k1, plain: p1, kdf: first };
    } catch (_) {
      const k2 = await RustCoreBridge.deriveMasterKeyAsync(password, saltB64, second);
      const p2 = RustCoreBridge.decryptVault(cipher, k2);
      return { keyB64: k2, plain: p2, kdf: second };
    }
  }

  async createFreshVault(masterPassword: string): Promise<boolean> {
    if (masterPassword.length < 8) {
      this.showToast(t('主密码至少 8 位'), true);
      return false;
    }
    this.saltB64 = RustCoreBridge.generateSalt();
    this.kdfType = 'argon2id';
    this.masterKeyB64 = await RustCoreBridge.deriveMasterKeyAsync(masterPassword, this.saltB64, 'argon2id');
    this.hasVault = true;
    this.items = [];
    this.folderRecords = [];
    this.folders = [];
    this.standaloneTotps = [];
    this.extraPayloadFields = {};
    this.activeFolder = ALL_FOLDER_FILTER;
    this.persistVault(false);
    await this.persistWrappedMasterKey();
    this.screen = 'home';
    this.activeTab = 'vault';
    this.showToast(t('已创建新保险箱'));
    return true;
  }

  async verifyMasterPassword(password: string): Promise<boolean> {
    if (password.length === 0 || this.saltB64.length === 0) {
      return false;
    }
    try {
      const raw = RustCoreBridge.loadVaultFile(this.dataDir);
      if (raw.trim().length === 0) {
        const k = await RustCoreBridge.deriveMasterKeyAsync(password, this.saltB64, this.kdfType);
        return k === this.masterKeyB64;
      }
      const parsed = this.parseVaultFileContent(raw);
      const saltToUse = parsed.salt.length > 0 ? parsed.salt : this.saltB64;
      await this.tryDeriveAndDecryptAsync(password, saltToUse, parsed.cipher, this.kdfType);
      return true;
    } catch (_) {
      return false;
    }
  }

  async unlockWithPassword(masterPassword: string): Promise<boolean> {
    let raw = '';
    try {
      raw = RustCoreBridge.loadVaultFile(this.dataDir);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      console.error(`[VaultStore] loadVaultFile failed: ${msg}`);
      this.showToast(`${t('读取保险箱失败')} (${msg})`, true);
      return false;
    }

    const parsed = this.parseVaultFileContent(raw);
    const primarySalt = parsed.salt.length > 0 ? parsed.salt : this.saltB64;
    let usedSalt = primarySalt;
    let attempt: DecryptAttempt;
    try {
      attempt = await this.tryDeriveAndDecryptAsync(masterPassword, primarySalt, parsed.cipher, this.kdfType);
    } catch (e1) {
      if (this.saltB64.length > 0 && this.saltB64 !== primarySalt) {
        try {
          attempt = await this.tryDeriveAndDecryptAsync(masterPassword, this.saltB64, parsed.cipher, this.kdfType);
          usedSalt = this.saltB64;
        } catch (e2) {
          const m1 = e1 instanceof Error ? e1.message : String(e1);
          const m2 = e2 instanceof Error ? e2.message : String(e2);
          console.error(
            `[VaultStore] unlock decrypt failed: primary=${m1}, fallback=${m2}, rawLen=${raw.length}, saltLen=${primarySalt.length}, cipherLen=${parsed.cipher.length}`
          );
          return false;
        }
      } else {
        const m1 = e1 instanceof Error ? e1.message : String(e1);
        console.error(
          `[VaultStore] unlock decrypt failed: err=${m1}, rawLen=${raw.length}, saltLen=${primarySalt.length}, cipherLen=${parsed.cipher.length}, kdf=${this.kdfType}`
        );
        return false;
      }
    }

    this.saltB64 = usedSalt;
    this.masterKeyB64 = attempt.keyB64;
    this.kdfType = attempt.kdf;
    this.hasVault = true;
    try {
      this.applyDecryptedPayloadJson(attempt.plain);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      console.error(`[VaultStore] applyDecryptedPayloadJson failed: ${msg}`);
      this.showToast(`${t('解析保险箱数据失败')} (${msg})`, true);
      return false;
    }
    try {
      if (parsed.isLegacy) {
        this.persistVault(false);
      }
      await this.persistWrappedMasterKey();
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      console.error(`[VaultStore] post-unlock persist warning: ${msg}`);
    }
    this.screen = 'home';
    this.onVaultUnlocked();
    return true;
  }

  async unlockWithBiometricSuccess(minRevealDelayMs: number = 260): Promise<boolean> {
    const startedAt = Date.now();
    const ready = await this.unwrapAndLoadForQuickUnlock();
    if (!ready) {
      return false;
    }
    // Align with system biometric sheet dismiss animation (260ms fast pass / 520ms after retry sheet)
    const remainMs = minRevealDelayMs - (Date.now() - startedAt);
    if (remainMs > 0) {
      await new Promise<void>((resolve) => setTimeout(resolve, remainMs));
    }
    if (this.screen !== 'unlock') {
      return true;
    }
    this.resetGestureFailCount();
    this.screen = 'home';
    this.onVaultUnlocked();
    return true;
  }

  private hashGestureStrong(rawPattern: string, explicitSaltB64: string = ''): string {
    const salt = explicitSaltB64.length > 0 ? explicitSaltB64 : RustCoreBridge.generateSalt();
    if (salt.length > 0) {
      try {
        const derived = RustCoreBridge.deriveMasterKey(`sv_gesture:${rawPattern}`, salt, 'pbkdf2');
        if (derived.length > 0) {
          return `gh3:${salt}:${derived}`;
        }
      } catch (_) {
        // Fallback to SHA-256 helper
      }
    }
    return SecurityService.hashGesturePattern(rawPattern);
  }

  isGestureLockedOut(): boolean {
    return this.gestureFailCount >= 5;
  }

  recordGestureFailure(): boolean {
    this.gestureFailCount += 1;
    this.saveMeta();
    return this.gestureFailCount >= 5;
  }

  resetGestureFailCount(): void {
    if (this.gestureFailCount !== 0) {
      this.gestureFailCount = 0;
      this.saveMeta();
    }
  }

  verifyGesturePattern(input: string): boolean {
    if (this.gesturePattern.length < 4) {
      return false;
    }
    if (this.gesturePattern.startsWith('gh3:')) {
      const rest = this.gesturePattern.slice(4);
      const sep = rest.indexOf(':');
      if (sep <= 0) {
        return false;
      }
      const salt = rest.slice(0, sep);
      const expected = rest.slice(sep + 1);
      try {
        const actual = RustCoreBridge.deriveMasterKey(`sv_gesture:${input}`, salt, 'pbkdf2');
        return SecurityService.constantTimeEqual(actual, expected);
      } catch (_) {
        return false;
      }
    }
    if (this.gesturePattern.startsWith('gh2:')) {
      if (this.saltB64.length === 0) {
        return false;
      }
      try {
        const actual = RustCoreBridge.deriveMasterKey(`sv_gesture:${input}`, this.saltB64, 'pbkdf2');
        const matched = SecurityService.constantTimeEqual(`gh2:${actual}`, this.gesturePattern);
        if (matched) {
          this.gesturePattern = this.hashGestureStrong(input);
          this.saveMeta();
        }
        return matched;
      } catch (_) {
        return false;
      }
    }
    const matched = SecurityService.verifyGesturePattern(input, this.gesturePattern);
    if (matched) {
      try {
        this.gesturePattern = this.hashGestureStrong(input);
        this.saveMeta();
      } catch (_) {
        // Non-fatal migration failure
      }
    }
    return matched;
  }

  setGesturePattern(rawPattern: string): void {
    this.gesturePattern = this.hashGestureStrong(rawPattern);
    this.gestureOn = true;
    this.gestureFailCount = 0;
    this.saveMeta();
  }

  async verifyGesturePatternAsync(input: string): Promise<boolean> {
    if (this.gesturePattern.length < 4) {
      return false;
    }
    if (this.gesturePattern.startsWith('gh3:')) {
      const rest = this.gesturePattern.slice(4);
      const sep = rest.indexOf(':');
      if (sep <= 0) {
        return false;
      }
      const salt = rest.slice(0, sep);
      const expected = rest.slice(sep + 1);
      try {
        const actual = await RustCoreBridge.deriveMasterKeyAsync(`sv_gesture:${input}`, salt, 'pbkdf2');
        return SecurityService.constantTimeEqual(actual, expected);
      } catch (_) {
        return false;
      }
    }
    if (this.gesturePattern.startsWith('gh2:')) {
      if (this.saltB64.length === 0) {
        return false;
      }
      try {
        const actual = await RustCoreBridge.deriveMasterKeyAsync(`sv_gesture:${input}`, this.saltB64, 'pbkdf2');
        const matched = SecurityService.constantTimeEqual(`gh2:${actual}`, this.gesturePattern);
        if (matched) {
          const newSalt = RustCoreBridge.generateSalt();
          if (newSalt.length > 0) {
            const derived = await RustCoreBridge.deriveMasterKeyAsync(`sv_gesture:${input}`, newSalt, 'pbkdf2');
            if (derived.length > 0) {
              this.gesturePattern = `gh3:${newSalt}:${derived}`;
              this.saveMeta();
            }
          }
        }
        return matched;
      } catch (_) {
        return false;
      }
    }
    const matched = SecurityService.verifyGesturePattern(input, this.gesturePattern);
    if (matched) {
      try {
        const newSalt = RustCoreBridge.generateSalt();
        if (newSalt.length > 0) {
          const derived = await RustCoreBridge.deriveMasterKeyAsync(`sv_gesture:${input}`, newSalt, 'pbkdf2');
          if (derived.length > 0) {
            this.gesturePattern = `gh3:${newSalt}:${derived}`;
            this.saveMeta();
          }
        }
      } catch (_) {
        // Non-fatal migration failure
      }
    }
    return matched;
  }

  async unlockWithGestureDetailed(pattern: string): Promise<'unlocked' | 'key_unavailable' | 'wrong_pattern' | 'locked_out'> {
    if (this.isGestureLockedOut()) {
      this.showToast(t('手势连续错误过多，请使用主密码解锁'), true);
      return 'locked_out';
    }
    const matched = await this.verifyGesturePatternAsync(pattern);
    if (!matched) {
      this.showToast(t('手势图案错误'), true);
      return 'wrong_pattern';
    }
    const ready = await this.unwrapAndLoadForQuickUnlock();
    if (!ready) {
      this.resetGestureFailCount();
      return 'key_unavailable';
    }
    this.resetGestureFailCount();
    this.screen = 'home';
    this.onVaultUnlocked();
    return 'unlocked';
  }

  async unlockWithGesture(pattern: string): Promise<boolean> {
    const res = await this.unlockWithGestureDetailed(pattern);
    return res === 'unlocked';
  }

  async changeMasterPassword(oldPwd: string, newPwd: string): Promise<boolean> {
    const valid = await this.verifyMasterPassword(oldPwd);
    if (!valid) {
      this.showToast(t('当前主密码不正确'), true);
      return false;
    }
    if (newPwd.length < 8) {
      this.showToast(t('主密码至少 8 位'), true);
      return false;
    }
    if (oldPwd === newPwd) {
      this.showToast(t('新主密码不能与当前主密码相同'), true);
      return false;
    }
    // Decrypt saved WebDAV password before rotating masterKeyB64
    let plainWebDavPass = '';
    let storedWd: WebDavStoredConfig | null = null;
    if (this.webdavConfigured) {
      try {
        storedWd = RustCoreBridge.getWebdavConfig(this.dataDir);
        if (storedWd && storedWd.passwordEnc.length > 0) {
          plainWebDavPass = RustCoreBridge.decryptVault(storedWd.passwordEnc, this.masterKeyB64);
        }
      } catch (_) {
        plainWebDavPass = '';
      }
    }

    const newSalt = RustCoreBridge.generateSalt();
    const newKey = await RustCoreBridge.deriveMasterKeyAsync(newPwd, newSalt, 'argon2id');
    this.saltB64 = newSalt;
    this.masterKeyB64 = newKey;
    this.kdfType = 'argon2id';

    if (storedWd && plainWebDavPass.length > 0) {
      try {
        const reEnc = RustCoreBridge.encryptVault(plainWebDavPass, newKey);
        RustCoreBridge.saveWebdavConfig(this.dataDir, storedWd.url, storedWd.username, reEnc);
      } catch (_) {
        // Ignore re-encryption error
      }
    }

    // Master key rotated: invalidate old 3-way merge baseline encrypted under old key
    try {
      RustCoreBridge.clearVaultBaseFile(this.dataDir);
    } catch (_) {
      // Ignore clear error
    }

    this.persistVault(true);
    await this.persistWrappedMasterKey();
    this.showToast(t('主密码已更新，下次解锁请使用新密码'));
    return true;
  }

  private loadAndDecryptVault(): void {
    const raw = RustCoreBridge.loadVaultFile(this.dataDir);
    if (raw.trim().length === 0) {
      this.items = [];
      this.folderRecords = [];
      this.folders = [];
      this.standaloneTotps = [];
      return;
    }
    const parsed = this.parseVaultFileContent(raw);
    if (parsed.salt.length > 0) {
      this.saltB64 = parsed.salt;
    }
    const plain = RustCoreBridge.decryptVault(parsed.cipher, this.masterKeyB64);
    this.applyDecryptedPayloadJson(plain);
    if (parsed.isLegacy) {
      this.persistVault(false);
    }
  }

  private parseItemFromRaw(rec: Record<string, Object>, fallbackId: string): VaultItem {
    const histRaw = rec['passwordHistory'];
    const histList: PasswordHistoryEntry[] = [];
    if (Array.isArray(histRaw)) {
      const arr = histRaw as Array<Object>;
      for (let i = 0; i < arr.length; i++) {
        const hRec = arr[i] as Record<string, Object>;
        const pw = asStr(hRec, 'password');
        if (pw.length > 0) {
          histList.push({
            password: pw,
            changedAt: asStr(hRec, 'changedAt'),
          });
        }
      }
    }

    const customRaw = rec['customFields'];
    let customFields: Record<string, string> | undefined = undefined;
    if (customRaw && typeof customRaw === 'object' && !Array.isArray(customRaw)) {
      const cRec = customRaw as Record<string, Object>;
      const cKeys = Object.keys(cRec);
      if (cKeys.length > 0) {
        const mapped: Record<string, string> = {};
        for (let i = 0; i < cKeys.length; i++) {
          const ck = cKeys[i];
          const cv = cRec[ck];
          if (typeof cv === 'string') {
            mapped[ck] = cv;
          }
        }
        customFields = mapped;
      }
    }

    const pwd = asOptStr(rec, 'password');
    const strengthStr = asStr(rec, 'strength');
    const strength =
      strengthStr === 'weak' || strengthStr === 'medium' || strengthStr === 'strong'
        ? strengthStr
        : pwd
          ? evaluatePasswordStrength(pwd)
          : undefined;

    return {
      id: asStr(rec, 'id') || fallbackId,
      type: normalizeItemType(asStr(rec, 'type')),
      title: asStr(rec, 'title'),
      folder: normalizeFolderName(asStr(rec, 'folder')),
      username: asOptStr(rec, 'username'),
      password: pwd,
      url: asOptStr(rec, 'url'),
      cardName: asOptStr(rec, 'cardName'),
      cardNumber: asOptStr(rec, 'cardNumber'),
      cardExpiry: asOptStr(rec, 'cardExpiry'),
      cardCvv: asOptStr(rec, 'cardCvv'),
      identityName: asOptStr(rec, 'identityName'),
      identityEmail: asOptStr(rec, 'identityEmail'),
      identityPhone: asOptStr(rec, 'identityPhone'),
      identityAddress: asOptStr(rec, 'identityAddress'),
      notes: asOptStr(rec, 'notes'),
      customFields: customFields,
      otpSecret: asOptStr(rec, 'otpSecret'),
      expiresAt: asOptStr(rec, 'expiresAt'),
      passwordHistory: histList.length > 0 ? histList : undefined,
      deletedAt: asOptStr(rec, 'deletedAt'),
      lastUsedAt: asOptStr(rec, 'lastUsedAt'),
      updatedAt: asStr(rec, 'updatedAt') || formatUpdatedAt(),
      strength: strength,
      isFavorite: asBool(rec, 'isFavorite'),
      ignoreSecurityWarning: asBool(rec, 'ignoreSecurityWarning'),
      rawJson: copyRecord(rec),
    };
  }

  private serializeItemToRecord(item: VaultItem): Record<string, Object> {
    const out: Record<string, Object> = item.rawJson ? copyRecord(item.rawJson) : {};
    out['id'] = item.id;
    out['type'] = item.type;
    out['title'] = item.title;
    out['folder'] = normalizeFolderName(item.folder);
    out['username'] = item.username ?? '';
    out['password'] = item.password ?? '';
    out['url'] = item.url ?? '';
    out['cardName'] = item.cardName ?? '';
    out['cardNumber'] = item.cardNumber ?? '';
    out['cardExpiry'] = item.cardExpiry ?? '';
    out['cardCvv'] = item.cardCvv ?? '';
    out['identityName'] = item.identityName ?? '';
    out['identityEmail'] = item.identityEmail ?? '';
    out['identityPhone'] = item.identityPhone ?? '';
    out['identityAddress'] = item.identityAddress ?? '';
    out['notes'] = item.notes ?? '';
    out['updatedAt'] = item.updatedAt || formatUpdatedAt();
    out['strength'] = item.strength ?? evaluatePasswordStrength(item.password ?? '');
    out['isFavorite'] = item.isFavorite === true;
    if (item.otpSecret && item.otpSecret.length > 0) {
      out['otpSecret'] = item.otpSecret;
    } else {
      out['otpSecret'] = '';
    }
    const omitKeys: Set<string> = new Set<string>();
    if (item.passwordHistory && item.passwordHistory.length > 0) {
      out['passwordHistory'] = item.passwordHistory as Object;
    } else {
      omitKeys.add('passwordHistory');
    }
    if (item.expiresAt && item.expiresAt.length > 0) {
      out['expiresAt'] = item.expiresAt;
    } else {
      omitKeys.add('expiresAt');
    }
    if (item.customFields && Object.keys(item.customFields).length > 0) {
      out['customFields'] = item.customFields as Object;
    } else {
      omitKeys.add('customFields');
    }
    if (item.lastUsedAt && item.lastUsedAt.length > 0) {
      out['lastUsedAt'] = item.lastUsedAt;
    }
    if (item.ignoreSecurityWarning === true) {
      out['ignoreSecurityWarning'] = true;
    }
    if (item.deletedAt && item.deletedAt.length > 0) {
      out['deletedAt'] = item.deletedAt;
    } else {
      omitKeys.add('deletedAt');
    }
    if (omitKeys.size > 0) {
      // Remove omitted keys without using forbidden `delete` operator
      const cleaned: Record<string, Object> = {};
      const keys = Object.keys(out);
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        if (!omitKeys.has(k)) {
          cleaned[k] = out[k];
        }
      }
      return cleaned;
    }
    return out;
  }

  private applyDecryptedPayloadJson(plain: string): void {
    const root = JSON.parse(plain) as Record<string, Object>;
    const extras: Record<string, Object> = {};
    const rootKeys = Object.keys(root);
    for (let i = 0; i < rootKeys.length; i++) {
      const k = rootKeys[i];
      if (k !== 'items' && k !== 'folders' && k !== 'standaloneTotps' && k !== 'tombstones') {
        extras[k] = root[k];
      }
    }
    this.extraPayloadFields = extras;

    const parsedTombs: Record<string, string> = {};
    const rawTombs = root['tombstones'];
    if (rawTombs && typeof rawTombs === 'object') {
      const tRec = rawTombs as Record<string, Object>;
      const tKeys = Object.keys(tRec);
      for (let i = 0; i < tKeys.length; i++) {
        const tk = tKeys[i];
        const tv = tRec[tk];
        if (tk.length > 0 && typeof tv === 'string' && tv.length > 0) {
          parsedTombs[tk] = tv;
        }
      }
    }
    this.tombstones = parsedTombs;

    // Parse items
    const parsedItems: VaultItem[] = [];
    const rawItems = root['items'];
    if (Array.isArray(rawItems)) {
      const arr = rawItems as Array<Object>;
      for (let i = 0; i < arr.length; i++) {
        const rec = arr[i] as Record<string, Object>;
        parsedItems.push(this.parseItemFromRaw(rec, `item_${Date.now()}_${i}`));
      }
    }
    this.items = parsedItems;

    // Parse folders (supports both string and {id, name, icon})
    const fRecords: VaultFolder[] = [];
    const seenNames: Set<string> = new Set<string>();
    const rawFolders = root['folders'];
    if (Array.isArray(rawFolders)) {
      const arr = rawFolders as Array<Object>;
      for (let i = 0; i < arr.length; i++) {
        const entry = arr[i];
        let fName = '';
        let fId = `folder_${i}_${Date.now()}`;
        let fIcon = 'folder';
        if (typeof entry === 'string') {
          fName = normalizeFolderName(entry);
        } else if (entry && typeof entry === 'object') {
          const fRec = entry as Record<string, Object>;
          fName = normalizeFolderName(asStr(fRec, 'name'));
          const origId = asStr(fRec, 'id');
          const origIcon = asStr(fRec, 'icon');
          if (origId.length > 0) {
            fId = origId;
          }
          if (origIcon.length > 0) {
            fIcon = origIcon;
          }
        }
        if (fName !== DEFAULT_FOLDER && !seenNames.has(fName)) {
          seenNames.add(fName);
          fRecords.push({ id: fId, name: fName, icon: fIcon });
        }
      }
    }
    // Also ensure any folder used by active items exists in folderRecords
    for (let i = 0; i < parsedItems.length; i++) {
      if (parsedItems[i].deletedAt && (parsedItems[i].deletedAt as string).length > 0) {
        continue;
      }
      const fn = normalizeFolderName(parsedItems[i].folder);
      if (fn !== DEFAULT_FOLDER && !seenNames.has(fn)) {
        seenNames.add(fn);
        fRecords.push({ id: `folder_auto_${i}_${Date.now()}`, name: fn, icon: 'folder' });
      }
    }
    this.folderRecords = fRecords;
    this.folders = fRecords.map((f: VaultFolder) => f.name);

    // Parse standaloneTotps
    const parsedTotps: StandaloneTotp[] = [];
    const rawTotps = root['standaloneTotps'];
    if (Array.isArray(rawTotps)) {
      const arr = rawTotps as Array<Object>;
      for (let i = 0; i < arr.length; i++) {
        const tRec = arr[i] as Record<string, Object>;
        const sec = asStr(tRec, 'secret');
        if (sec.length > 0) {
          parsedTotps.push({
            id: asStr(tRec, 'id') || `t_${Date.now()}_${i}`,
            issuer: asStr(tRec, 'issuer') || t('动态令牌'),
            account: asStr(tRec, 'account'),
            secret: sec,
          });
        }
      }
    }
    this.standaloneTotps = parsedTotps;
  }

  private buildVaultPayloadJson(): string {
    const out: Record<string, Object> = copyRecord(this.extraPayloadFields);
    const serializedItems: Array<Record<string, Object>> = [];
    for (let i = 0; i < this.items.length; i++) {
      serializedItems.push(this.serializeItemToRecord(this.items[i]));
    }
    out['items'] = serializedItems as Object;
    out['folders'] = this.folderRecords as Object;
    out['standaloneTotps'] = this.standaloneTotps as Object;
    out['tombstones'] = this.tombstones as Object;
    return JSON.stringify(out);
  }

  persistVault(scheduleSync: boolean = true): void {
    if (this.masterKeyB64.length === 0 || this.saltB64.length === 0) {
      return;
    }
    const plain = this.buildVaultPayloadJson();
    const cipher = RustCoreBridge.encryptVault(plain, this.masterKeyB64);
    const desktopFormat = `${this.saltB64}:${cipher}`;
    RustCoreBridge.saveVaultFile(this.dataDir, desktopFormat);

    if (scheduleSync && this.webdavConfigured) {
      this.webdavLocalDirty = true;
      this.saveMeta();
      if (this.webdavAutoSync) {
        this.scheduleDebouncedSync();
      }
    }
  }

  // ---- Folder CRUD ----
  addCustomFolder(rawName: string): boolean {
    const name = rawName.trim();
    if (name.length === 0) {
      this.showToast(t('请输入文件夹名称'), true);
      return false;
    }
    const norm = normalizeFolderName(name);
    if (norm === DEFAULT_FOLDER || name === ALL_FOLDER_FILTER || this.folders.includes(norm)) {
      this.showToast(t('文件夹已存在'), true);
      return false;
    }
    this.folderRecords.push({
      id: `folder_${Date.now()}`,
      name: norm,
      icon: 'folder',
    });
    this.folders = this.folderRecords.map((f: VaultFolder) => f.name);
    this.persistVault();
    this.showToast(t('已创建文件夹'));
    return true;
  }

  deleteCustomFolder(name: string): void {
    const norm = normalizeFolderName(name);
    if (norm === DEFAULT_FOLDER) {
      return;
    }
    const nowStr = formatUpdatedAt();
    const updatedItems: VaultItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (normalizeFolderName(it.folder) === norm) {
        it.folder = DEFAULT_FOLDER;
        it.updatedAt = nowStr;
      }
      updatedItems.push(it);
    }
    this.items = updatedItems;
    this.folderRecords = this.folderRecords.filter((f: VaultFolder) => f.name !== norm);
    this.folders = this.folderRecords.map((f: VaultFolder) => f.name);
    if (this.activeFolder === norm) {
      this.activeFolder = ALL_FOLDER_FILTER;
    }
    this.persistVault();
    this.showToast(t('已删除文件夹，原凭证已移入默认文件夹'));
  }

  countItemsInFolder(folderName: string): number {
    let count = 0;
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (!it.deletedAt && normalizeFolderName(it.folder) === folderName) {
        count += 1;
      }
    }
    return count;
  }

  // ---- Item CRUD ----
  upsertItem(item: VaultItem, editingId: string): VaultItem {
    const nowStr = formatUpdatedAt();
    item.folder = normalizeFolderName(item.folder);
    item.updatedAt = nowStr;
    item.strength = evaluatePasswordStrength(item.password ?? '');

    if (editingId.length > 0) {
      const nextList: VaultItem[] = [];
      let saved: VaultItem = item;
      for (let i = 0; i < this.items.length; i++) {
        const prev = this.items[i];
        if (prev.id === editingId) {
          item.isFavorite = prev.isFavorite;
          item.rawJson = prev.rawJson;
          if (item.customFields === undefined) {
            item.customFields = prev.customFields;
          } else if (Object.keys(item.customFields).length === 0) {
            item.customFields = undefined;
          }
          if (item.expiresAt === undefined) {
            item.expiresAt = prev.expiresAt;
          } else if (item.expiresAt.trim().length === 0) {
            item.expiresAt = undefined;
          }
          item.lastUsedAt = prev.lastUsedAt;
          item.ignoreSecurityWarning = prev.ignoreSecurityWarning;
          // Track password history if password changed
          const oldHist: PasswordHistoryEntry[] = prev.passwordHistory ? [...prev.passwordHistory] : [];
          if (prev.password && prev.password.length > 0 && item.password !== prev.password) {
            oldHist.unshift({ password: prev.password, changedAt: nowStr });
            item.passwordHistory = oldHist.slice(0, 5);
          } else {
            item.passwordHistory = oldHist.length > 0 ? oldHist : undefined;
          }
          saved = item;
          nextList.push(item);
        } else {
          nextList.push(prev);
        }
      }
      this.items = nextList;
      this.persistVault();
      return saved;
    } else {
      if (item.customFields && Object.keys(item.customFields).length === 0) {
        item.customFields = undefined;
      }
      if (item.expiresAt !== undefined && item.expiresAt.trim().length === 0) {
        item.expiresAt = undefined;
      }
      this.items = [item, ...this.items];
      this.persistVault();
      return item;
    }
  }

  restorePasswordFromHistory(itemId: string, password: string): void {
    const nowStr = formatUpdatedAt();
    const nextList: VaultItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const prev = this.items[i];
      if (prev.id === itemId) {
        const oldHist: PasswordHistoryEntry[] = prev.passwordHistory ? [...prev.passwordHistory] : [];
        if (prev.password && prev.password.length > 0 && prev.password !== password) {
          oldHist.unshift({ password: prev.password, changedAt: nowStr });
        }
        const updated: VaultItem = {
          id: prev.id,
          type: prev.type,
          title: prev.title,
          folder: prev.folder,
          username: prev.username,
          password: password,
          url: prev.url,
          otpSecret: prev.otpSecret,
          notes: prev.notes,
          cardName: prev.cardName,
          cardNumber: prev.cardNumber,
          cardExpiry: prev.cardExpiry,
          cardCvv: prev.cardCvv,
          identityName: prev.identityName,
          identityEmail: prev.identityEmail,
          identityPhone: prev.identityPhone,
          identityAddress: prev.identityAddress,
          updatedAt: nowStr,
          strength: evaluatePasswordStrength(password),
          isFavorite: prev.isFavorite,
          passwordHistory: oldHist.length > 0 ? oldHist.slice(0, 5) : undefined,
          deletedAt: prev.deletedAt,
          customFields: prev.customFields,
          expiresAt: prev.expiresAt,
          lastUsedAt: prev.lastUsedAt,
          ignoreSecurityWarning: prev.ignoreSecurityWarning,
          rawJson: prev.rawJson,
        };
        nextList.push(updated);
      } else {
        nextList.push(prev);
      }
    }
    this.items = nextList;
    this.persistVault();
  }

  toggleFavorite(itemId: string): boolean {
    let newState = false;
    const nextList: VaultItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.id === itemId) {
        newState = !(it.isFavorite === true);
        const cloned: VaultItem = {
          id: it.id,
          type: it.type,
          title: it.title,
          folder: it.folder,
          username: it.username,
          password: it.password,
          url: it.url,
          otpSecret: it.otpSecret,
          notes: it.notes,
          cardName: it.cardName,
          cardNumber: it.cardNumber,
          cardExpiry: it.cardExpiry,
          cardCvv: it.cardCvv,
          identityName: it.identityName,
          identityEmail: it.identityEmail,
          identityPhone: it.identityPhone,
          identityAddress: it.identityAddress,
          isFavorite: newState,
          updatedAt: new Date().toISOString(),
          deletedAt: it.deletedAt,
          strength: it.strength,
          passwordHistory: it.passwordHistory,
          customFields: it.customFields,
          expiresAt: it.expiresAt,
          lastUsedAt: it.lastUsedAt,
          ignoreSecurityWarning: it.ignoreSecurityWarning,
          rawJson: it.rawJson,
        };
        nextList.push(cloned);
      } else {
        nextList.push(it);
      }
    }
    this.items = nextList;
    this.persistVault();
    this.showToast(newState ? t('已收藏') : t('已取消收藏'));
    return newState;
  }

  moveToTrash(itemId: string): void {
    const nowStr = new Date().toISOString();
    const nextList: VaultItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.id === itemId) {
        it.deletedAt = nowStr;
        it.updatedAt = nowStr;
      }
      nextList.push(it);
    }
    this.items = nextList;
    this.persistVault();
    this.showToast(t('已移入回收站'));
  }

  restoreFromTrash(itemId: string): void {
    const nowStr = new Date().toISOString();
    const nextList: VaultItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.id === itemId) {
        it.deletedAt = undefined;
        it.updatedAt = nowStr;
      }
      nextList.push(it);
    }
    this.items = nextList;
    this.persistVault();
    this.showToast(t('已恢复'));
  }

  purgeItem(itemId: string): void {
    this.items = this.items.filter((it: VaultItem) => it.id !== itemId);
    this.tombstones[itemId] = formatUpdatedAt();
    this.persistVault();
    this.showToast(t('已彻底删除'));
  }

  emptyTrash(): void {
    const nowIso = formatUpdatedAt();
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].deletedAt) {
        this.tombstones[this.items[i].id] = nowIso;
      }
    }
    this.items = this.items.filter((it: VaultItem) => !it.deletedAt);
    this.persistVault();
    this.showToast(t('已清空回收站'));
  }

  // ---- Standalone 2FA ----
  totpDedupKey(secret: string): string {
    const s = secret.trim();
    const lower = s.toLowerCase();
    if (lower.startsWith('steam://')) {
      return 'steam:' + s.slice(8).toUpperCase().replace(/[\s\-=]/g, '');
    }
    if (lower.startsWith('otpauth://')) {
      const qIdx = s.indexOf('?');
      if (qIdx >= 0) {
        const pairs = s.slice(qIdx + 1).split('&');
        for (let i = 0; i < pairs.length; i++) {
          const eqIdx = pairs[i].indexOf('=');
          if (eqIdx > 0 && pairs[i].slice(0, eqIdx).toLowerCase() === 'secret') {
            return decodeURIComponent(pairs[i].slice(eqIdx + 1)).toUpperCase().replace(/[\s\-=]/g, '');
          }
        }
      }
    }
    return s.toUpperCase().replace(/[\s\-=]/g, '');
  }

  existingTotpDedupKeys(): Set<string> {
    const keys: Set<string> = new Set<string>();
    for (let i = 0; i < this.standaloneTotps.length; i++) {
      const k = this.totpDedupKey(this.standaloneTotps[i].secret);
      if (k.length > 0) {
        keys.add(k);
      }
    }
    return keys;
  }

  addStandaloneTotpsBatch(tokens: ParsedOtpUri[]): number {
    const existing = this.existingTotpDedupKeys();
    const toAdd: StandaloneTotp[] = [];
    let skipped = 0;
    const now = Date.now();
    for (let i = 0; i < tokens.length; i++) {
      const tk = tokens[i];
      const key = this.totpDedupKey(tk.secret);
      if (key.length === 0 || existing.has(key)) {
        skipped += 1;
        continue;
      }
      existing.add(key);
      const iss = tk.issuer.trim();
      toAdd.push({
        id: `totp_batch_${now}_${i}`,
        issuer: iss.length > 0 ? iss : t('两步验证'),
        account: tk.account.trim(),
        secret: tk.secret,
      });
    }
    if (toAdd.length > 0) {
      const next: StandaloneTotp[] = [];
      for (let i = 0; i < this.standaloneTotps.length; i++) {
        next.push(this.standaloneTotps[i]);
      }
      for (let i = 0; i < toAdd.length; i++) {
        next.push(toAdd[i]);
      }
      this.standaloneTotps = next;
      this.persistVault();
      if (skipped > 0) {
        this.showToast(tf('已导入 {added} 个令牌（跳过 {skipped} 个重复）', 'Imported {added} tokens ({skipped} duplicates skipped)', {
          'added': toAdd.length,
          'skipped': skipped,
        }));
      } else {
        this.showToast(tf('已批量导入 {count} 个 2FA 令牌', 'Imported {count} 2FA tokens', {
          'count': toAdd.length,
        }));
      }
    } else {
      this.showToast(t('所有令牌均已存在，无需重复导入'), true);
    }
    return toAdd.length;
  }

  addStandaloneTotp(issuer: string, account: string, secret: string): boolean {
    const cleanSecret = secret.trim();
    const normNew = cleanSecret.toUpperCase().replace(/[\s\-=]/g, '');
    const exists = this.standaloneTotps.some(
      (item: StandaloneTotp) => item.secret.trim().toUpperCase().replace(/[\s\-=]/g, '') === normNew
    );
    if (exists) {
      this.showToast(t('该验证令牌已存在'), true);
      return false;
    }
    const entry: StandaloneTotp = {
      id: `t_${Date.now()}_${Math.floor(Math.random() * 10000)}`,
      issuer: issuer.trim(),
      account: account.trim(),
      secret: cleanSecret,
    };
    this.standaloneTotps = [entry, ...this.standaloneTotps];
    this.persistVault();
    return true;
  }

  updateStandaloneTotp(id: string, issuer: string, account: string, secret: string): void {
    const cleanIssuer = issuer.trim();
    const cleanAccount = account.trim();
    const cleanSecret = secret.trim();
    this.standaloneTotps = this.standaloneTotps.map((item: StandaloneTotp) => {
      if (item.id !== id) {
        return item;
      }
      const updated: StandaloneTotp = {
        id: item.id,
        issuer: cleanIssuer,
        account: cleanAccount,
        secret: cleanSecret,
      };
      return updated;
    });
    this.persistVault();
  }

  removeStandaloneTotp(id: string): void {
    this.standaloneTotps = this.standaloneTotps.filter((item: StandaloneTotp) => item.id !== id);
    this.persistVault();
    this.showToast(t('已移除动态令牌'));
  }

  // ---- Generator History ----
  pushGenHistory(mode: 'random' | 'bip39', pwd: string): void {
    if (pwd.length === 0) {
      return;
    }
    if (mode === 'bip39') {
      const filtered = this.genBip39History.filter((x: string) => x !== pwd);
      this.genBip39History = [pwd, ...filtered].slice(0, 6);
    } else {
      const filtered = this.genRandomHistory.filter((x: string) => x !== pwd);
      this.genRandomHistory = [pwd, ...filtered].slice(0, 6);
    }
  }

  clearGenHistory(mode: 'random' | 'bip39'): void {
    if (mode === 'bip39') {
      this.genBip39History = [];
    } else {
      this.genRandomHistory = [];
    }
    this.showToast(t('已清空生成记录'));
  }

  // ---- Lifecycle & Foreground Hooks ----
  private purgeExpiredTrashItems(): void {
    const THIRTY_DAYS_MS = 30 * 24 * 60 * 60 * 1000;
    const nowMs = Date.now();
    let purgedCount = 0;
    const kept: VaultItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.deletedAt && it.deletedAt.length > 0) {
        const normalized = it.deletedAt.includes('T')
          ? it.deletedAt
          : it.deletedAt.replace(' ', 'T');
        const ts = Date.parse(normalized);
        if (!Number.isNaN(ts) && nowMs - ts >= THIRTY_DAYS_MS) {
          this.tombstones[it.id] = formatUpdatedAt();
          purgedCount += 1;
          continue;
        }
      }
      kept.push(it);
    }
    if (purgedCount > 0) {
      this.items = kept;
      this.persistVault(true);
    }
  }

  private lastActivityAt: number = Date.now();
  private onLockListener: (() => void) | null = null;
  suppressNextAutoBio: boolean = false;

  setOnLockListener(listener: (() => void) | null): void {
    this.onLockListener = listener;
  }

  recordUserActivity(): void {
    this.lastActivityAt = Date.now();
  }

  private autoLockLimitMs(): number {
    if (this.autoLock === '切后台立即锁定') {
      return 0;
    }
    if (this.autoLock === '1 分钟') {
      return 60000;
    }
    if (this.autoLock === '5 分钟') {
      return 300000;
    }
    if (this.autoLock === '15 分钟') {
      return 900000;
    }
    return 300000;
  }

  setSystemDarkMode(isDark: boolean): void {
    this.systemIsDark = isDark;
    this.applyResolvedTheme();
  }

  setThemePreference(pref: ThemePreference): void {
    this.themePreference = pref;
    this.applyResolvedTheme();
    this.saveMeta();
  }

  private applyResolvedTheme(): void {
    const nextTheme: ThemeMode =
      this.themePreference === 'dark' || (this.themePreference === 'system' && this.systemIsDark)
        ? 'dark'
        : 'light';
    this.theme = nextTheme;
    SecurityService.applyImmersiveSystemBars(nextTheme === 'dark');
  }

  setPrivacyOverlayVisible(visible: boolean): void {
    if (visible) {
      if (this.privacyMask && this.screen === 'home') {
        this.showPrivacyOverlay = true;
      }
    } else {
      this.showPrivacyOverlay = false;
    }
  }

  lockVault(showNotice: boolean = false, suppressAutoBio: boolean = true): void {
    if (this.screen !== 'home') {
      return;
    }
    if (this.syncDebounceTimer >= 0) {
      clearTimeout(this.syncDebounceTimer);
      this.syncDebounceTimer = -1;
    }
    this.showPrivacyOverlay = false;
    this.suppressNextAutoBio = suppressAutoBio;
    this.masterKeyB64 = '';
    this.items = [];
    this.folders = [];
    this.folderRecords = [];
    this.standaloneTotps = [];
    this.extraPayloadFields = {};
    this.tombstones = {};
    this.pendingMergeConflicts = [];
    this.pendingMergedJson = '';
    this.showWebDavConflict = false;
    this.pendingRemoteContent = '';
    this.pendingRemoteStat = null;
    this.genRandomHistory = [];
    this.genBip39History = [];
    SecurityService.clearSensitiveClipboardIfPending(false);
    this.sweepTempFiles();
    if (this.onLockListener) {
      this.onLockListener();
    }
    this.screen = 'unlock';
    if (showNotice) {
      this.showToast(t('已自动锁定'));
    }
  }

  checkForegroundIdleLock(): void {
    if (this.screen !== 'home' || !this.requireUnlock) {
      return;
    }
    const limitMs = this.autoLockLimitMs();
    if (limitMs <= 0) {
      return;
    }
    if (Date.now() - this.lastActivityAt >= limitMs) {
      this.lockVault(true, true);
    }
  }

  private onVaultUnlocked(): void {
    this.lastActivityAt = Date.now();
    this.purgeExpiredTrashItems();
    if (this.webdavConfigured && this.webdavAutoSync) {
      this.syncWebDav(false).catch(() => {});
    }
  }

  handleBackgroundEnter(): void {
    if (this.screen === 'home' && this.requireUnlock && this.autoLockLimitMs() === 0) {
      this.lockVault(false, false);
    }
  }

  handleForegroundResume(elapsedMs: number): void {
    SecurityService.clearSensitiveClipboardIfPending(true);
    if (this.screen !== 'home') {
      return;
    }
    if (this.requireUnlock) {
      const limitMs = this.autoLockLimitMs();
      if (elapsedMs >= limitMs) {
        this.lockVault(false, false);
        return;
      }
    }
    this.lastActivityAt = Date.now();
    // Vault stays unlocked on foreground → check WebDAV stat if auto-sync enabled
    if (this.webdavConfigured && this.webdavAutoSync) {
      this.syncWebDav(false).catch(() => {});
    }
  }

  // ---- Real Event-Driven Bidirectional WebDAV Sync ----
  private formatSyncClock(): string {
    const d = new Date();
    const mo = (d.getMonth() + 1).toString().padStart(2, '0');
    const da = d.getDate().toString().padStart(2, '0');
    const hh = d.getHours().toString().padStart(2, '0');
    const mm = d.getMinutes().toString().padStart(2, '0');
    return `${mo}-${da} ${hh}:${mm}`;
  }

  private isWebDavAuthError(err: Object): boolean {
    const raw = ((err as Error)?.message ?? `${err}`).trim().toLowerCase();
    return raw.includes('err_webdav_auth') || raw.includes('http 401') || raw.includes('http 403');
  }

  private statDiffersFromSnapshot(stat: WebDavStat): boolean {
    if (!stat.exists) {
      return false;
    }
    const etag = stat.etag ?? '';
    const lastMod = stat.last_modified ?? '';
    const size = stat.size ?? 0;
    const snap = this.webdavSnapshot;
    if (snap.etag.length === 0 && snap.lastModified.length === 0 && snap.size === 0) {
      return true;
    }
    return etag !== snap.etag || lastMod !== snap.lastModified || size !== snap.size;
  }

  private updateSnapshotFromStat(stat: WebDavStat): void {
    this.webdavSnapshot = {
      etag: stat.etag ?? '',
      lastModified: stat.last_modified ?? '',
      size: stat.size ?? 0,
    };
  }

  private getDecryptedWebDavCredentials(): PendingWebDavOnboarding | null {
    try {
      const stored = RustCoreBridge.getWebdavConfig(this.dataDir);
      if (!stored || stored.url.length === 0 || stored.passwordEnc.length === 0) {
        return null;
      }
      const pass = RustCoreBridge.decryptVault(stored.passwordEnc, this.masterKeyB64);
      return {
        url: stored.url,
        username: stored.username,
        password: pass,
      };
    } catch (_) {
      return null;
    }
  }

  private formatWebDavError(err: Object, isDownload: boolean = false): string {
    const raw = ((err as Error)?.message ?? `${err}`).trim();
    const lower = raw.toLowerCase();
    if (lower.includes('err_webdav_auth') || lower.includes('http 401') || lower.includes('http 403')) {
      return t('账号或应用专用密码错误，请检查授权信息');
    }
    if (
      lower.includes('dns') ||
      lower.includes('failed to lookup') ||
      lower.includes('name or service not known') ||
      lower.includes('no such host')
    ) {
      return t('无法解析服务器域名，请检查地址是否正确');
    }
    if (lower.includes('timed out') || lower.includes('timeout')) {
      return t('连接超时，请检查网络或服务器状态');
    }
    if (
      lower.includes('certificate') ||
      lower.includes('tls') ||
      lower.includes('ssl') ||
      lower.includes('handshake')
    ) {
      return t('服务器 HTTPS 证书异常，无法建立安全连接');
    }
    if (
      lower.includes('connection refused') ||
      lower.includes('connection reset') ||
      lower.includes('connect error') ||
      lower.includes('error trying to connect') ||
      lower.includes('client error (connect)')
    ) {
      return t('无法连接到服务器，请确认地址与端口已开启');
    }
    if (lower.includes('http 404') || lower.includes('err_webdav_not_found')) {
      return isDownload
        ? t('云端未找到备份文件，请确认路径或先在其他设备上传')
        : t('目标路径不存在，请先在网盘创建对应文件夹');
    }
    if (lower.includes('http 405') || lower.includes('http 409')) {
      return t('目标文件夹不存在或无写入权限，请先在网盘创建目录');
    }
    if (
      lower.includes('http 500') ||
      lower.includes('http 502') ||
      lower.includes('http 503') ||
      lower.includes('http 504')
    ) {
      return t('网盘服务器暂时不可用，请稍后重试');
    }
    if (lower.includes('err_webdav_url')) {
      return t('服务器地址格式不正确，请使用 https:// 开头');
    }
    if (lower.includes('err_webdav_empty')) {
      return t('本地保险箱尚未创建，无法上传');
    }
    if (lower.includes('err_webdav_net') || lower.includes('error sending request')) {
      return t('网络连接失败，请检查网络与服务器地址');
    }
    return raw.length > 0 ? raw : t('连接失败，请检查网络与配置');
  }

  async testWebDavConnection(url: string, username: string, passwordInput: string): Promise<boolean> {
    const u = url.trim();
    const usr = username.trim();
    let pass = passwordInput;
    if (pass.length === 0 && this.webdavConfigured && this.masterKeyB64.length > 0) {
      const saved = this.getDecryptedWebDavCredentials();
      if (saved) {
        pass = saved.password;
      }
    }
    if (u.length === 0 || usr.length === 0 || pass.length === 0) {
      this.showToast(t('请先填写完整地址、账号与授权密码'), true);
      return false;
    }
    if (!isValidWebDavUrl(u)) {
      this.showToast(t('请使用 https:// 开头的加密地址'), true);
      return false;
    }
    try {
      await RustCoreBridge.webdavTestAsync(u, usr, pass);
      this.showToast(t('连接测试成功'));
      return true;
    } catch (e) {
      this.showToast(this.formatWebDavError(e as Object, false), true);
      return false;
    }
  }

  saveWebDavSettings(url: string, username: string, passwordInput: string): boolean {
    const u = url.trim();
    const usr = username.trim();
    if (u.length === 0 || usr.length === 0) {
      this.showToast(t('请先填写完整地址、账号与授权密码'), true);
      return false;
    }
    if (!isValidWebDavUrl(u)) {
      this.showToast(t('仅支持 https:// 服务器地址'), true);
      return false;
    }
    let passwordEnc = '';
    if (passwordInput.length > 0) {
      passwordEnc = RustCoreBridge.encryptVault(passwordInput, this.masterKeyB64);
    } else if (this.webdavConfigured) {
      const existing = RustCoreBridge.getWebdavConfig(this.dataDir);
      if (existing && existing.passwordEnc.length > 0) {
        passwordEnc = existing.passwordEnc;
      }
    }
    if (passwordEnc.length === 0) {
      this.showToast(t('请先填写完整地址、账号与授权密码'), true);
      return false;
    }
    try {
      const normalized = normalizeWebDavUrlPreview(u);
      const urlChanged = this.webdavUrl.length > 0 && normalized !== this.webdavUrl;
      RustCoreBridge.saveWebdavConfig(this.dataDir, normalized, usr, passwordEnc);
      this.webdavConfigured = true;
      this.webdavUrl = normalized;
      this.webdavUser = usr;
      if (urlChanged) {
        this.webdavSnapshot = { etag: '', lastModified: '', size: 0 };
        this.webdavLastSync = '';
        try {
          RustCoreBridge.clearVaultBaseFile(this.dataDir);
        } catch (_) {
          // Ignore baseline clear error
        }
      }
      this.saveMeta();
      this.showToast(t('WebDAV 配置已加密保存'));
      return true;
    } catch (e) {
      this.showToast(this.formatWebDavError(e as Object, false), true);
      return false;
    }
  }

  setWebDavAutoSync(on: boolean): void {
    this.webdavAutoSync = on;
    this.saveMeta();
    this.showToast(on ? t('已开启自动同步') : t('已关闭自动同步'));
    if (on && this.webdavConfigured && this.webdavLocalDirty) {
      this.syncWebDav(false).catch(() => {});
    }
  }

  private saveCurrentVaultAsBase(): void {
    try {
      const raw = RustCoreBridge.loadVaultFile(this.dataDir);
      if (raw && raw.trim().length > 0) {
        RustCoreBridge.saveVaultBaseFile(this.dataDir, raw);
      }
    } catch (_) {
      // Ignore baseline save error
    }
  }

  disconnectWebDav(): void {
    if (this.syncDebounceTimer >= 0) {
      clearTimeout(this.syncDebounceTimer);
      this.syncDebounceTimer = -1;
    }
    try {
      RustCoreBridge.clearWebdavConfig(this.dataDir);
      RustCoreBridge.clearVaultBaseFile(this.dataDir);
    } catch (_) {
      // Ignore
    }
    this.webdavConfigured = false;
    this.webdavUrl = '';
    this.webdavUser = '';
    this.webdavLastSync = '';
    this.webdavLocalDirty = false;
    this.pendingMergeConflicts = [];
    this.pendingMergedJson = '';
    this.showWebDavConflict = false;
    this.webdavSnapshot = { etag: '', lastModified: '', size: 0 };
    this.saveMeta();
    this.showToast(t('已断开 WebDAV 同步'));
  }

  private scheduleDebouncedSync(): void {
    if (this.syncDebounceTimer >= 0) {
      clearTimeout(this.syncDebounceTimer);
    }
    this.syncDebounceTimer = setTimeout(() => {
      this.syncDebounceTimer = -1;
      this.syncWebDav(false).catch(() => {});
    }, 2000);
  }

  async syncWebDav(isManual: boolean): Promise<void> {
    if (!this.webdavConfigured || this.masterKeyB64.length === 0) {
      if (isManual) {
        this.showToast(t('请先保存服务器配置'), true);
      }
      return;
    }
    if (this.webdavSyncing) {
      return;
    }
    const creds = this.getDecryptedWebDavCredentials();
    if (!creds) {
      if (isManual) {
        this.showToast(t('请先保存服务器配置'), true);
      }
      return;
    }

    this.webdavSyncing = true;
    try {
      const stat = await RustCoreBridge.webdavStatAsync(creds.url, creds.username, creds.password);
      const remoteChanged = this.statDiffersFromSnapshot(stat);

      if (remoteChanged && !this.webdavLocalDirty) {
        const dl = await RustCoreBridge.webdavDownloadAsync(creds.url, creds.username, creds.password);
        this.applyRemoteDownload(dl.content, dl.stat, isManual);
      } else if (remoteChanged && this.webdavLocalDirty) {
        await this.performSmartMergeWithRemote(creds.url, creds.username, creds.password, isManual);
      } else if (!stat.exists || this.webdavLocalDirty) {
        const upStat = await RustCoreBridge.webdavUploadAsync(
          this.dataDir,
          creds.url,
          creds.username,
          creds.password
        );
        this.saveCurrentVaultAsBase();
        this.updateSnapshotFromStat(upStat);
        this.webdavLocalDirty = false;
        this.webdavLastSync = this.formatSyncClock();
        this.saveMeta();
        if (isManual) {
          this.showToast(t('已同步至云端'));
        }
      } else if (isManual) {
        this.webdavLastSync = this.formatSyncClock();
        this.saveMeta();
        this.showToast(t('云端与本机已是最新'));
      }
    } catch (e) {
      if (isManual || this.isWebDavAuthError(e as Object)) {
        this.showToast(this.formatWebDavError(e as Object, false), true);
      }
    } finally {
      this.webdavSyncing = false;
    }
  }

  private formatAutoMergeToast(stats: MergeStats): string {
    const isEn = t('保留本机') !== '保留本机';
    const parts: string[] = [];
    if (stats.autoAddedFromRemote > 0) {
      parts.push(isEn ? `+${stats.autoAddedFromRemote} added` : `新增 ${stats.autoAddedFromRemote}`);
    }
    if (stats.autoUpdatedFromRemote > 0) {
      parts.push(isEn ? `${stats.autoUpdatedFromRemote} updated` : `更新 ${stats.autoUpdatedFromRemote}`);
    }
    if (stats.autoDeletedFromRemote > 0) {
      parts.push(isEn ? `${stats.autoDeletedFromRemote} deleted` : `删除 ${stats.autoDeletedFromRemote}`);
    }
    if (parts.length === 0) {
      return t('已自动无损合并云端变更');
    }
    return isEn ? `Auto-merged: ${parts.join(', ')}` : `已自动合并：${parts.join('、')}`;
  }

  private async performSmartMergeWithRemote(
    url: string,
    username: string,
    password: string,
    isManual: boolean
  ): Promise<void> {
    const dl = await RustCoreBridge.webdavDownloadAsync(url, username, password);
    const parsed = this.parseVaultFileContent(dl.content);
    const sameSalt = parsed.salt.length === 0 || parsed.salt === this.saltB64;
    let remoteJson = '';
    if (sameSalt && this.masterKeyB64.length > 0) {
      try {
        remoteJson = RustCoreBridge.decryptVault(parsed.cipher, this.masterKeyB64);
      } catch (_) {
        remoteJson = '';
      }
    }
    if (remoteJson.length === 0) {
      this.pendingRemoteContent = dl.content;
      this.pendingRemoteStat = dl.stat;
      this.pendingRemoteMergeNeeded = true;
      this.showRemotePwdPrompt = true;
      return;
    }

    const localJson = this.buildVaultPayloadJson();
    let baseJson: string | undefined = undefined;
    try {
      const baseRaw = RustCoreBridge.loadVaultBaseFile(this.dataDir);
      if (baseRaw && baseRaw.trim().length > 0) {
        const bp = this.parseVaultFileContent(baseRaw);
        if (bp.salt.length === 0 || bp.salt === this.saltB64) {
          baseJson = RustCoreBridge.decryptVault(bp.cipher, this.masterKeyB64);
        }
      }
    } catch (_) {
      baseJson = undefined;
    }

    const merged = await RustCoreBridge.mergeVaultsAsync(localJson, remoteJson, baseJson);
    if (merged.conflicts.length === 0) {
      this.applyDecryptedPayloadJson(merged.mergedJson);
      this.persistVault(false);
      try {
        const upStat = await RustCoreBridge.webdavUploadAsync(this.dataDir, url, username, password);
        this.saveCurrentVaultAsBase();
        this.updateSnapshotFromStat(upStat);
        this.webdavLocalDirty = false;
        this.webdavLastSync = this.formatSyncClock();
        this.saveMeta();
        this.showToast(this.formatAutoMergeToast(merged.stats));
      } catch (e) {
        this.webdavLocalDirty = true;
        this.saveMeta();
        if (isManual || this.isWebDavAuthError(e as Object)) {
          this.showToast(this.formatWebDavError(e as Object, false), true);
        }
      }
    } else {
      this.pendingMergedJson = merged.mergedJson;
      this.pendingMergeConflicts = merged.conflicts;
      this.showWebDavConflict = true;
    }
  }

  async applyPendingMergeResolutions(choices: Record<string, string>): Promise<void> {
    const conflicts = this.pendingMergeConflicts;
    const mergedJson = this.pendingMergedJson;
    if (conflicts.length === 0 || mergedJson.length === 0) {
      this.showWebDavConflict = false;
      return;
    }
    const creds = this.getDecryptedWebDavCredentials();
    if (!creds) {
      this.showToast(t('请先保存服务器配置'), true);
      return;
    }
    this.showWebDavConflict = false;
    this.webdavSyncing = true;
    try {
      const finalJson = await RustCoreBridge.applyMergeResolutionsAsync(mergedJson, conflicts, choices);
      this.applyDecryptedPayloadJson(finalJson);
      this.persistVault(false);
      this.pendingMergeConflicts = [];
      this.pendingMergedJson = '';
      const upStat = await RustCoreBridge.webdavUploadAsync(
        this.dataDir,
        creds.url,
        creds.username,
        creds.password
      );
      this.saveCurrentVaultAsBase();
      this.updateSnapshotFromStat(upStat);
      this.webdavLocalDirty = false;
      this.webdavLastSync = this.formatSyncClock();
      this.saveMeta();
      this.showToast(t('已合并并同步至云端'));
    } catch (e) {
      this.webdavLocalDirty = true;
      this.saveMeta();
      this.showToast(this.formatWebDavError(e as Object, false), true);
    } finally {
      this.webdavSyncing = false;
    }
  }

  cancelPendingMerge(): void {
    this.showWebDavConflict = false;
    this.pendingMergeConflicts = [];
    this.pendingMergedJson = '';
  }

  private applyRemoteDownload(content: string, stat: WebDavStat, notify: boolean): void {
    const parsed = this.parseVaultFileContent(content);
    if (parsed.salt.length > 0 && parsed.salt === this.saltB64 && this.masterKeyB64.length > 0) {
      try {
        const plain = RustCoreBridge.decryptVault(parsed.cipher, this.masterKeyB64);
        this.applyDecryptedPayloadJson(plain);
        RustCoreBridge.saveVaultFile(this.dataDir, `${parsed.salt}:${parsed.cipher}`);
        try {
          RustCoreBridge.saveVaultBaseFile(this.dataDir, `${parsed.salt}:${parsed.cipher}`);
        } catch (_) {
          // Ignore baseline save error
        }
        this.updateSnapshotFromStat(stat);
        this.webdavLocalDirty = false;
        this.webdavLastSync = this.formatSyncClock();
        this.saveMeta();
        if (notify) {
          this.showToast(t('已从云端更新'));
        }
        return;
      } catch (_) {
        // Fall through to password prompt
      }
    }
    this.pendingRemoteContent = content;
    this.pendingRemoteStat = stat;
    this.pendingRemoteMergeNeeded = false;
    this.showRemotePwdPrompt = true;
  }

  async restoreFromWebDavOnboarding(url: string, username: string, password: string): Promise<boolean> {
    const u = url.trim();
    const usr = username.trim();
    if (u.length === 0 || usr.length === 0 || password.length === 0) {
      this.showToast(t('请先填写完整地址、账号与授权密码'), true);
      return false;
    }
    if (!isValidWebDavUrl(u)) {
      this.showToast(t('仅支持 https:// 服务器地址'), true);
      return false;
    }
    this.webdavSyncing = true;
    try {
      const dl = await RustCoreBridge.webdavDownloadAsync(u, usr, password);
      this.pendingRemoteContent = dl.content;
      this.pendingRemoteStat = dl.stat;
      this.pendingOnboardingWebDav = {
        url: normalizeWebDavUrlPreview(u),
        username: usr,
        password: password,
      };
      this.showRemotePwdPrompt = true;
      return true;
    } catch (e) {
      this.showToast(this.formatWebDavError(e as Object, true), true);
      return false;
    } finally {
      this.webdavSyncing = false;
    }
  }

  async submitRemoteMasterPassword(password: string): Promise<boolean> {
    if (password.length === 0) {
      this.showToast(t('请输入当前主密码'), true);
      return false;
    }
    try {
      // Preserve decrypted WebDAV password before masterKeyB64 rotates
      const prevWebDavCreds = !this.pendingOnboardingWebDav && this.webdavConfigured
        ? this.getDecryptedWebDavCredentials()
        : null;
      const needsMerge = this.pendingRemoteMergeNeeded && !this.pendingOnboardingWebDav;
      const localJson = needsMerge ? this.buildVaultPayloadJson() : '';
      const oldKey = this.masterKeyB64;
      const oldSalt = this.saltB64;

      const parsed = this.parseVaultFileContent(this.pendingRemoteContent);
      const saltToUse = parsed.salt.length > 0 ? parsed.salt : this.saltB64;
      const attempt = await this.tryDeriveAndDecryptAsync(password, saltToUse, parsed.cipher, 'argon2id');

      this.saltB64 = saltToUse;
      this.masterKeyB64 = attempt.keyB64;
      this.kdfType = attempt.kdf;
      this.hasVault = true;

      if (this.pendingOnboardingWebDav) {
        const ob = this.pendingOnboardingWebDav;
        const encPass = RustCoreBridge.encryptVault(ob.password, this.masterKeyB64);
        RustCoreBridge.saveWebdavConfig(this.dataDir, ob.url, ob.username, encPass);
        this.webdavConfigured = true;
        this.webdavUrl = ob.url;
        this.webdavUser = ob.username;
        this.pendingOnboardingWebDav = null;
      } else if (prevWebDavCreds) {
        try {
          const reEncPass = RustCoreBridge.encryptVault(prevWebDavCreds.password, this.masterKeyB64);
          RustCoreBridge.saveWebdavConfig(
            this.dataDir,
            prevWebDavCreds.url,
            prevWebDavCreds.username,
            reEncPass
          );
        } catch (_) {
          // Ignore re-encryption error
        }
      }

      const savedStat = this.pendingRemoteStat;
      this.pendingRemoteContent = '';
      this.pendingRemoteStat = null;
      this.pendingRemoteMergeNeeded = false;
      this.showRemotePwdPrompt = false;

      if (needsMerge && localJson.length > 0) {
        let baseJson: string | undefined = undefined;
        try {
          const baseRaw = RustCoreBridge.loadVaultBaseFile(this.dataDir);
          if (baseRaw && baseRaw.trim().length > 0) {
            const bp = this.parseVaultFileContent(baseRaw);
            if ((bp.salt.length === 0 || bp.salt === oldSalt) && oldKey.length > 0) {
              baseJson = RustCoreBridge.decryptVault(bp.cipher, oldKey);
            }
          }
        } catch (_) {
          baseJson = undefined;
        }
        const merged = await RustCoreBridge.mergeVaultsAsync(localJson, attempt.plain, baseJson);
        await this.persistWrappedMasterKey();
        if (merged.conflicts.length === 0) {
          this.applyDecryptedPayloadJson(merged.mergedJson);
          this.persistVault(false);
          if (prevWebDavCreds) {
            try {
              const upStat = await RustCoreBridge.webdavUploadAsync(
                this.dataDir,
                prevWebDavCreds.url,
                prevWebDavCreds.username,
                prevWebDavCreds.password
              );
              this.saveCurrentVaultAsBase();
              this.updateSnapshotFromStat(upStat);
              this.webdavLocalDirty = false;
              this.webdavLastSync = this.formatSyncClock();
              this.saveMeta();
              this.showToast(this.formatAutoMergeToast(merged.stats));
            } catch (e) {
              this.webdavLocalDirty = true;
              this.saveMeta();
              this.showToast(this.formatWebDavError(e as Object, false), true);
            }
          } else {
            this.saveCurrentVaultAsBase();
            if (savedStat) {
              this.updateSnapshotFromStat(savedStat);
            }
            this.webdavLocalDirty = false;
            this.webdavLastSync = this.formatSyncClock();
            this.saveMeta();
            this.showToast(this.formatAutoMergeToast(merged.stats));
          }
        } else {
          this.pendingMergedJson = merged.mergedJson;
          this.pendingMergeConflicts = merged.conflicts;
          this.showWebDavConflict = true;
          this.saveMeta();
        }
        return true;
      }

      this.applyDecryptedPayloadJson(attempt.plain);
      RustCoreBridge.saveVaultFile(this.dataDir, `${saltToUse}:${parsed.cipher}`);
      try {
        RustCoreBridge.saveVaultBaseFile(this.dataDir, `${saltToUse}:${parsed.cipher}`);
      } catch (_) {
        // Ignore baseline save error
      }
      if (savedStat) {
        this.updateSnapshotFromStat(savedStat);
      }
      this.webdavLocalDirty = false;
      this.webdavLastSync = this.formatSyncClock();
      await this.persistWrappedMasterKey();
      if (this.screen !== 'home') {
        this.screen = 'home';
        this.activeTab = 'vault';
      }
      this.showToast(t('已下载云端版本并更新本机'));
      return true;
    } catch (_) {
      this.showToast(t('主密码不正确'), true);
      return false;
    }
  }

  cancelRemoteMasterPassword(): void {
    this.pendingRemoteContent = '';
    this.pendingRemoteStat = null;
    this.pendingRemoteMergeNeeded = false;
    this.pendingOnboardingWebDav = null;
    this.showRemotePwdPrompt = false;
  }

  // ---- Import & Export ----
  async parseImportFile(
    source: ImportSourceKey,
    tempPath: string,
    password: string,
    keyfilePath?: string
  ): Promise<ImportParseResult> {
    if (source === 'kdbx') {
      const hasKeyfile = keyfilePath !== undefined && keyfilePath.trim().length > 0;
      if (password.length === 0 && !hasKeyfile) {
        return {
          needsPassword: true,
          items: [],
          folders: [],
          totpCount: 0,
          badge: 'KeePass (.kdbx)',
        };
      }
      const rawJson = await RustCoreBridge.importKdbxAsync(tempPath, password, keyfilePath);
      const parsed = JSON.parse(rawJson) as Record<string, Object>;
      const rawItems = parsed['items'] as Array<Object>;
      const items: VaultItem[] = [];
      const folderSet: Set<string> = new Set<string>();
      let totpCount = 0;
      if (Array.isArray(rawItems)) {
        for (let i = 0; i < rawItems.length; i++) {
          const r = rawItems[i] as Record<string, Object>;
          const folder = normalizeFolderName(asStr(r, 'folder'));
          if (folder !== DEFAULT_FOLDER) {
            folderSet.add(folder);
          }
          let otpSec = '';
          let explicitType = '';
          let cardName = '';
          let cardNumber = '';
          let cardExpiry = '';
          let cardCvv = '';
          let identityName = '';
          let identityEmail = '';
          let identityPhone = '';
          let identityAddress = '';
          const customRec: Record<string, string> = {};

          const custom = r['custom'];
          if (custom && typeof custom === 'object') {
            const cRec = custom as Record<string, Object>;
            const otpVal = asStr(cRec, 'otp');
            if (otpVal.startsWith('otpauth://')) {
              try {
                const parsedOtp = RustCoreBridge.parseOtpauthUri(otpVal);
                otpSec = parsedOtp.secret;
              } catch (_) {
                otpSec = '';
              }
            } else if (otpVal.length > 0) {
              otpSec = otpVal;
            }

            explicitType = asStr(cRec, 'SecureVaultType').trim();
            cardName = asStr(cRec, '持卡人');
            cardNumber = asStr(cRec, '卡号');
            cardExpiry = asStr(cRec, '有效期');
            cardCvv = asStr(cRec, 'CVV');
            identityName = asStr(cRec, '姓名');
            identityEmail = asStr(cRec, '邮箱');
            identityPhone = asStr(cRec, '电话');
            identityAddress = asStr(cRec, '地址');

            const cKeys = Object.keys(cRec);
            for (let kIdx = 0; kIdx < cKeys.length; kIdx++) {
              const ck = cKeys[kIdx];
              if (ck === 'otp' || ck === 'SecureVaultType') {
                continue;
              }
              const cv = asStr(cRec, ck);
              if (cv.length > 0) {
                customRec[ck] = cv;
              }
            }
          }
          if (otpSec.length > 0) {
            totpCount += 1;
          }

          const username = asStr(r, 'username');
          const pwd = asStr(r, 'password');
          const url = asStr(r, 'url');
          const notes = asStr(r, 'notes');
          const hasLoginCore =
            username.length > 0 || pwd.length > 0 || url.length > 0 || otpSec.length > 0;

          let resolvedType: ItemType = 'login';
          if (
            explicitType === 'login' ||
            explicitType === 'card' ||
            explicitType === 'note' ||
            explicitType === 'identity'
          ) {
            resolvedType = explicitType;
          } else if (
            (cardNumber.length > 0 && (cardExpiry.length > 0 || cardCvv.length > 0)) ||
            (!hasLoginCore &&
              (cardNumber.length > 0 ||
                cardExpiry.length > 0 ||
                cardCvv.length > 0 ||
                cardName.length > 0))
          ) {
            resolvedType = 'card';
          } else if (
            !hasLoginCore &&
            (identityName.length > 0 ||
              identityEmail.length > 0 ||
              identityPhone.length > 0 ||
              identityAddress.length > 0)
          ) {
            resolvedType = 'identity';
          } else if (!hasLoginCore && notes.length > 0) {
            resolvedType = 'note';
          }

          // Only strip structured keys that are actually mapped to the resolved template type;
          // preserve all other custom fields untouched (zero data loss for 3rd-party KeePass files).
          const extraCustom: Record<string, string> = {};
          let extraCustomCount = 0;
          const allCustomKeys = Object.keys(customRec);
          for (let kIdx = 0; kIdx < allCustomKeys.length; kIdx++) {
            const ck = allCustomKeys[kIdx];
            if (
              resolvedType === 'card' &&
              (ck === '持卡人' || ck === '卡号' || ck === '有效期' || ck === 'CVV')
            ) {
              continue;
            }
            if (
              resolvedType === 'identity' &&
              (ck === '姓名' || ck === '邮箱' || ck === '电话' || ck === '地址')
            ) {
              continue;
            }
            extraCustom[ck] = customRec[ck];
            extraCustomCount += 1;
          }

          items.push({
            id: `imp_kdbx_${Date.now()}_${i}`,
            type: resolvedType,
            title: asStr(r, 'title') || 'Untitled',
            folder: folder,
            username: username.length > 0 ? username : undefined,
            password: pwd.length > 0 ? pwd : undefined,
            url: url.length > 0 ? url : undefined,
            notes: notes.length > 0 ? notes : undefined,
            otpSecret: otpSec.length > 0 ? otpSec : undefined,
            cardName: resolvedType === 'card' && cardName.length > 0 ? cardName : undefined,
            cardNumber: resolvedType === 'card' && cardNumber.length > 0 ? cardNumber : undefined,
            cardExpiry: resolvedType === 'card' && cardExpiry.length > 0 ? cardExpiry : undefined,
            cardCvv: resolvedType === 'card' && cardCvv.length > 0 ? cardCvv : undefined,
            identityName:
              resolvedType === 'identity' && identityName.length > 0 ? identityName : undefined,
            identityEmail:
              resolvedType === 'identity' && identityEmail.length > 0 ? identityEmail : undefined,
            identityPhone:
              resolvedType === 'identity' && identityPhone.length > 0 ? identityPhone : undefined,
            identityAddress:
              resolvedType === 'identity' && identityAddress.length > 0
                ? identityAddress
                : undefined,
            customFields: extraCustomCount > 0 ? extraCustom : undefined,
            isFavorite: asBool(r, 'favorite'),
            expiresAt: asOptStr(r, 'expiresAt'),
            updatedAt: formatUpdatedAt(),
            strength: evaluatePasswordStrength(pwd),
          });
        }
      }
      return {
        needsPassword: false,
        items: items,
        folders: Array.from(folderSet),
        totpCount: totpCount,
        badge: 'KeePass (.kdbx)',
      };
    }

    const content = RustCoreBridge.readExportFile(tempPath);
    const trimmed = content.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      const obj = JSON.parse(trimmed) as Record<string, Object>;
      if (asBool(obj, 'isEncrypted')) {
        if (password.length === 0) {
          return {
            needsPassword: true,
            items: [],
            folders: [],
            totpCount: 0,
            badge: t('锁匣加密备份 (.json)'),
          };
        }
        const salt = asStr(obj, 'salt');
        const encPayload = asStr(obj, 'encryptedPayload');
        const kdfHint = asStr(obj, 'kdf') === 'pbkdf2' ? 'pbkdf2' : 'argon2id';
        const attempt = await this.tryDeriveAndDecryptAsync(password, salt, encPayload, kdfHint);
        const expectedSum = asStr(obj, 'checksum');
        if (expectedSum.length > 0) {
          const actualSum = RustCoreBridge.computeSha256(attempt.plain);
          if (actualSum !== expectedSum) {
            throw new Error('ERR_CHECKSUM_MISMATCH');
          }
        }
        const plainObj = JSON.parse(attempt.plain) as Record<string, Object>;
        return this.extractItemsFromPlainJson(plainObj, t('锁匣加密备份 (.json)'));
      }
      return this.extractItemsFromPlainJson(obj, 'JSON');
    }

    // Parse CSV (Chrome / Edge / Safari / Firefox / Bitwarden)
    return this.parseCsvImport(trimmed);
  }

  private extractItemsFromPlainJson(
    obj: Record<string, Object>,
    badge: string
  ): ImportParseResult {
    const rawList = (obj['vaultItems'] ?? obj['items']) as Array<Object>;
    const items: VaultItem[] = [];
    const folderSet: Set<string> = new Set<string>();
    const standaloneTotps: StandaloneTotp[] = [];
    let totpCount = 0;

    if (Array.isArray(rawList)) {
      for (let i = 0; i < rawList.length; i++) {
        const r = rawList[i] as Record<string, Object>;
        // Handle Bitwarden export shape if `login` nested object exists
        const loginObj = r['login'];
        if (loginObj && typeof loginObj === 'object' && !Array.isArray(loginObj)) {
          const lRec = loginObj as Record<string, Object>;
          const pwd = asStr(lRec, 'password');
          const totp = asStr(lRec, 'totp');
          let bwUrl = '';
          const uris = lRec['uris'];
          if (Array.isArray(uris) && uris.length > 0 && uris[0] && typeof uris[0] === 'object') {
            bwUrl = asStr(uris[0] as Record<string, Object>, 'uri');
          }
          if (totp.length > 0) {
            totpCount += 1;
          }
          items.push({
            id: `imp_bw_${Date.now()}_${i}`,
            type: 'login',
            title: asStr(r, 'name') || bwUrl || 'Untitled',
            folder: DEFAULT_FOLDER,
            username: asStr(lRec, 'username'),
            password: pwd,
            url: bwUrl,
            notes: asStr(r, 'notes'),
            otpSecret: totp.length > 0 ? totp : undefined,
            updatedAt: formatUpdatedAt(),
            strength: evaluatePasswordStrength(pwd),
          });
        } else {
          const parsed = this.parseItemFromRaw(r, `imp_json_${Date.now()}_${i}`);
          if (parsed.folder !== DEFAULT_FOLDER) {
            folderSet.add(parsed.folder);
          }
          if (parsed.otpSecret && parsed.otpSecret.length > 0) {
            totpCount += 1;
          }
          items.push(parsed);
        }
      }
    }

    const rawTotps = obj['standaloneTotps'] as Array<Object>;
    if (Array.isArray(rawTotps)) {
      for (let i = 0; i < rawTotps.length; i++) {
        const tr = rawTotps[i] as Record<string, Object>;
        const sec = asStr(tr, 'secret').trim();
        if (sec.length === 0) {
          continue;
        }
        standaloneTotps.push({
          id: asStr(tr, 'id') || `totp_imp_${Date.now()}_${i}`,
          issuer: asStr(tr, 'issuer'),
          account: asStr(tr, 'account'),
          secret: sec,
        });
        totpCount += 1;
      }
    }

    return {
      needsPassword: false,
      items: items,
      folders: Array.from(folderSet),
      totpCount: totpCount,
      badge: badge,
      standaloneTotps: standaloneTotps,
    };
  }

  private parseCsvRows(input: string): string[][] {
    const clean = input.startsWith('\uFEFF') ? input.slice(1) : input;
    const rows: string[][] = [];
    let currentRow: string[] = [];
    let field = '';
    let inQuotes = false;
    for (let i = 0; i < clean.length; i++) {
      const ch = clean.charAt(i);
      if (inQuotes) {
        if (ch === '"') {
          if (i + 1 < clean.length && clean.charAt(i + 1) === '"') {
            field += '"';
            i += 1;
          } else {
            inQuotes = false;
          }
        } else {
          field += ch;
        }
      } else {
        if (ch === '"') {
          inQuotes = true;
        } else if (ch === ',') {
          currentRow.push(field);
          field = '';
        } else if (ch === '\r') {
          // Skip CR
        } else if (ch === '\n') {
          currentRow.push(field);
          field = '';
          if (currentRow.some((c: string) => c.trim().length > 0)) {
            rows.push(currentRow);
          }
          currentRow = [];
        } else {
          field += ch;
        }
      }
    }
    if (field.length > 0 || currentRow.length > 0) {
      currentRow.push(field);
      if (currentRow.some((c: string) => c.trim().length > 0)) {
        rows.push(currentRow);
      }
    }
    return rows;
  }

  private parseCsvImport(csvText: string): ImportParseResult {
    const rows = this.parseCsvRows(csvText);
    if (rows.length < 2) {
      return { needsPassword: false, items: [], folders: [], totpCount: 0, badge: 'CSV' };
    }
    const headers = rows[0].map((h: string) => h.trim().toLowerCase());
    const idxTitle = headers.findIndex((h: string) =>
      h === 'name' || h === 'title' || h === '名称' || h === '标题' || h === 'service'
    );
    const idxUrl = headers.findIndex((h: string) =>
      h === 'url' || h === 'login_uri' || h === 'website' || h === 'uri' || h === 'origin' || h === '网址'
    );
    const idxUser = headers.findIndex((h: string) =>
      h === 'username' || h === 'login_username' || h === 'user' || h === 'email' || h === '账号' || h === '用户名'
    );
    const idxPass = headers.findIndex((h: string) =>
      h === 'password' || h === 'login_password' || h === 'pass' || h === '密码'
    );
    const idxNote = headers.findIndex((h: string) =>
      h === 'note' || h === 'notes' || h === 'extra' || h === '备注'
    );
    const idxFolder = headers.findIndex((h: string) =>
      h === 'folder' || h === 'grouping' || h === 'group' || h === 'vault' || h === '分组' || h === '文件夹'
    );
    const idxOtp = headers.findIndex((h: string) =>
      h === 'otpauth' || h === 'totp' || h === 'login_totp' || h === 'otp' || h === 'one-time password' || h === 'two_factor'
    );
    const idxFav = headers.findIndex((h: string) =>
      h === 'fav' || h === 'favorite' || h === 'isfavorite' || h === '收藏'
    );
    const idxType = headers.findIndex((h: string) =>
      h === 'type' || h === '类型'
    );

    const items: VaultItem[] = [];
    const folderSet: Set<string> = new Set<string>();
    let totpCount = 0;
    for (let i = 1; i < rows.length; i++) {
      const cols = rows[i];
      const getCol = (idx: number): string => (idx >= 0 && idx < cols.length ? cols[idx].trim() : '');
      const title = getCol(idxTitle) || getCol(idxUrl) || getCol(idxUser);
      const user = getCol(idxUser);
      const pass = getCol(idxPass);
      const url = getCol(idxUrl);
      const notes = getCol(idxNote);
      const folder = normalizeFolderName(getCol(idxFolder));
      if (folder !== DEFAULT_FOLDER) {
        folderSet.add(folder);
      }
      if (title.length === 0 && user.length === 0 && pass.length === 0 && notes.length === 0) {
        continue;
      }
      const rawOtp = getCol(idxOtp);
      let otpSecret = rawOtp;
      if (rawOtp.length > 0 && (rawOtp.toLowerCase().startsWith('otpauth://') || rawOtp.toLowerCase().startsWith('steam://'))) {
        try {
          otpSecret = RustCoreBridge.parseOtpauthUri(rawOtp).secret;
        } catch (_) {
          otpSecret = rawOtp;
        }
      }
      if (otpSecret.length > 0) {
        totpCount += 1;
      }
      const favRaw = getCol(idxFav).toLowerCase();
      const isFav = favRaw === '1' || favRaw === 'true' || favRaw === 'yes';
      const typeRaw = getCol(idxType).toLowerCase();
      const resolvedType: ItemType = (typeRaw.includes('note') || (url.length === 0 && user.length === 0 && pass.length === 0 && notes.length > 0))
        ? 'note'
        : 'login';
      items.push({
        id: `imp_csv_${Date.now()}_${i}`,
        type: resolvedType,
        title: title.length > 0 ? title : `Item ${i}`,
        folder: folder,
        username: user,
        password: pass,
        url: url,
        notes: notes,
        otpSecret: otpSecret.length > 0 ? otpSecret : undefined,
        isFavorite: isFav,
        updatedAt: formatUpdatedAt(),
        strength: evaluatePasswordStrength(pass),
      });
    }
    return {
      needsPassword: false,
      items: items,
      folders: Array.from(folderSet),
      totpCount: totpCount,
      badge: 'CSV',
    };
  }

  async executeImport(
    incoming: VaultItem[],
    strategy: ImportStrategy,
    onboardingMasterPwd?: string,
    incomingTotps?: StandaloneTotp[]
  ): Promise<number> {
    // If importing during onboarding, require a user-provided >= 8-char master password (no hardcoded fallback)
    let createdNewVault = false;
    if (this.masterKeyB64.length === 0) {
      if (!onboardingMasterPwd || onboardingMasterPwd.length < 8) {
        this.showToast(t('主密码至少 8 位'), true);
        return -1;
      }
      this.saltB64 = RustCoreBridge.generateSalt();
      this.kdfType = 'argon2id';
      this.masterKeyB64 = await RustCoreBridge.deriveMasterKeyAsync(
        onboardingMasterPwd,
        this.saltB64,
        'argon2id'
      );
      this.hasVault = true;
      createdNewVault = true;
    }

    const active = this.items.filter((i: VaultItem) => !i.deletedAt);
    const dedupKeyOf = (it: VaultItem): string => {
      const sub = (it.username && it.username.length > 0)
        ? it.username
        : (it.cardNumber && it.cardNumber.length > 0 ? it.cardNumber : '');
      return `${it.title}|${sub}`;
    };
    const existingKeys: Set<string> = new Set<string>();
    for (let i = 0; i < active.length; i++) {
      existingKeys.add(dedupKeyOf(active[i]));
    }

    const nowStr = formatUpdatedAt();
    const prepared: VaultItem[] = [];
    for (let i = 0; i < incoming.length; i++) {
      const r = incoming[i];
      r.id = `imp_${Date.now()}_${i}`;
      r.folder = normalizeFolderName(r.folder);
      r.updatedAt = nowStr;
      r.strength = evaluatePasswordStrength(r.password ?? '');
      prepared.push(r);
    }

    let addedCount = 0;
    const totpsToImport = incomingTotps ?? [];
    if (strategy === 'overwrite') {
      this.items = prepared;
      this.folderRecords = [];
      this.standaloneTotps = totpsToImport.map((tp: StandaloneTotp, idx: number): StandaloneTotp => ({
        id: `totp_imp_${Date.now()}_${idx}`,
        issuer: tp.issuer,
        account: tp.account,
        secret: tp.secret,
      }));
      addedCount = prepared.length;
    } else if (strategy === 'skip') {
      const unique: VaultItem[] = [];
      for (let i = 0; i < prepared.length; i++) {
        const r = prepared[i];
        if (!existingKeys.has(dedupKeyOf(r))) {
          unique.push(r);
        }
      }
      this.items = [...unique, ...this.items];
      addedCount = unique.length;
      if (totpsToImport.length > 0) {
        const existingSecrets: Set<string> = new Set<string>(
          this.standaloneTotps.map((tp: StandaloneTotp) => tp.secret.trim().toUpperCase())
        );
        const newTotps: StandaloneTotp[] = [];
        for (let i = 0; i < totpsToImport.length; i++) {
          const tp = totpsToImport[i];
          const secKey = tp.secret.trim().toUpperCase();
          if (secKey.length > 0 && !existingSecrets.has(secKey)) {
            existingSecrets.add(secKey);
            newTotps.push({
              id: `totp_imp_${Date.now()}_${i}`,
              issuer: tp.issuer,
              account: tp.account,
              secret: tp.secret,
            });
          }
        }
        if (newTotps.length > 0) {
          this.standaloneTotps = [...newTotps, ...this.standaloneTotps];
        }
      }
    } else {
      this.items = [...prepared, ...this.items];
      addedCount = prepared.length;
      if (totpsToImport.length > 0) {
        const mergedTotps = totpsToImport.map((tp: StandaloneTotp, idx: number): StandaloneTotp => ({
          id: `totp_imp_${Date.now()}_${idx}`,
          issuer: tp.issuer,
          account: tp.account,
          secret: tp.secret,
        }));
        this.standaloneTotps = [...mergedTotps, ...this.standaloneTotps];
      }
    }

    // Sync folderRecords with imported folders
    const existingFolders: Set<string> = new Set<string>(this.folderRecords.map((f: VaultFolder) => f.name));
    for (let i = 0; i < this.items.length; i++) {
      const fn = normalizeFolderName(this.items[i].folder);
      if (fn !== DEFAULT_FOLDER && !existingFolders.has(fn)) {
        existingFolders.add(fn);
        this.folderRecords.push({ id: `folder_imp_${Date.now()}_${i}`, name: fn, icon: 'folder' });
      }
    }
    this.folders = this.folderRecords.map((f: VaultFolder) => f.name);

    this.persistVault();
    if (createdNewVault) {
      await this.persistWrappedMasterKey();
    } else {
      this.saveMeta();
    }
    if (this.screen !== 'home') {
      this.screen = 'home';
      this.activeTab = 'vault';
    }
    const msg =
      strategy === 'overwrite'
        ? tf('已覆盖导入 {n} 条凭证', 'Overwritten with {n} credentials', { 'n': addedCount })
        : (addedCount === 0 && totpsToImport.length > 0)
          ? tf('已批量导入 {n} 个 2FA 令牌', 'Imported {n} 2FA tokens', { 'n': totpsToImport.length })
          : tf('已成功导入 {n} 条凭证', 'Imported {n} credentials', { 'n': addedCount });
    this.showToast(msg);
    return addedCount;
  }

  exportEncryptedJsonToTemp(tempPath: string): void {
    const serializedItems: Array<Record<string, Object>> = [];
    for (let i = 0; i < this.items.length; i++) {
      if (!this.items[i].deletedAt) {
        serializedItems.push(this.serializeItemToRecord(this.items[i]));
      }
    }
    const plainPayload: Record<string, Object> = {
      'version': '1.0.0',
      'exportedAt': new Date().toISOString(),
      'folders': this.folderRecords as Object,
      'vaultItems': serializedItems as Object,
      'standaloneTotps': this.standaloneTotps as Object,
    };
    const plainStr = JSON.stringify(plainPayload);
    const checksum = RustCoreBridge.computeSha256(plainStr);
    const encPayload = RustCoreBridge.encryptVault(plainStr, this.masterKeyB64);

    const envelope: Record<string, Object> = {
      'isEncrypted': true,
      'version': '1.0.0',
      'kdf': this.kdfType,
      'salt': this.saltB64,
      'checksum': checksum,
      'encryptedPayload': encPayload,
      'hint': 'SecureVault Encrypted Backup',
    };
    RustCoreBridge.writeExportFile(tempPath, JSON.stringify(envelope, null, 2));
  }

  async exportKdbxToTemp(tempPath: string, password: string): Promise<void> {
    const serializedItems: Array<Record<string, Object>> = [];
    for (let i = 0; i < this.items.length; i++) {
      if (!this.items[i].deletedAt) {
        serializedItems.push(this.serializeItemToRecord(this.items[i]));
      }
    }
    const itemsJson = JSON.stringify({ 'items': serializedItems });
    await RustCoreBridge.exportKdbxAsync(tempPath, itemsJson, password);
  }

  // ---- Toast (desktop-unified top banner HUD via non-modal custom dialog, always above bindSheet) ----
  showToast(msg: string, isWarn: boolean = false): void {
    this.toastMsg = msg;
    this.toastIsWarn = isWarn;
    this.toastVisible = false;
    try {
      if (ToastHud.isReady()) {
        let level: ToastLevel = 'success';
        if (isWarn) {
          const isErr = /失败|不正确|错误|无效|无法|failed|incorrect|invalid|error/i.test(msg);
          level = isErr ? 'error' : 'warning';
        }
        ToastHud.show(msg, level, this.theme === 'dark');
        return;
      }
      promptAction.showToast({
        message: `${isWarn ? '! ' : '✓ '}${msg}`,
        duration: 2400,
      });
    } catch (_) {
      // Ignore if UI context is not ready yet
    }
  }
}

export const vaultStore = new VaultStore();
