import { userAuth } from '@kit.UserAuthenticationKit';
import { vibrator } from '@kit.SensorServiceKit';
import { huks } from '@kit.UniversalKeystoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { bundleManager, common, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { t } from '../i18n/AppI18n';
import { PickedFileInfo } from '../models/VaultModels';

const HUKS_KEY_ALIAS = 'suoxia_master_wrap_key';
const HUKS_BIO_KEY_ALIAS = 'suoxia_master_bio_wrap_key_v1';
const HUKS_AAD_BYTES: Uint8Array = new Uint8Array([83, 85, 79, 88, 73, 65]); // "SUOXIA"
const HUKS_GCM_TAG_LEN = 16;

export type BiometricAuthOutcome = 'success' | 'switch_custom' | 'cancelled' | 'failed';

export interface BioUnwrapResult {
  outcome: BiometricAuthOutcome;
  key: string;
}

interface ChallengeAuthResult {
  outcome: BiometricAuthOutcome;
  token: Uint8Array | null;
}

export interface UpdateCheckResult {
  status: 'update_available' | 'up_to_date' | 'error';
  latestVersion: string;
  releaseUrl: string;
}

function compareSemver(remoteRaw: string, localRaw: string): number {
  const clean = (v: string): number[] =>
    v.trim().replace(/^[vV]/, '').split('-')[0].split('.').map((n: string) => {
      const parsed = parseInt(n, 10);
      return isNaN(parsed) ? 0 : parsed;
    });
  const r = clean(remoteRaw);
  const l = clean(localRaw);
  const len = Math.max(r.length, l.length);
  for (let i = 0; i < len; i++) {
    const rv = i < r.length ? r[i] : 0;
    const lv = i < l.length ? l[i] : 0;
    if (rv !== lv) {
      return rv > lv ? 1 : -1;
    }
  }
  return 0;
}

export class SecurityService {
  private static mainWindow: window.Window | null = null;
  private static bottomSafeInsetVp: number = 24;
  private static biometricBusyCount: number = 0;

  static isBiometricInProgress(): boolean {
    return SecurityService.biometricBusyCount > 0;
  }

  static attachWindow(win: window.Window): void {
    SecurityService.mainWindow = win;
    SecurityService.refreshBottomSafeInset(win);
    try {
      win.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
        if (
          data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR ||
          data.type === window.AvoidAreaType.TYPE_SYSTEM
        ) {
          SecurityService.refreshBottomSafeInset(win);
        }
      });
    } catch (_) {
      // Ignore on devices/previewers where avoidAreaChange is unavailable
    }
  }

  private static refreshBottomSafeInset(win: window.Window): void {
    try {
      const indPx = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height;
      const sysPx = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).bottomRect.height;
      const maxPx = Math.max(indPx, sysPx);
      const density = display.getDefaultDisplaySync().densityPixels || 3;
      if (maxPx > 0) {
        SecurityService.bottomSafeInsetVp = Math.round(maxPx / density);
      } else {
        SecurityService.bottomSafeInsetVp = 0;
      }
    } catch (_) {
      // Keep fallback value
    }
  }

  /**
   * Returns bottom padding (in vp) that equals `extraVp` of visible breathing space
   * above the device's real system navigation indicator / 3-button nav bar.
   */
  static sheetBottomPad(extraVp: number = 24): number {
    return extraVp + SecurityService.bottomSafeInsetVp;
  }

  static applyImmersiveSystemBars(isDark: boolean): void {
    if (!SecurityService.mainWindow) {
      return;
    }
    const fgColor = isDark ? '#F8FAFC' : '#0F172A';
    const bgColor = isDark ? '#0B0F19' : '#F2F2F7';
    try {
      SecurityService.mainWindow.setWindowBackgroundColor(bgColor);
    } catch (_) {
      // ignore on unsupported window states
    }
    SecurityService.mainWindow.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: fgColor,
      navigationBarContentColor: fgColor,
      isStatusBarLightIcon: isDark,
      isNavigationBarLightIcon: isDark,
    }).catch(() => {});
  }

  static setPrivacyMode(enabled: boolean): void {
    if (SecurityService.mainWindow) {
      SecurityService.mainWindow.setWindowPrivacyMode(enabled).catch(() => {});
    }
  }

  private static clipboardClearTimer: number = -1;
  private static lastSensitiveCopyAt: number = 0;
  private static lastSensitiveChangeCount: number = -1;
  private static externalActivityBusyCount: number = 0;

  static isExternalActivityInProgress(): boolean {
    return SecurityService.externalActivityBusyCount > 0;
  }

  static copySensitive(text: string): void {
    if (SecurityService.clipboardClearTimer >= 0) {
      clearTimeout(SecurityService.clipboardClearTimer);
      SecurityService.clipboardClearTimer = -1;
    }
    const pb = pasteboard.getSystemPasteboard();
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pb.setData(data).then(() => {
      if (SecurityService.clipboardClearTimer >= 0) {
        clearTimeout(SecurityService.clipboardClearTimer);
        SecurityService.clipboardClearTimer = -1;
      }
      let expectedCount = -1;
      try {
        expectedCount = pb.getChangeCount();
      } catch (_) {
        expectedCount = -1;
      }
      SecurityService.lastSensitiveCopyAt = Date.now();
      SecurityService.lastSensitiveChangeCount = expectedCount;
      SecurityService.clipboardClearTimer = setTimeout(() => {
        SecurityService.clipboardClearTimer = -1;
        SecurityService.clearSensitiveClipboardIfPending(false);
      }, 60000);
    }).catch(() => {});
  }

  static clearSensitiveClipboardIfPending(onlyIfExpired: boolean = false): void {
    if (SecurityService.lastSensitiveCopyAt <= 0) {
      return;
    }
    if (onlyIfExpired && Date.now() - SecurityService.lastSensitiveCopyAt < 60000) {
      return;
    }
    if (SecurityService.clipboardClearTimer >= 0) {
      clearTimeout(SecurityService.clipboardClearTimer);
      SecurityService.clipboardClearTimer = -1;
    }
    const expectedCount = SecurityService.lastSensitiveChangeCount;
    SecurityService.lastSensitiveCopyAt = 0;
    SecurityService.lastSensitiveChangeCount = -1;
    try {
      const pb = pasteboard.getSystemPasteboard();
      if (expectedCount < 0 || pb.getChangeCount() === expectedCount) {
        pb.clearData().catch(() => {});
      }
    } catch (_) {
      // Ignore pasteboard clear failures when app is suspended
    }
  }

  static openExternalUrl(context: common.UIAbilityContext, url: string): boolean {
    const trimmed = url.trim();
    const lower = trimmed.toLowerCase();
    if (!lower.startsWith('https://') && !lower.startsWith('http://')) {
      return false;
    }
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: trimmed,
      };
      context.startAbility(want).catch(() => {});
      return true;
    } catch (_) {
      return false;
    }
  }

  private static cachedAppVersion: string = '';

  static isVersionNewer(remoteRaw: string, localRaw: string): boolean {
    return compareSemver(remoteRaw, localRaw) > 0;
  }

  static getAppVersion(): string {
    if (SecurityService.cachedAppVersion.length > 0) {
      return SecurityService.cachedAppVersion;
    }
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      const ver = (info.versionName ?? '').trim();
      if (ver.length > 0) {
        SecurityService.cachedAppVersion = ver;
        return ver;
      }
    } catch (_) {
      // Fallback below if bundle info is unavailable
    }
    return '1.0.0';
  }

  static async checkLatestRelease(
    currentVersion: string,
    apiUrl: string,
    fallbackUrl: string
  ): Promise<UpdateCheckResult> {
    const req = http.createHttp();
    try {
      const resp = await req.request(apiUrl, {
        method: http.RequestMethod.GET,
        header: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': `SecureVault-Mobile/${currentVersion}`,
        },
        connectTimeout: 10000,
        readTimeout: 10000,
        expectDataType: http.HttpDataType.STRING,
      });
      if (resp.responseCode === 404) {
        return { status: 'up_to_date', latestVersion: `v${currentVersion}`, releaseUrl: fallbackUrl };
      }
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        return { status: 'error', latestVersion: '', releaseUrl: fallbackUrl };
      }
      const rawText = typeof resp.result === 'string' ? resp.result : `${resp.result}`;
      const json = JSON.parse(rawText) as Record<string, Object>;
      const tag = typeof json['tag_name'] === 'string' ? (json['tag_name'] as string).trim() : '';
      const rawHtmlUrl = typeof json['html_url'] === 'string' ? (json['html_url'] as string).trim() : '';
      const htmlUrl = rawHtmlUrl.startsWith('https://github.com/NovanJex/SecureVault-Mobile/')
        ? rawHtmlUrl
        : fallbackUrl;
      if (tag.length === 0) {
        return { status: 'up_to_date', latestVersion: `v${currentVersion}`, releaseUrl: htmlUrl };
      }
      if (compareSemver(tag, currentVersion) > 0) {
        return { status: 'update_available', latestVersion: tag, releaseUrl: htmlUrl };
      }
      return { status: 'up_to_date', latestVersion: tag, releaseUrl: htmlUrl };
    } catch (_) {
      return { status: 'error', latestVersion: '', releaseUrl: fallbackUrl };
    } finally {
      try {
        req.destroy();
      } catch (_) {
        // Ignore cleanup error
      }
    }
  }

  static deleteTempFile(path: string): void {
    if (!path || path.length === 0) {
      return;
    }
    try {
      fileIo.unlinkSync(path);
    } catch (_) {
      // Ignore if file already removed
    }
  }

  /**
   * Pick a local file via DocumentViewPicker and copy it into app sandbox tempPath
   * so Rust Core can read it with standard POSIX file I/O.
   */
  static async pickFileToTempPath(
    context: common.UIAbilityContext,
    tempPath: string,
    fileSuffixFilters: string[],
    maxBytes: number = 64 * 1024 * 1024
  ): Promise<PickedFileInfo | null> {
    let srcFile: fileIo.File | null = null;
    let dstFile: fileIo.File | null = null;
    SecurityService.externalActivityBusyCount += 1;
    try {
      const docPicker = new picker.DocumentViewPicker(context);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      if (fileSuffixFilters.length > 0) {
        opts.fileSuffixFilters = fileSuffixFilters;
      }
      const uris: string[] = await docPicker.select(opts);
      if (!uris || uris.length === 0) {
        return null;
      }
      const srcUri = uris[0];
      const decoded = decodeURIComponent(srcUri);
      const lastSlash = decoded.lastIndexOf('/');
      const fileName = lastSlash >= 0 ? decoded.slice(lastSlash + 1) : decoded;

      srcFile = fileIo.openSync(srcUri, fileIo.OpenMode.READ_ONLY);
      dstFile = fileIo.openSync(
        tempPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      const buf = new ArrayBuffer(65536);
      let totalBytes = 0;
      let readLen = fileIo.readSync(srcFile.fd, buf);
      while (readLen > 0) {
        totalBytes += readLen;
        if (totalBytes > maxBytes) {
          throw new Error('ERR_FILE_TOO_LARGE');
        }
        fileIo.writeSync(dstFile.fd, buf, { length: readLen });
        readLen = fileIo.readSync(srcFile.fd, buf);
      }
      return { fileName, tempPath };
    } catch (e) {
      SecurityService.deleteTempFile(tempPath);
      if (e instanceof Error && e.message === 'ERR_FILE_TOO_LARGE') {
        throw e;
      }
      return null;
    } finally {
      SecurityService.externalActivityBusyCount = Math.max(0, SecurityService.externalActivityBusyCount - 1);
      if (srcFile) {
        try {
          fileIo.closeSync(srcFile);
        } catch (_) {
          // Ignore close error
        }
      }
      if (dstFile) {
        try {
          fileIo.closeSync(dstFile);
        } catch (_) {
          // Ignore close error
        }
      }
    }
  }

  /**
   * Save a sandbox file (created by Rust Core) to a user-selected location via DocumentViewPicker.
   */
  static async saveTempFileToPicker(
    context: common.UIAbilityContext,
    tempPath: string,
    suggestedFileName: string
  ): Promise<string | null> {
    const docPicker = new picker.DocumentViewPicker(context);
    const opts = new picker.DocumentSaveOptions();
    opts.newFileNames = [suggestedFileName];
    let uris: string[];
    SecurityService.externalActivityBusyCount += 1;
    try {
      uris = await docPicker.save(opts);
    } catch (e) {
      const errMsg = e instanceof Error ? e.message : String(e);
      throw new Error(errMsg.length > 0 ? errMsg : t('导出失败'));
    } finally {
      SecurityService.externalActivityBusyCount = Math.max(0, SecurityService.externalActivityBusyCount - 1);
    }
    if (!uris || uris.length === 0) {
      return null;
    }
    const dstUri = uris[0];
    let srcFile: fileIo.File | null = null;
    let dstFile: fileIo.File | null = null;
    try {
      srcFile = fileIo.openSync(tempPath, fileIo.OpenMode.READ_ONLY);
      // HarmonyOS NEXT DocumentViewPicker URIs are pre-created; using CREATE causes EPERM 13900001
      dstFile = fileIo.openSync(
        dstUri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC
      );
      const buf = new ArrayBuffer(65536);
      let readLen = fileIo.readSync(srcFile.fd, buf);
      while (readLen > 0) {
        fileIo.writeSync(dstFile.fd, buf, { length: readLen });
        readLen = fileIo.readSync(srcFile.fd, buf);
      }
    } catch (e) {
      const errMsg = e instanceof Error ? e.message : String(e);
      throw new Error(errMsg.length > 0 ? errMsg : t('写入导出文件失败'));
    } finally {
      if (srcFile !== null) {
        try {
          fileIo.closeSync(srcFile);
        } catch (_) {
          // Ignore close error
        }
      }
      if (dstFile !== null) {
        try {
          fileIo.closeSync(dstFile);
        } catch (_) {
          // Ignore close error
        }
      }
    }
    const decoded = decodeURIComponent(dstUri);
    const lastSlash = decoded.lastIndexOf('/');
    return lastSlash >= 0 ? decoded.slice(lastSlash + 1) : suggestedFileName;
  }

  private static bytesToHex(bytes: Uint8Array): string {
    let out = '';
    for (let i = 0; i < bytes.length; i++) {
      out += bytes[i].toString(16).padStart(2, '0');
    }
    return out;
  }

  static constantTimeEqual(a: string, b: string): boolean {
    if (a.length !== b.length) {
      return false;
    }
    let diff = 0;
    for (let i = 0; i < a.length; i++) {
      diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
    }
    return diff === 0;
  }

  static isHashedGesturePattern(stored: string): boolean {
    return stored.startsWith('gh1:') || stored.startsWith('gh2:') || stored.startsWith('gh3:');
  }

  static hashGesturePattern(rawPattern: string): string {
    if (rawPattern.length === 0) {
      return '';
    }
    const saltHex = SecurityService.bytesToHex(SecurityService.randomBytes(16));
    const md = cryptoFramework.createMd('SHA256');
    const encoder = new util.TextEncoder();
    const payload = encoder.encodeInto(`suoxia_gesture_v1:${saltHex}:${rawPattern}`);
    md.updateSync({ data: payload });
    const digest = md.digestSync();
    return `gh1:${saltHex}:${SecurityService.bytesToHex(digest.data)}`;
  }

  static verifyGesturePattern(input: string, stored: string): boolean {
    if (input.length === 0 || stored.length === 0) {
      return false;
    }
    if (stored.startsWith('gh1:')) {
      const parts = stored.split(':');
      if (parts.length !== 3 || parts[1].length === 0 || parts[2].length === 0) {
        return false;
      }
      try {
        const md = cryptoFramework.createMd('SHA256');
        const encoder = new util.TextEncoder();
        const payload = encoder.encodeInto(`suoxia_gesture_v1:${parts[1]}:${input}`);
        md.updateSync({ data: payload });
        const digest = md.digestSync();
        const actualHex = SecurityService.bytesToHex(digest.data);
        return SecurityService.constantTimeEqual(actualHex, parts[2]);
      } catch (_) {
        return false;
      }
    }
    // Legacy plaintext compatibility
    return SecurityService.constantTimeEqual(input, stored);
  }

  private static randomBytes(length: number): Uint8Array {
    const rand = cryptoFramework.createRandom();
    const blob = rand.generateRandomSync(length);
    if (blob && blob.data && blob.data.length === length) {
      return blob.data;
    }
    throw new Error('Secure random generation failed');
  }

  /**
   * Trigger a crisp tactile click feedback for custom controls (e.g. switches, gesture dots).
   * Uses `haptic.effect.hard` + `physicalFeedback` usage with a 16ms time fallback so it is
   * clearly felt on HarmonyOS linear motors.
   */
  static hapticClick(): void {
    try {
      vibrator.startVibration(
        { type: 'preset', effectId: 'haptic.effect.hard', count: 1, intensity: 40 },
        { usage: 'physicalFeedback' }
      ).catch(() => {
        try {
          vibrator.startVibration(
            { type: 'time', duration: 8 },
            { usage: 'physicalFeedback' }
          ).catch(() => {});
        } catch (_) {
          // Ignore on devices/previewers where vibrator is unavailable
        }
      });
    } catch (_) {
      // Ignore on devices/previewers where vibrator is unavailable
    }
  }

  /**
   * HarmonyOS NEXT biometric auth following official UserAuthenticationKit WidgetParam.navigationButtonText spec.
   * - Single authType per session (avoids 12500005 TYPE_NOT_SUPPORT on [FACE, FINGERPRINT] without PIN).
   * - Configures navigationButtonText so the system failure dialog natively shows "Use Fingerprint" / "Use Pattern" / "Use Master Password".
   * - Captures CANCELED_FROM_WIDGET (12500011) to seamlessly switch from Face -> Fingerprint -> Custom (Pattern/Password).
   */
  static async authenticateBiometricDetailed(
    preferFace: boolean,
    allowFinger: boolean,
    customFallbackLabel?: string,
    promptTitle?: string
  ): Promise<BiometricAuthOutcome> {
    const requestedTypes: userAuth.UserAuthType[] = [];
    if (preferFace) {
      requestedTypes.push(userAuth.UserAuthType.FACE);
    }
    if (allowFinger) {
      requestedTypes.push(userAuth.UserAuthType.FINGERPRINT);
    }
    if (requestedTypes.length === 0) {
      return 'failed';
    }

    const availableTypes: userAuth.UserAuthType[] = [];
    for (let i = 0; i < requestedTypes.length; i++) {
      try {
        userAuth.getAvailableStatus(requestedTypes[i], userAuth.AuthTrustLevel.ATL2);
        availableTypes.push(requestedTypes[i]);
      } catch (_) {
        // Skip unsupported, unenrolled, or locked-out biometric type
      }
    }
    if (availableTypes.length === 0) {
      return 'failed';
    }

    const fallbackText = customFallbackLabel && customFallbackLabel.length > 0
      ? customFallbackLabel
      : t('使用主密码');

    const resolvedTitle = promptTitle && promptTitle.length > 0
      ? promptTitle
      : t('验证身份以解锁锁匣');

    for (let i = 0; i < availableTypes.length; i++) {
      const hasNextBiometric = i + 1 < availableTypes.length;
      const navText = hasNextBiometric ? t('使用指纹解锁') : fallbackText;
      const outcome = await SecurityService.runSingleAuth(availableTypes[i], navText, resolvedTitle);

      if (outcome === 'success') {
        return 'success';
      }

      if (outcome === 'switch_custom') {
        if (hasNextBiometric) {
          // Launch Fingerprint immediately (0ms); runSingleAuth handles BUSY with a brief retry if needed
          continue;
        }
        return 'switch_custom';
      }

      if (outcome === 'cancelled') {
        // User tapped top-right X: check if all enabled biometrics are now locked out
        let anyStillAvailable = false;
        for (let j = 0; j < availableTypes.length; j++) {
          try {
            userAuth.getAvailableStatus(availableTypes[j], userAuth.AuthTrustLevel.ATL2);
            anyStillAvailable = true;
            break;
          } catch (_) {
            // Locked out or unavailable
          }
        }
        return anyStillAvailable ? 'cancelled' : 'failed';
      }

      // outcome === 'failed' (e.g. LOCKED 12500009 or hardware failure): advance to next biometric immediately
      if (hasNextBiometric) {
        continue;
      }
    }
    return 'failed';
  }

  static async authenticateBiometric(
    preferFace: boolean,
    allowFinger: boolean,
    customFallbackLabel?: string,
    promptTitle?: string
  ): Promise<boolean> {
    return (await SecurityService.authenticateBiometricDetailed(
      preferFace,
      allowFinger,
      customFallbackLabel,
      promptTitle
    )) === 'success';
  }

  private static runSingleAuth(
    authType: userAuth.UserAuthType,
    navigationButtonText: string,
    promptTitle: string,
    allowBusyRetry: boolean = true
  ): Promise<BiometricAuthOutcome> {
    return new Promise<BiometricAuthOutcome>((resolve) => {
      try {
        const challenge = SecurityService.randomBytes(16);
        const authParam: userAuth.AuthParam = {
          challenge,
          authType: [authType],
          authTrustLevel: userAuth.AuthTrustLevel.ATL2,
        };
        const widgetParam: userAuth.WidgetParam = {
          title: promptTitle,
          navigationButtonText,
        };
        const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
        let settled = false;
        SecurityService.biometricBusyCount += 1;
        const finish = (outcome: BiometricAuthOutcome): void => {
          SecurityService.biometricBusyCount = Math.max(0, SecurityService.biometricBusyCount - 1);
          resolve(outcome);
        };
        instance.on('result', {
          onResult(result: userAuth.UserAuthResult) {
            try {
              instance.off('result');
            } catch (_) {
              // Ignore cleanup error
            }
            if (settled) {
              return;
            }
            settled = true;
            if (result.result === userAuth.UserAuthResultCode.SUCCESS) {
              finish('success');
            } else if (result.result === userAuth.UserAuthResultCode.CANCELED_FROM_WIDGET) {
              finish('switch_custom');
            } else if (result.result === userAuth.UserAuthResultCode.CANCELED) {
              finish('cancelled');
            } else if (result.result === userAuth.UserAuthResultCode.BUSY && allowBusyRetry) {
              SecurityService.biometricBusyCount = Math.max(0, SecurityService.biometricBusyCount - 1);
              setTimeout(() => {
                SecurityService.runSingleAuth(authType, navigationButtonText, promptTitle, false).then(resolve);
              }, 120);
            } else {
              finish('failed');
            }
          }
        });
        instance.start();
      } catch (_) {
        SecurityService.biometricBusyCount = Math.max(0, SecurityService.biometricBusyCount - 1);
        resolve('failed');
      }
    });
  }

  static async scanQrCode(context: common.UIAbilityContext): Promise<string | null> {
    SecurityService.externalActivityBusyCount += 1;
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true,
      };
      const result = await scanBarcode.startScanForResult(context, options);
      return result?.originalValue ?? null;
    } catch (_) {
      return null;
    } finally {
      SecurityService.externalActivityBusyCount = Math.max(0, SecurityService.externalActivityBusyCount - 1);
    }
  }

  static async ensureHuksKey(): Promise<boolean> {
    try {
      let exists = false;
      try {
        exists = await huks.hasKeyItem(HUKS_KEY_ALIAS, { properties: [] });
      } catch (_) {
        exists = false;
      }
      if (exists) {
        return true;
      }
      const props: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        {
          tag: huks.HuksTag.HUKS_TAG_PURPOSE,
          value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT,
        },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      ];
      await huks.generateKeyItem(HUKS_KEY_ALIAS, { properties: props });
      return true;
    } catch (_) {
      return false;
    }
  }

  /**
   * Wrap master key using HUKS AES-256-GCM hardware keystore.
   * Falls back cleanly to base64 encoding if HUKS is unavailable on simulator/device.
   */
  static async wrapKeyWithHuks(plain: string): Promise<string> {
    if (plain.length === 0) {
      return '';
    }
    const encoder = new util.TextEncoder();
    const plainBytes: Uint8Array = encoder.encodeInto(plain);
    const b64Helper = new util.Base64Helper();
    let handle: number = -1;
    try {
      const ready = await SecurityService.ensureHuksKey();
      if (!ready) {
        return '';
      }
      const nonce = SecurityService.randomBytes(12);
      const props: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
        { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
        { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: HUKS_AAD_BYTES },
      ];
      const initRes = await huks.initSession(HUKS_KEY_ALIAS, { properties: props });
      handle = initRes.handle;
      const finishRes = await huks.finishSession(handle, {
        properties: props,
        inData: plainBytes,
      });
      handle = -1;
      if (finishRes.outData && finishRes.outData.length > HUKS_GCM_TAG_LEN) {
        const nonceB64 = b64Helper.encodeToStringSync(nonce);
        const cipherB64 = b64Helper.encodeToStringSync(finishRes.outData);
        return `huks1:${nonceB64}:${cipherB64}`;
      }
    } catch (_) {
      if (handle >= 0) {
        await huks.abortSession(handle, { properties: [] }).catch(() => {});
      }
      // Never downgrade hardware key wrapping to plaintext
    }
    return '';
  }

  private static async ensureBioHuksKey(): Promise<boolean> {
    try {
      let exists = false;
      try {
        exists = await huks.hasKeyItem(HUKS_BIO_KEY_ALIAS, { properties: [] });
      } catch (_) {
        exists = false;
      }
      if (exists) {
        return true;
      }
      const props: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_RSA },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_RSA_KEY_SIZE_2048 },
        {
          tag: huks.HuksTag.HUKS_TAG_PURPOSE,
          value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT,
        },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_OAEP },
        { tag: huks.HuksTag.HUKS_TAG_DIGEST, value: huks.HuksKeyDigest.HUKS_DIGEST_SHA256 },
        {
          tag: huks.HuksTag.HUKS_TAG_USER_AUTH_TYPE,
          value: huks.HuksUserAuthType.HUKS_USER_AUTH_TYPE_FINGERPRINT | huks.HuksUserAuthType.HUKS_USER_AUTH_TYPE_FACE,
        },
        {
          tag: huks.HuksTag.HUKS_TAG_KEY_AUTH_ACCESS_TYPE,
          value: huks.HuksAuthAccessType.HUKS_AUTH_ACCESS_INVALID_NEW_BIO_ENROLL,
        },
        {
          tag: huks.HuksTag.HUKS_TAG_CHALLENGE_TYPE,
          value: huks.HuksChallengeType.HUKS_CHALLENGE_TYPE_NORMAL,
        },
      ];
      await huks.generateKeyItem(HUKS_BIO_KEY_ALIAS, { properties: props });
      return true;
    } catch (_) {
      return false;
    }
  }

  /** Wrap master key using biometric-bound HUKS RSA-2048 OAEP public key (no prompt needed to wrap). */
  static async wrapKeyWithBioHuks(plain: string): Promise<string> {
    if (plain.length === 0) {
      return '';
    }
    let handle: number = -1;
    try {
      const ready = await SecurityService.ensureBioHuksKey();
      if (!ready) {
        return '';
      }
      const encoder = new util.TextEncoder();
      const plainBytes: Uint8Array = encoder.encodeInto(plain);
      const b64Helper = new util.Base64Helper();
      const props: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_RSA },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_RSA_KEY_SIZE_2048 },
        { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_OAEP },
        { tag: huks.HuksTag.HUKS_TAG_DIGEST, value: huks.HuksKeyDigest.HUKS_DIGEST_SHA256 },
      ];
      const initRes = await huks.initSession(HUKS_BIO_KEY_ALIAS, { properties: props });
      handle = initRes.handle;
      const finishRes = await huks.finishSession(handle, {
        properties: props,
        inData: plainBytes,
      });
      handle = -1;
      if (finishRes.outData && finishRes.outData.length > 0) {
        return `huksbio1:${b64Helper.encodeToStringSync(finishRes.outData)}`;
      }
    } catch (_) {
      if (handle >= 0) {
        await huks.abortSession(handle, { properties: [] }).catch(() => {});
      }
      // Device may not support biometric-bound HUKS RSA; caller will fall back to standard HUKS key
    }
    return '';
  }

  private static runSingleAuthWithChallenge(
    authType: userAuth.UserAuthType,
    challenge: Uint8Array,
    navigationButtonText: string,
    promptTitle: string,
    retryOnBusy: boolean = true
  ): Promise<ChallengeAuthResult> {
    return new Promise<ChallengeAuthResult>((resolve) => {
      try {
        const authParam: userAuth.AuthParam = {
          challenge,
          authType: [authType],
          authTrustLevel: userAuth.AuthTrustLevel.ATL2,
        };
        const widgetParam: userAuth.WidgetParam = {
          title: promptTitle,
          navigationButtonText,
        };
        const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
        let settled = false;
        SecurityService.biometricBusyCount += 1;
        const finish = (outcome: BiometricAuthOutcome, token: Uint8Array | null): void => {
          SecurityService.biometricBusyCount = Math.max(0, SecurityService.biometricBusyCount - 1);
          resolve({ outcome, token });
        };
        instance.on('result', {
          onResult(result: userAuth.UserAuthResult) {
            try {
              instance.off('result');
            } catch (_) {
              // Ignore cleanup error
            }
            if (settled) {
              return;
            }
            settled = true;
            if (result.result === userAuth.UserAuthResultCode.SUCCESS && result.token && result.token.length > 0) {
              finish('success', result.token);
            } else if (result.result === userAuth.UserAuthResultCode.CANCELED_FROM_WIDGET) {
              finish('switch_custom', null);
            } else if (result.result === userAuth.UserAuthResultCode.CANCELED) {
              finish('cancelled', null);
            } else if (retryOnBusy && result.result === userAuth.UserAuthResultCode.BUSY) {
              SecurityService.biometricBusyCount = Math.max(0, SecurityService.biometricBusyCount - 1);
              setTimeout(() => {
                SecurityService.runSingleAuthWithChallenge(
                  authType,
                  challenge,
                  navigationButtonText,
                  promptTitle,
                  false
                ).then(resolve);
              }, 120);
            } else {
              finish('failed', null);
            }
          }
        });
        instance.start();
      } catch (_) {
        SecurityService.biometricBusyCount = Math.max(0, SecurityService.biometricBusyCount - 1);
        resolve({ outcome: 'failed', token: null });
      }
    });
  }

  /** TEE-enforced biometric unwrap: HUKS initSession challenge -> UserAuthKit token -> HUKS finishSession. */
  static async authenticateAndUnwrapBioHuks(
    wrapped: string,
    allowFace: boolean,
    allowFinger: boolean,
    customFallbackLabel: string,
    promptTitle: string = t('验证身份以解锁锁匣')
  ): Promise<BioUnwrapResult> {
    if (!wrapped.startsWith('huksbio1:')) {
      return { outcome: 'failed', key: '' };
    }
    const requestedTypes: userAuth.UserAuthType[] = [];
    if (allowFace) requestedTypes.push(userAuth.UserAuthType.FACE);
    if (allowFinger) requestedTypes.push(userAuth.UserAuthType.FINGERPRINT);
    const authTypes: userAuth.UserAuthType[] = [];
    for (let i = 0; i < requestedTypes.length; i++) {
      try {
        userAuth.getAvailableStatus(requestedTypes[i], userAuth.AuthTrustLevel.ATL2);
        authTypes.push(requestedTypes[i]);
      } catch (_) {
        // Skip unsupported, unenrolled, or locked-out biometric type
      }
    }
    if (authTypes.length === 0) {
      return { outcome: 'failed', key: '' };
    }
    const b64Helper = new util.Base64Helper();
    const decoder = util.TextDecoder.create('utf-8');
    let handle: number = -1;
    try {
      const cipherBytes = b64Helper.decodeSync(wrapped.slice(9));
      const props: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_RSA },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_RSA_KEY_SIZE_2048 },
        { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_OAEP },
        { tag: huks.HuksTag.HUKS_TAG_DIGEST, value: huks.HuksKeyDigest.HUKS_DIGEST_SHA256 },
      ];
      let initRes: huks.HuksSessionHandle;
      try {
        initRes = await huks.initSession(HUKS_BIO_KEY_ALIAS, { properties: props });
      } catch (_) {
        // Key may have been invalidated by new biometric enrollment; remove stale alias so next master-password unlock rebinds it
        await huks.deleteKeyItem(HUKS_BIO_KEY_ALIAS, { properties: [] }).catch(() => {});
        return { outcome: 'failed', key: '' };
      }
      handle = initRes.handle;
      const challenge = initRes.challenge;
      if (!challenge || challenge.length === 0) {
        await huks.abortSession(handle, { properties: [] }).catch(() => {});
        return { outcome: 'failed', key: '' };
      }
      let authToken: Uint8Array | null = null;
      let lastOutcome: BiometricAuthOutcome = 'failed';
      for (let i = 0; i < authTypes.length; i++) {
        const hasNext = i + 1 < authTypes.length;
        const navLabel = hasNext ? t('使用指纹解锁') : customFallbackLabel;
        const res = await SecurityService.runSingleAuthWithChallenge(
          authTypes[i],
          challenge,
          navLabel,
          promptTitle
        );
        lastOutcome = res.outcome;
        if (res.outcome === 'success' && res.token) {
          authToken = res.token;
          break;
        }
        if (res.outcome === 'switch_custom') {
          if (hasNext) {
            continue;
          }
          await huks.abortSession(handle, { properties: [] }).catch(() => {});
          return { outcome: 'switch_custom', key: '' };
        }
        if (res.outcome === 'cancelled') {
          await huks.abortSession(handle, { properties: [] }).catch(() => {});
          return { outcome: 'cancelled', key: '' };
        }
      }
      if (!authToken) {
        await huks.abortSession(handle, { properties: [] }).catch(() => {});
        return { outcome: lastOutcome, key: '' };
      }
      const finishProps: huks.HuksParam[] = props.concat([
        { tag: huks.HuksTag.HUKS_TAG_AUTH_TOKEN, value: authToken },
      ]);
      const finishRes = await huks.finishSession(handle, {
        properties: finishProps,
        inData: cipherBytes,
      });
      handle = -1;
      if (finishRes.outData && finishRes.outData.length > 0) {
        return { outcome: 'success', key: decoder.decodeToString(finishRes.outData) };
      }
      return { outcome: 'failed', key: '' };
    } catch (_) {
      if (handle >= 0) {
        await huks.abortSession(handle, { properties: [] }).catch(() => {});
      }
      return { outcome: 'failed', key: '' };
    }
  }

  /**
   * Unwrap master key previously protected by wrapKeyWithHuks().
   */
  static async unwrapKeyWithHuks(wrapped: string): Promise<string> {
    if (wrapped.length === 0) {
      return '';
    }
    const b64Helper = new util.Base64Helper();
    const decoder = util.TextDecoder.create('utf-8');
    let handle: number = -1;
    try {
      if (wrapped.startsWith('huks1:')) {
        const rest = wrapped.slice(6);
        const sep = rest.indexOf(':');
        if (sep <= 0) {
          return '';
        }
        const nonce = b64Helper.decodeSync(rest.slice(0, sep));
        const cipherWithTag = b64Helper.decodeSync(rest.slice(sep + 1));
        if (cipherWithTag.length <= HUKS_GCM_TAG_LEN) {
          return '';
        }
        const cipherOnly = cipherWithTag.slice(0, cipherWithTag.length - HUKS_GCM_TAG_LEN);
        const aeTag = cipherWithTag.slice(cipherWithTag.length - HUKS_GCM_TAG_LEN);
        const props: huks.HuksParam[] = [
          { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
          { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
          { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
          { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
          { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
          { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
          { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: HUKS_AAD_BYTES },
          { tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: aeTag },
        ];
        const initRes = await huks.initSession(HUKS_KEY_ALIAS, { properties: props });
        handle = initRes.handle;
        const finishRes = await huks.finishSession(handle, {
          properties: props,
          inData: cipherOnly,
        });
        handle = -1;
        if (finishRes.outData && finishRes.outData.length > 0) {
          return decoder.decodeToString(finishRes.outData);
        }
      }
    } catch (_) {
      if (handle >= 0) {
        await huks.abortSession(handle, { properties: [] }).catch(() => {});
      }
      return '';
    }
    return '';
  }
}
