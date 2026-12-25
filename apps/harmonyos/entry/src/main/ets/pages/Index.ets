import { common } from '@kit.AbilityKit';
import { ComponentContent, curves } from '@kit.ArkUI';
import { RustCoreBridge } from '../bridge/RustCoreBridge';
import { AboutSheet, AboutSubPage } from '../components/AboutSheets';
import {
  AddTotpSheet,
  DetailView,
  EditCredentialSheet,
  FolderManagerSheet,
  TrashSheet
} from '../components/CredentialSheets';
import {
  CreateVaultSheet,
  GestureSetupSheet,
  OnboardingView,
  UnlockView
} from '../components/OnboardingAndUnlock';
import { ColoredCharSegment, colorizePasswordSegments, getPalette, ThemePalette } from '../components/UiTheme';
import {
  BatchTotpImportSheet,
  ChangeMasterPwdSheet,
  ImportFlowSheet,
  TotpAddOptionsSheet,
  VerifyPwdSheet,
  WebDavConflictSheet,
  WebDavSheet
} from '../components/WebDavAndImportSheets';
import { t, tf } from '../i18n/AppI18n';
import {
  ALL_FOLDER_FILTER,
  AutoLockOption,
  BatchTotpImportResult,
  ConfirmDialogRequest,
  DEFAULT_FOLDER,
  ExternalLinkRequest,
  formatDateStamp,
  HomeTab,
  LiveTotpDisplay,
  normalizeFolderName,
  StandaloneTotp,
  VaultItem
} from '../models/VaultModels';
import { SecurityService } from '../services/SecurityService';
import { extractUrlHost, vaultStore } from '../state/VaultStore';

interface LabelOption {
  key: string;
  label: string;
}

interface QuickCopyInfo {
  label: string;
  value: string;
  toast: string;
}

interface ExpiryBadgeInfo {
  show: boolean;
  expired: boolean;
  label: string;
}

const CAT_PILLS: LabelOption[] = [
  { key: 'all', label: '全部' },
  { key: 'fav', label: '收藏' },
  { key: 'login', label: '登录' },
  { key: 'card', label: '卡券' },
  { key: 'note', label: '备忘' },
  { key: 'identity', label: '密保' },
];

const AUTO_LOCK_OPTIONS: AutoLockOption[] = [
  '切后台立即锁定',
  '1 分钟',
  '5 分钟',
  '15 分钟',
];

const BIP_SEPS: LabelOption[] = [
  { key: '-', label: '连字符 -' },
  { key: '_', label: '下划线 _' },
  { key: '.', label: '点号 .' },
  { key: ' ', label: '空格' },
];

class ConfirmCardParams {
  title: string;
  message: string;
  confirmLabel: string;
  isDanger: boolean;
  isDark: boolean;
  palette: ThemePalette;
  onDismiss: () => void;
  onConfirm: () => void;

  constructor(
    title: string,
    message: string,
    confirmLabel: string,
    isDanger: boolean,
    isDark: boolean,
    palette: ThemePalette,
    onDismiss: () => void,
    onConfirm: () => void
  ) {
    this.title = title;
    this.message = message;
    this.confirmLabel = confirmLabel;
    this.isDanger = isDanger;
    this.isDark = isDark;
    this.palette = palette;
    this.onDismiss = onDismiss;
    this.onConfirm = onConfirm;
  }
}

@Builder
function confirmCardBuilder(params: ConfirmCardParams) {
  Column({ space: 14 }) {
    Text(params.title)
      .fontSize(15)
      .fontWeight(FontWeight.Bold)
      .fontColor(params.palette.fgMain)
      .textAlign(TextAlign.Center)
    Text(params.message)
      .fontSize(12.5)
      .lineHeight(19)
      .fontColor(params.palette.fgMain)
      .opacity(0.68)
      .textAlign(TextAlign.Center)
      .wordBreak(WordBreak.BREAK_ALL)
    Row({ space: 10 }) {
      Button(t('取消'))
        .type(ButtonType.Normal)
        .layoutWeight(1)
        .height(40)
        .borderRadius(12)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(params.isDark ? '#CBD5E1' : '#475569')
        .backgroundColor(params.isDark ? '#252F3F' : '#F1F5F9')
        .onClick(() => {
          params.onDismiss();
        })
      Button(params.confirmLabel)
        .type(ButtonType.Normal)
        .layoutWeight(1)
        .height(40)
        .borderRadius(12)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .backgroundColor(params.isDanger ? '#E11D48' : params.palette.brand)
        .onClick(() => {
          params.onConfirm();
        })
    }
    .width('100%')
    .margin({ top: 4 })
  }
  .width('82%')
  .constraintSize({ maxWidth: 310 })
  .padding({ left: 20, right: 20, top: 22, bottom: 18 })
  .borderRadius(22)
  .backgroundColor(params.palette.bgCard)
  .border({ width: 1, color: params.palette.border })
  .shadow({
    radius: 26,
    color: params.isDark ? '#66000000' : '#240F172A',
    offsetX: 0,
    offsetY: 10,
  })
}

@Entry
@ComponentV2
struct Index {
  // Sheets (Tier 2)
  @Local showCreateVaultSheet: boolean = false;
  @Local showEditSheet: boolean = false;
  @Local editingItem: VaultItem | null = null;
  @Local showAddTotpSheet: boolean = false;
  @Local showTotpAddOptions: boolean = false;
  @Local showBatchTotpSheet: boolean = false;
  @Local pendingBatchTotp: BatchTotpImportResult | null = null;
  @Local editingTotp: StandaloneTotp | null = null;
  private totpListScroller: ListScroller = new ListScroller();
  @Local showFolderSheet: boolean = false;
  @Local showTrashSheet: boolean = false;
  @Local showGestureSetup: boolean = false;
  @Local showWebDavSheet: boolean = false;
  @Local webdavOnboardingMode: boolean = false;
  @Local showImportSheet: boolean = false;
  @Local showChangePwdSheet: boolean = false;
  @Local showAboutSheet: boolean = false;
  @Local aboutSubPage: AboutSubPage = 'main';
  @Local showVerifyPwdSheet: boolean = false;
  @Local pendingBioTarget: 'face' | 'finger' | 'gesture' | 'disable_lock' | '' = '';
  @Local allowGestureVerify: boolean = false;
  @Local bioSyncTick: number = 0;

  // Action Sheets (Tier 3)
  @Local showRestoreActionSheet: boolean = false;
  @Local showAutoLockSheet: boolean = false;
  @Local showAppLockGuideSheet: boolean = false;
  @Local showExportSheet: boolean = false;

  // Centered Dialogs (Tier 4)
  @Local remotePwdInput: string = '';
  @Local showRemotePwd: boolean = false;
  @Local remotePwdSubmitting: boolean = false;
  @Local showKdbxExportDialog: boolean = false;
  @Local kdbxExportPwd: string = '';
  @Local showKdbxExportPwd: boolean = false;

  // Detail Push Page (Tier 1)
  @Local detailItemId: string = '';
  @Local detailLargeTypeOpen: boolean = false;
  @Local detailLargeTypeCloseTick: number = 0;

  // Per-tab native SymbolGlyph bounce triggers
  @Local tabBounceVault: number = 0;
  @Local tabBounceTotp: number = 0;
  @Local tabBounceGen: number = 0;
  @Local tabBounceSettings: number = 0;

  // Live 2FA ticker
  @Local tickNow: number = Date.now();

  // Generator state
  @Local genMode: 'random' | 'bip39' = 'random';
  @Local genLen: number = 18;
  @Local genUpper: boolean = true;
  @Local genLower: boolean = true;
  @Local genNum: boolean = true;
  @Local genSym: boolean = true;
  @Local genNoAmbiguous: boolean = true;
  @Local bipWords: number = 5;
  @Local bipSep: string = '-';
  @Local bipCap: boolean = true;
  @Local generatedPwd: string = '';

  private timerId: number = -1;
  private appLockAuthBusy: boolean = false;
  private totpCacheSec: number = -1;
  private totpCache: Map<string, LiveTotpDisplay> = new Map();

  private closeAllOverlays(): void {
    this.closeActiveConfirmDialog();
    this.showEditSheet = false;
    this.editingItem = null;
    this.showAddTotpSheet = false;
    this.showTotpAddOptions = false;
    this.showBatchTotpSheet = false;
    this.pendingBatchTotp = null;
    this.editingTotp = null;
    this.showFolderSheet = false;
    this.showTrashSheet = false;
    this.showGestureSetup = false;
    this.showWebDavSheet = false;
    this.webdavOnboardingMode = false;
    this.showImportSheet = false;
    this.showChangePwdSheet = false;
    this.showAboutSheet = false;
    this.aboutSubPage = 'main';
    this.showVerifyPwdSheet = false;
    this.showAutoLockSheet = false;
    this.showAppLockGuideSheet = false;
    this.showExportSheet = false;
    this.showKdbxExportDialog = false;
    this.kdbxExportPwd = '';
    this.showKdbxExportPwd = false;
    this.kdbxExporting = false;
    this.remotePwdInput = '';
    this.showRemotePwd = false;
    vaultStore.showWebDavConflict = false;
    vaultStore.cancelRemoteMasterPassword();
    this.pendingBioTarget = '';
    this.allowGestureVerify = false;
    this.detailLargeTypeOpen = false;
    this.detailItemId = '';
  }

  private startTotpTimer(): void {
    if (this.timerId >= 0) {
      return;
    }
    this.tickNow = Date.now();
    this.timerId = setInterval(() => {
      if (vaultStore.screen === 'home') {
        vaultStore.checkForegroundIdleLock();
        if (vaultStore.activeTab === 'totp' || this.detailItemId.length > 0) {
          this.tickNow = Date.now();
        }
      }
    }, 1000);
  }

  private stopTotpTimer(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  aboutToAppear(): void {
    this.regeneratePassword();
    vaultStore.setOnLockListener(() => {
      this.closeAllOverlays();
    });
    this.startTotpTimer();
    void vaultStore.checkForUpdates(false);
  }

  onPageShow(): void {
    vaultStore.recordUserActivity();
    this.startTotpTimer();
  }

  onPageHide(): void {
    this.stopTotpTimer();
  }

  aboutToDisappear(): void {
    this.closeActiveConfirmDialog();
    vaultStore.setOnLockListener(null);
    this.stopTotpTimer();
  }

  onBackPress(): boolean {
    if (this.showKdbxExportDialog) {
      this.showKdbxExportDialog = false;
      this.kdbxExportPwd = '';
      this.showKdbxExportPwd = false;
      return true;
    }
    if (vaultStore.showRemotePwdPrompt) {
      if (!this.remotePwdSubmitting) {
        vaultStore.cancelRemoteMasterPassword();
        this.remotePwdInput = '';
        this.showRemotePwd = false;
      }
      return true;
    }
    if (vaultStore.screen === 'home' && this.detailItemId.length > 0) {
      if (this.detailLargeTypeOpen) {
        this.detailLargeTypeCloseTick += 1;
        this.detailLargeTypeOpen = false;
        return true;
      }
      this.detailItemId = '';
      return true;
    }
    return false;
  }

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private regeneratePassword(): void {
    try {
      this.generatedPwd =
        this.genMode === 'random'
          ? RustCoreBridge.generatePassword(
              this.genLen,
              this.genUpper,
              this.genLower,
              this.genNum,
              this.genSym,
              this.genNoAmbiguous
            )
          : RustCoreBridge.generateBip39(this.bipWords, this.bipSep, this.bipCap);
    } catch (_) {
      this.generatedPwd = '';
    }
  }

  private canChangeCharset(nextOn: boolean): boolean {
    if (nextOn) {
      return true;
    }
    const activeCount =
      (this.genUpper ? 1 : 0) +
      (this.genLower ? 1 : 0) +
      (this.genNum ? 1 : 0) +
      (this.genSym ? 1 : 0);
    if (activeCount <= 1) {
      vaultStore.showToast(t('至少保留一种字符类型'), true);
      return false;
    }
    return true;
  }

  private genEntropyBits(): number {
    if (this.genMode === 'random') {
      let pool = 0;
      if (this.genUpper) {
        pool += this.genNoAmbiguous ? 24 : 26;
      }
      if (this.genLower) {
        pool += this.genNoAmbiguous ? 25 : 26;
      }
      if (this.genNum) {
        pool += this.genNoAmbiguous ? 8 : 10;
      }
      if (this.genSym) {
        pool += 13;
      }
      if (pool <= 1) {
        return 0;
      }
      return this.genLen * Math.log2(pool);
    }
    return this.bipWords * 11;
  }

  private genStrengthLabel(): string {
    const bits = this.genEntropyBits();
    if (bits >= 75) {
      return t('密码强度：极强');
    }
    if (bits >= 55) {
      return t('密码强度：高');
    }
    if (bits >= 40) {
      return t('密码强度：中等');
    }
    return t('密码强度：弱');
  }

  private genStrengthFg(): string {
    const bits = this.genEntropyBits();
    if (bits >= 75) {
      return '#6EE7B7';
    }
    if (bits >= 55) {
      return '#7DD3FC';
    }
    if (bits >= 40) {
      return '#FCD34D';
    }
    return '#FDA4AF';
  }

  private genStrengthBg(): string {
    const bits = this.genEntropyBits();
    if (bits >= 75) {
      return '#2610B981';
    }
    if (bits >= 55) {
      return '#260EA5E9';
    }
    if (bits >= 40) {
      return '#26F59E0B';
    }
    return '#26F43F5E';
  }

  private liveTotpFor(secret: string): LiveTotpDisplay {
    // Subscribe to reactive tickNow while keying cache by real wall-clock second so returning to tab never shows stale code
    const _reactiveTick = this.tickNow;
    const curSec = Math.floor(Math.max(Date.now(), _reactiveTick) / 1000);
    if (curSec !== this.totpCacheSec) {
      this.totpCache.clear();
      this.totpCacheSec = curSec;
    }
    const cached = this.totpCache.get(secret);
    if (cached) {
      return cached;
    }
    let result: LiveTotpDisplay;
    try {
      const res = RustCoreBridge.generateTotp(secret);
      const code = res.code;
      const fmt =
        code.length === 6
          ? `${code.slice(0, 3)} ${code.slice(3)}`
          : code.length === 8
            ? `${code.slice(0, 4)} ${code.slice(4)}`
            : code;
      const period = res.period && res.period > 0 ? res.period : 30;
      result = { fmt: fmt, raw: code, rem: res.remaining, period: period };
    } catch (_) {
      result = { fmt: '--- ---', raw: '', rem: 30, period: 30 };
    }
    this.totpCache.set(secret, result);
    return result;
  }

  private filteredVaultItems(): VaultItem[] {
    const q = vaultStore.searchQuery.trim().toLowerCase();
    const out: VaultItem[] = [];
    for (let i = 0; i < vaultStore.items.length; i++) {
      const it = vaultStore.items[i];
      if (it.deletedAt) {
        continue;
      }
      if (
        vaultStore.activeFolder !== ALL_FOLDER_FILTER &&
        normalizeFolderName(it.folder) !== vaultStore.activeFolder
      ) {
        continue;
      }
      if (vaultStore.activeCat === 'fav' && !it.isFavorite) {
        continue;
      }
      if (
        vaultStore.activeCat !== 'all' &&
        vaultStore.activeCat !== 'fav' &&
        it.type !== vaultStore.activeCat
      ) {
        continue;
      }
      if (q.length > 0) {
        let customText = '';
        if (it.customFields) {
          const cfMap: Record<string, string> = it.customFields;
          customText = Object.keys(cfMap).map((k: string): string => `${k} ${cfMap[k] ?? ''}`).join(' ');
        }
        const hay =
          `${it.title} ${it.username ?? ''} ${it.url ?? ''} ${it.cardName ?? ''} ${it.cardNumber ?? ''} ${it.notes ?? ''} ${it.identityName ?? ''} ${it.identityEmail ?? ''} ${it.identityPhone ?? ''} ${it.identityAddress ?? ''} ${customText}`.toLowerCase();
        if (!hay.includes(q)) {
          continue;
        }
      }
      out.push(it);
    }
    return out;
  }

  private filteredTotps(): StandaloneTotp[] {
    const q = vaultStore.totpSearch.trim().toLowerCase();
    if (q.length === 0) {
      return vaultStore.standaloneTotps;
    }
    return vaultStore.standaloneTotps.filter((tok: StandaloneTotp) => {
      return tok.issuer.toLowerCase().includes(q) || tok.account.toLowerCase().includes(q);
    });
  }

  private activeVaultCount(): number {
    let c = 0;
    for (let i = 0; i < vaultStore.items.length; i++) {
      if (!vaultStore.items[i].deletedAt) {
        c += 1;
      }
    }
    return c;
  }

  private trashedCount(): number {
    let c = 0;
    for (let i = 0; i < vaultStore.items.length; i++) {
      if (vaultStore.items[i].deletedAt) {
        c += 1;
      }
    }
    return c;
  }

  private quickCopyInfo(item: VaultItem): QuickCopyInfo {
    if (item.type === 'card') {
      if (item.cardNumber && item.cardNumber.length > 0) {
        return { label: t('复制卡号'), value: item.cardNumber, toast: t('已复制卡号') };
      }
      if (item.notes && item.notes.length > 0) {
        return { label: t('复制备忘'), value: item.notes, toast: t('已复制备忘') };
      }
      return { label: t('复制卡号'), value: '', toast: t('无可复制内容') };
    }
    if (item.type === 'note') {
      if (item.notes && item.notes.length > 0) {
        return { label: t('复制备忘'), value: item.notes, toast: t('已复制备忘') };
      }
      return { label: t('复制备忘'), value: '', toast: t('无可复制内容') };
    }
    if (item.type === 'identity') {
      if (item.identityPhone && item.identityPhone.length > 0) {
        return { label: t('复制电话'), value: item.identityPhone, toast: t('已复制电话') };
      }
      if (item.identityEmail && item.identityEmail.length > 0) {
        return { label: t('复制邮箱'), value: item.identityEmail, toast: t('已复制邮箱') };
      }
      if (item.identityName && item.identityName.length > 0) {
        return { label: t('复制姓名'), value: item.identityName, toast: t('已复制姓名') };
      }
      if (item.identityAddress && item.identityAddress.length > 0) {
        return { label: t('复制地址'), value: item.identityAddress, toast: t('已复制地址') };
      }
      if (item.notes && item.notes.length > 0) {
        return { label: t('复制备忘'), value: item.notes, toast: t('已复制备忘') };
      }
      return { label: t('复制身份'), value: '', toast: t('无可复制内容') };
    }
    // Default: login
    if (item.password && item.password.length > 0) {
      return { label: t('复制密码'), value: item.password, toast: t('已复制密码') };
    }
    if (item.username && item.username.length > 0) {
      return { label: t('复制账号'), value: item.username, toast: t('已复制账号') };
    }
    if (item.url && item.url.length > 0) {
      return { label: t('复制网址'), value: item.url, toast: t('已复制网址') };
    }
    if (item.notes && item.notes.length > 0) {
      return { label: t('复制备忘'), value: item.notes, toast: t('已复制备忘') };
    }
    return { label: '', value: '', toast: t('无可复制内容') };
  }

  private expiryBadge(expiresAt?: string): ExpiryBadgeInfo {
    if (!expiresAt || expiresAt.length < 10) {
      return { show: false, expired: false, label: '' };
    }
    const parts = expiresAt.slice(0, 10).split('-');
    if (parts.length !== 3) {
      return { show: false, expired: false, label: '' };
    }
    const y = parseInt(parts[0], 10);
    const m = parseInt(parts[1], 10);
    const d = parseInt(parts[2], 10);
    if (Number.isNaN(y) || Number.isNaN(m) || Number.isNaN(d)) {
      return { show: false, expired: false, label: '' };
    }
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const targetDate = new Date(y, m - 1, d);
    if (
      targetDate.getFullYear() !== y ||
      targetDate.getMonth() !== m - 1 ||
      targetDate.getDate() !== d
    ) {
      return { show: false, expired: false, label: '' };
    }
    const targetStart = targetDate.getTime();
    const diffDays = Math.round((targetStart - todayStart) / 86400000);
    if (diffDays < 0) {
      return { show: true, expired: true, label: t('已过期') };
    }
    if (diffDays === 0) {
      return { show: true, expired: true, label: t('今日到期') };
    }
    if (diffDays <= 30) {
      return { show: true, expired: false, label: tf('剩 {n} 天', '{n}d left', { 'n': diffDays }) };
    }
    return { show: false, expired: false, label: '' };
  }

  private webdavOuterSubtitle(): string {
    if (!vaultStore.webdavConfigured) {
      return '';
    }
    const host = extractUrlHost(vaultStore.webdavUrl);
    const syncPart =
      vaultStore.webdavLastSync.length > 0
        ? tf('上次同步 {t}', 'Last synced {t}', { 't': vaultStore.webdavLastSync })
        : (vaultStore.webdavAutoSync ? t('自动同步已开启') : t('手动同步'));
    return host.length > 0 ? `${host} · ${syncPart}` : syncPart;
  }

  private activeConfirmNode: ComponentContent<ConfirmCardParams> | null = null;

  private closeActiveConfirmDialog(): void {
    const node = this.activeConfirmNode;
    this.activeConfirmNode = null;
    if (node) {
      this.getUIContext().getPromptAction().closeCustomDialog(node).catch(() => {});
    }
  }

  private openConfirmCard(
    title: string,
    message: string,
    confirmLabel: string,
    isDanger: boolean,
    onConfirm: () => void
  ): void {
    if (vaultStore.screen !== 'home') {
      return;
    }
    this.closeActiveConfirmDialog();
    const uiCtx = this.getUIContext();
    const params = new ConfirmCardParams(
      title,
      message,
      confirmLabel,
      isDanger,
      vaultStore.theme === 'dark',
      this.p(),
      () => {
        this.closeActiveConfirmDialog();
      },
      () => {
        this.closeActiveConfirmDialog();
        onConfirm();
      }
    );
    const node = new ComponentContent(uiCtx, wrapBuilder(confirmCardBuilder), params);
    this.activeConfirmNode = node;
    uiCtx.getPromptAction().openCustomDialog(node, {
      isModal: true,
      autoCancel: true,
      alignment: DialogAlignment.Center,
      maskColor: '#66000000',
      onWillDismiss: (action: DismissDialogAction) => {
        this.activeConfirmNode = null;
        action.dismiss();
      },
      transition: TransitionEffect.OPACITY.animation({ duration: 180 })
        .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 })),
    }).catch(() => {
      if (this.activeConfirmNode === node) {
        this.activeConfirmNode = null;
      }
    });
  }

  private requestConfirm(req: ConfirmDialogRequest): void {
    this.openConfirmCard(req.title, req.message, req.confirmLabel, req.isDanger, req.onConfirm);
  }

  private requestExternalLink(req: ExternalLinkRequest): void {
    this.openConfirmCard(
      tf('将在浏览器中打开{title}', 'Open {title} in Browser', { 'title': req.title }),
      req.url,
      t('前往打开'),
      false,
      () => {
        const ctx = getContext(this) as common.UIAbilityContext;
        SecurityService.openExternalUrl(ctx, req.url);
        vaultStore.showToast(t('已在浏览器打开'));
      }
    );
  }

  @Local kdbxExporting: boolean = false;

  private hasExportableData(): boolean {
    for (let i = 0; i < vaultStore.items.length; i++) {
      if (!vaultStore.items[i].deletedAt) {
        return true;
      }
    }
    return vaultStore.standaloneTotps.length > 0;
  }

  private async runExportJson(): Promise<void> {
    this.showExportSheet = false;
    if (!this.hasExportableData()) {
      vaultStore.showToast(t('当前保险箱暂无可导出的凭证'), true);
      return;
    }
    const ctx = getContext(this) as common.UIAbilityContext;
    const fileName = `SecureVault_Backup_${formatDateStamp()}.json`;
    const tempPath = vaultStore.getTempPath(fileName);
    try {
      vaultStore.exportEncryptedJsonToTemp(tempPath);
      const savedName = await SecurityService.saveTempFileToPicker(ctx, tempPath, fileName);
      if (savedName) {
        vaultStore.showToast(tf('已保存：{f}', 'Saved: {f}', { 'f': savedName }));
      }
    } catch (_) {
      vaultStore.showToast(t('导出失败，请重试'), true);
    } finally {
      SecurityService.deleteTempFile(tempPath);
    }
  }

  private async runExportKdbx(password: string): Promise<void> {
    if (this.kdbxExporting) {
      return;
    }
    if (password.length < 4) {
      vaultStore.showToast(t('请为导出的 .kdbx 文件设置保护密码（至少 4 位）。'), true);
      return;
    }
    if (!this.hasExportableData()) {
      this.showKdbxExportDialog = false;
      this.kdbxExportPwd = '';
      this.showKdbxExportPwd = false;
      vaultStore.showToast(t('当前保险箱暂无可导出的凭证'), true);
      return;
    }
    this.kdbxExporting = true;
    const ctx = getContext(this) as common.UIAbilityContext;
    const fileName = `SecureVault_${formatDateStamp()}.kdbx`;
    const tempPath = vaultStore.getTempPath(fileName);
    try {
      await vaultStore.exportKdbxToTemp(tempPath, password);
      this.showKdbxExportDialog = false;
      this.kdbxExportPwd = '';
      this.showKdbxExportPwd = false;
      const savedName = await SecurityService.saveTempFileToPicker(ctx, tempPath, fileName);
      if (savedName) {
        vaultStore.showToast(tf('已保存：{f}', 'Saved: {f}', { 'f': savedName }));
      }
    } catch (_) {
      vaultStore.showToast(t('导出失败，请重试'), true);
    } finally {
      this.kdbxExporting = false;
      SecurityService.deleteTempFile(tempPath);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Stack() {
        if (vaultStore.screen === 'onboarding') {
          OnboardingView({
            onCreateVault: () => {
              this.showCreateVaultSheet = true;
            },
            onRestoreBackup: () => {
              this.showRestoreActionSheet = true;
            },
          })
            .transition(
              TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut })
            )
        } else if (vaultStore.screen === 'unlock') {
          UnlockView()
            .transition(
              TransitionEffect.asymmetric(
                TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }),
                TransitionEffect.OPACITY
                  .combine(TransitionEffect.scale({ x: 1.04, y: 1.04 }))
                  .animation({ duration: 280, curve: Curve.EaseOut })
              )
            )
        } else {
          Column() {
            this.MainShell()
          }
          .width('100%')
          .height('100%')
          .transition(
            TransitionEffect.asymmetric(
              TransitionEffect.OPACITY
                .combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
                .animation({ duration: 300, curve: Curve.EaseOut }),
              TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseIn })
            )
          )
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.p().bgPage)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onTouch(() => {
        vaultStore.recordUserActivity();
      })

      // Dedicated zero-size bindSheet anchors (ArkUI allows only ONE bindSheet per component node)
      Row().width(0).height(0).bindSheet($$this.showCreateVaultSheet, this.CreateVaultSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showCreateVaultSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showRestoreActionSheet, this.RestoreActionSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showRestoreActionSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showEditSheet, this.EditSheetBuilder(), {
        detents: [SheetSize.LARGE],
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showEditSheet = false;
          this.editingItem = null;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showAddTotpSheet, this.AddTotpSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onWillDismiss: (dismissSheetAction: DismissSheetAction) => {
          this.showAddTotpSheet = false;
          this.editingTotp = null;
          dismissSheetAction.dismiss();
        },
        onDisappear: () => {
          this.showAddTotpSheet = false;
          this.editingTotp = null;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showTotpAddOptions, this.TotpAddOptionsSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showTotpAddOptions = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showBatchTotpSheet, this.BatchTotpImportSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showBatchTotpSheet = false;
          this.pendingBatchTotp = null;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showFolderSheet, this.FolderSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showFolderSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showTrashSheet, this.TrashSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showTrashSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showGestureSetup, this.GestureSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: false,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onWillDismiss: (dismissSheetAction: DismissSheetAction) => {
          if (dismissSheetAction.reason !== DismissReason.SLIDE_DOWN) {
            this.showGestureSetup = false;
            dismissSheetAction.dismiss();
          }
        },
        onWillSpringBackWhenDismiss: () => {
          // Block downward drag spring-back while drawing pattern
        },
        onDisappear: () => {
          this.showGestureSetup = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showWebDavSheet, this.WebDavSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showWebDavSheet = false;
          this.webdavOnboardingMode = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showImportSheet, this.ImportSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showImportSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showChangePwdSheet, this.ChangePwdSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showChangePwdSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showAboutSheet, this.AboutSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onWillDismiss: (dismissSheetAction: DismissSheetAction) => {
          if (
            dismissSheetAction.reason === DismissReason.PRESS_BACK &&
            this.aboutSubPage !== 'main'
          ) {
            this.aboutSubPage = 'main';
            return;
          }
          this.showAboutSheet = false;
          dismissSheetAction.dismiss();
        },
        onDisappear: () => {
          this.showAboutSheet = false;
          this.aboutSubPage = 'main';
        },
      })
      Row().width(0).height(0).bindSheet($$this.showVerifyPwdSheet, this.VerifyPwdSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: false,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onWillDismiss: (dismissSheetAction: DismissSheetAction) => {
          if (dismissSheetAction.reason !== DismissReason.SLIDE_DOWN) {
            this.showVerifyPwdSheet = false;
            dismissSheetAction.dismiss();
          }
        },
        onWillSpringBackWhenDismiss: () => {
          // Block downward drag spring-back while drawing pattern
        },
        onDisappear: () => {
          this.showVerifyPwdSheet = false;
          this.pendingBioTarget = '';
          this.allowGestureVerify = false;
          this.bioSyncTick += 1;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showAutoLockSheet, this.AutoLockActionSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showAutoLockSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showAppLockGuideSheet, this.AppLockGuideSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showAppLockGuideSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet($$this.showExportSheet, this.ExportActionSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          this.showExportSheet = false;
        },
      })
      Row().width(0).height(0).bindSheet(vaultStore.showWebDavConflict, this.WebDavConflictActionSheetBuilder(), {
        height: SheetSize.FIT_CONTENT,
        dragBar: true,
        showClose: false,
        backgroundColor: this.p().bgPage,
        onDisappear: () => {
          vaultStore.cancelPendingMerge();
        },
      })

      // Tier 4 Centered Alert Dialog: Remote Salt Master Password Prompt
      if (vaultStore.showRemotePwdPrompt) {
        this.RemoteMasterPwdOverlay()
      }

      // Tier 4 Centered Alert Dialog: KDBX Export Password
      if (this.showKdbxExportDialog) {
        this.KdbxExportPwdOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.p().bgPage)
    .foregroundBlurStyle(
      vaultStore.showPrivacyOverlay && vaultStore.privacyMask
        ? BlurStyle.BACKGROUND_ULTRA_THICK
        : BlurStyle.NONE
    )
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  // ---- Sheet Builders ----
  @Builder
  CreateVaultSheetBuilder() {
    CreateVaultSheet({
      onClose: () => {
        this.showCreateVaultSheet = false;
      },
    })
  }

  @Builder
  RestoreActionSheetBuilder() {
    Column({ space: 10 }) {
      Text(t('选择恢复方式'))
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.p().fgMain)
        .opacity(0.55)
        .padding({ bottom: 2 })

      // Grouped options card (iOS / HarmonyOS native ActionSheet pattern)
      Column() {
        Row() {
          Text(t('从 WebDAV 云端恢复'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
        }
        .width('100%')
        .height(52)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.showRestoreActionSheet = false;
          this.webdavOnboardingMode = true;
          setTimeout(() => {
            this.showWebDavSheet = true;
          }, 280);
        })

        Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16, right: 16 })

        Row() {
          Text(t('导入本地备份文件'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
        }
        .width('100%')
        .height(52)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.showRestoreActionSheet = false;
          setTimeout(() => {
            this.showImportSheet = true;
          }, 280);
        })
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(this.p().bgCard)
      .border({ width: 0.8, color: this.p().border })

      // Separated standalone white Cancel card
      Row() {
        Text(t('取消'))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.p().fgMain)
          .opacity(0.75)
      }
      .width('100%')
      .height(50)
      .borderRadius(16)
      .backgroundColor(this.p().bgCard)
      .border({ width: 0.8, color: this.p().border })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.showRestoreActionSheet = false;
      })
    }
    .padding({ left: 16, right: 16, top: 12, bottom: 16 })
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }

  @Builder
  EditSheetBuilder() {
    Column() {
      EditCredentialSheet({
        editItem: this.editingItem,
        onClose: () => {
          this.showEditSheet = false;
          this.editingItem = null;
        },
        onSaved: (saved: VaultItem) => {
          if (this.detailItemId.length > 0 && this.detailItemId === saved.id) {
            this.detailItemId = saved.id;
          }
          this.showEditSheet = false;
          this.editingItem = null;
        },
      })
    }
    .width('100%')
    .onTouch(() => {
      vaultStore.recordUserActivity();
    })
  }

  @Builder
  AddTotpSheetBuilder() {
    Column() {
      AddTotpSheet({
        editTotp: this.editingTotp,
        onClose: () => {
          this.showAddTotpSheet = false;
          this.editingTotp = null;
        },
        onBatchDetected: (batch: BatchTotpImportResult) => {
          this.pendingBatchTotp = batch;
          this.showBatchTotpSheet = true;
        },
      })
    }
    .width('100%')
    .onTouch(() => {
      vaultStore.recordUserActivity();
    })
  }

  @Builder
  TotpAddOptionsSheetBuilder() {
    TotpAddOptionsSheet({
      onScan: () => {
        this.showTotpAddOptions = false;
        this.scanQrDirectlyForTotp();
      },
      onManual: () => {
        this.showTotpAddOptions = false;
        this.editingTotp = null;
        this.showAddTotpSheet = true;
      },
      onImportFile: () => {
        this.showTotpAddOptions = false;
        this.importTotpFromFile();
      },
      onClose: () => {
        this.showTotpAddOptions = false;
      },
    })
  }

  @Builder
  BatchTotpImportSheetBuilder() {
    BatchTotpImportSheet({
      batch: this.pendingBatchTotp,
      onClose: () => {
        this.showBatchTotpSheet = false;
        this.pendingBatchTotp = null;
      },
    })
  }

  private async scanQrDirectlyForTotp(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const raw = await SecurityService.scanQrCode(ctx);
    if (!raw) {
      return;
    }
    const trimmed = raw.trim();
    try {
      if (trimmed.toLowerCase().startsWith('otpauth-migration://')) {
        const batch = RustCoreBridge.parseBatchTotpImport(trimmed);
        this.pendingBatchTotp = batch;
        this.showBatchTotpSheet = true;
      } else {
        const parsed = RustCoreBridge.parseOtpauthUri(trimmed);
        if (vaultStore.addStandaloneTotp(parsed.issuer, parsed.account, parsed.secret)) {
          vaultStore.showToast(t('已扫码添加动态令牌'));
        }
      }
    } catch (e) {
      vaultStore.showToast(t('无法识别该二维码，请扫描有效的两步验证二维码'), true);
    }
  }

  private async importTotpFromFile(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const tempPath = vaultStore.getTempPath(`totp_import_${Date.now()}`);
    try {
      const picked = await SecurityService.pickFileToTempPath(ctx, tempPath, ['.txt', '.json', '.2fas']);
      if (!picked) {
        return;
      }
      try {
        const content = RustCoreBridge.readExportFile(picked.tempPath);
        const batch = RustCoreBridge.parseBatchTotpImport(content);
        this.pendingBatchTotp = batch;
        this.showBatchTotpSheet = true;
      } finally {
        SecurityService.deleteTempFile(picked.tempPath);
      }
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      vaultStore.showToast(msg.length > 0 ? msg : t('文件解析失败'), true);
    }
  }

  @Builder
  FolderSheetBuilder() {
    FolderManagerSheet({
      onClose: () => {
        this.showFolderSheet = false;
      },
      onRequestConfirm: (req: ConfirmDialogRequest) => {
        this.requestConfirm(req);
      },
    })
  }

  @Builder
  TrashSheetBuilder() {
    TrashSheet({
      onClose: () => {
        this.showTrashSheet = false;
      },
      onRequestConfirm: (req: ConfirmDialogRequest) => {
        this.requestConfirm(req);
      },
    })
  }

  @Builder
  GestureSheetBuilder() {
    GestureSetupSheet({
      onClose: () => {
        this.showGestureSetup = false;
      },
    })
  }

  @Builder
  WebDavSheetBuilder() {
    Column() {
      WebDavSheet({
        isOnboardingRestore: this.webdavOnboardingMode,
        onClose: () => {
          this.showWebDavSheet = false;
          this.webdavOnboardingMode = false;
        },
        onRequestConfirm: (req: ConfirmDialogRequest) => {
          this.requestConfirm(req);
        },
      })
    }
    .width('100%')
    .onTouch(() => {
      vaultStore.recordUserActivity();
    })
  }

  @Builder
  ImportSheetBuilder() {
    Column() {
      ImportFlowSheet({
        onClose: () => {
          this.showImportSheet = false;
        },
        onRequestConfirm: (req: ConfirmDialogRequest) => {
          this.requestConfirm(req);
        },
      })
    }
    .width('100%')
    .onTouch(() => {
      vaultStore.recordUserActivity();
    })
  }

  @Builder
  ChangePwdSheetBuilder() {
    ChangeMasterPwdSheet({
      onClose: () => {
        this.showChangePwdSheet = false;
      },
    })
  }

  @Builder
  AboutSheetBuilder() {
    AboutSheet({
      subPage: this.aboutSubPage,
      onChangeSubPage: (next: AboutSubPage) => {
        this.aboutSubPage = next;
      },
      onClose: () => {
        this.showAboutSheet = false;
        this.aboutSubPage = 'main';
      },
      onOpenExternalLink: (req: ExternalLinkRequest) => {
        this.requestExternalLink(req);
      },
    })
  }

  private applyAppLockTarget(
    target: 'face' | 'finger' | 'gesture' | 'disable_lock',
    fromSheet: boolean,
    delayToast: boolean = false
  ): void {
    const notify = (msg: string): void => {
      if (delayToast) {
        setTimeout(() => {
          vaultStore.showToast(msg);
        }, 280);
      } else {
        vaultStore.showToast(msg);
      }
    };
    if (target === 'face') {
      vaultStore.bioFaceOn = true;
      vaultStore.saveMeta();
      notify(`${t('面容识别')} ${t('已开启')}`);
    } else if (target === 'finger') {
      vaultStore.bioFingerOn = true;
      vaultStore.saveMeta();
      notify(`${t('指纹识别')} ${t('已开启')}`);
    } else if (target === 'disable_lock') {
      vaultStore.requireUnlock = false;
      vaultStore.bioFaceOn = false;
      vaultStore.bioFingerOn = false;
      vaultStore.gestureOn = false;
      vaultStore.gesturePattern = '';
      vaultStore.saveMeta();
      notify(t('已关闭应用锁'));
    } else if (target === 'gesture') {
      if (fromSheet) {
        setTimeout(() => {
          this.showGestureSetup = true;
        }, 180);
      } else {
        this.showGestureSetup = true;
      }
    }
    this.bioSyncTick += 1;
  }

  private async requestAppLockEnable(
    target: 'face' | 'finger' | 'gesture' | 'disable_lock'
  ): Promise<void> {
    if (this.appLockAuthBusy) {
      return;
    }
    this.appLockAuthBusy = true;
    try {
      if (target === 'face' || target === 'finger') {
        const outcome = await SecurityService.authenticateBiometricDetailed(
          target === 'face',
          target === 'finger',
          t('取消'),
          target === 'face' ? t('验证面容以开启面容识别') : t('验证指纹以开启指纹识别')
        );
        if (outcome === 'success') {
          this.applyAppLockTarget(target, false, true);
          return;
        }
        this.bioSyncTick += 1;
        if (outcome !== 'cancelled') {
          vaultStore.showToast(
            target === 'face' ? t('面容识别暂不可用或未通过验证') : t('指纹识别暂不可用或未通过验证'),
            true
          );
        }
        return;
      }

      const hasBio = vaultStore.bioFaceOn || vaultStore.bioFingerOn;
      const hasGesture = vaultStore.gestureOn && vaultStore.gesturePattern.length >= 4;

      if (hasBio) {
        const fallbackLabel = hasGesture ? t('使用手势密码') : t('使用主密码');
        const outcome = target === 'disable_lock'
          ? await SecurityService.authenticateBiometricDetailed(
              vaultStore.bioFaceOn,
              vaultStore.bioFingerOn,
              fallbackLabel,
              t('验证身份以关闭应用锁')
            )
          : await SecurityService.authenticateBiometricDetailed(
              vaultStore.bioFaceOn,
              vaultStore.bioFingerOn,
              fallbackLabel,
              t('验证身份以管理手势密码')
            );
        if (outcome === 'success') {
          this.applyAppLockTarget(target, false, true);
          return;
        }
        if (outcome === 'cancelled') {
          this.bioSyncTick += 1;
          return;
        }
        // Biometric failed, unavailable, or user tapped fallback button: fall back to gesture or master password
        this.pendingBioTarget = target;
        this.allowGestureVerify = hasGesture;
        this.showVerifyPwdSheet = true;
        return;
      }

      this.pendingBioTarget = target;
      this.allowGestureVerify = hasGesture;
      this.showVerifyPwdSheet = true;
    } finally {
      this.appLockAuthBusy = false;
    }
  }

  @Builder
  VerifyPwdSheetBuilder() {
    VerifyPwdSheet({
      allowGestureVerify: this.allowGestureVerify,
      isDisableLock: this.pendingBioTarget === 'disable_lock',
      onCancel: () => {
        this.showVerifyPwdSheet = false;
        this.pendingBioTarget = '';
        this.allowGestureVerify = false;
        this.bioSyncTick += 1;
      },
      onVerified: () => {
        const target = this.pendingBioTarget;
        this.showVerifyPwdSheet = false;
        this.pendingBioTarget = '';
        this.allowGestureVerify = false;
        if (target !== '') {
          this.applyAppLockTarget(target, true);
        }
      },
    })
  }

  @Builder
  AutoLockActionSheetBuilder() {
    Column({ space: 12 }) {
      Column({ space: 4 }) {
        Text(t('自动锁定'))
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
        Text(t('切后台超时或前台无操作超时均会自动锁定'))
          .fontSize(11)
          .fontColor(this.p().fgMain)
          .opacity(0.55)
      }

      Column() {
        ForEach(AUTO_LOCK_OPTIONS, (opt: AutoLockOption, idx: number) => {
          if (idx > 0) {
            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
          }
          Row() {
            Text(t(opt))
              .fontSize(14)
              .fontWeight(vaultStore.autoLock === opt ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(vaultStore.autoLock === opt ? this.p().brand : this.p().fgMain)
              .layoutWeight(1)
            if (vaultStore.autoLock === opt) {
              Text('✓').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.p().brand)
            }
          }
          .width('100%')
          .height(48)
          .padding({ left: 16, right: 16 })
          .onClick(() => {
            vaultStore.autoLock = opt;
            vaultStore.recordUserActivity();
            vaultStore.saveMeta();
            this.showAutoLockSheet = false;
            vaultStore.showToast(
              tf('自动锁定已设为：{v}', 'Auto-lock set to: {v}', { 'v': t(opt) })
            );
          })
        })
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(this.p().bgCard)
      .border({ width: 1, color: this.p().border })
    }
    .padding({ left: 16, right: 16, top: 14, bottom: 16 })
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }

  @Builder
  AppLockGuideSheetBuilder() {
    Column({ space: 12 }) {
      Column({ space: 4 }) {
        Text(t('建议开启快捷解锁'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
        Text(t('开启面容、指纹或手势密码后，解锁时将优先使用生物识别，无需每次手输主密码。'))
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.p().fgMain)
          .opacity(0.6)
          .textAlign(TextAlign.Center)
          .padding({ left: 8, right: 8 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)

      Column() {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(t('开启面容识别'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().brand)
            Text(t('最高优先级，进入解锁页自动刷脸'))
              .fontSize(11)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .onClick(() => {
          this.showAppLockGuideSheet = false;
          setTimeout(() => {
            this.requestAppLockEnable('face');
          }, 180);
        })

        Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(t('开启指纹识别'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
            Text(t('快捷安全，面容不可用时也可自动切换'))
              .fontSize(11)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .onClick(() => {
          this.showAppLockGuideSheet = false;
          setTimeout(() => {
            this.requestAppLockEnable('finger');
          }, 180);
        })

        Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(t('设置手势密码'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
            Text(t('绘制九宫格图案，作为快捷或备用解锁方式'))
              .fontSize(11)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .onClick(() => {
          this.showAppLockGuideSheet = false;
          setTimeout(() => {
            this.requestAppLockEnable('gesture');
          }, 180);
        })
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(this.p().bgCard)
      .border({ width: 1, color: this.p().border })

      Button(t('暂不设置（使用主密码）'))
        .width('100%')
        .height(44)
        .borderRadius(14)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .backgroundColor(this.p().bgCard)
        .fontColor(this.p().fgMain)
        .opacity(0.75)
        .border({ width: 1, color: this.p().border })
        .onClick(() => {
          this.showAppLockGuideSheet = false;
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 16 })
    .backgroundColor(this.p().bgPage)
  }

  @Builder
  ExportActionSheetBuilder() {
    Column({ space: 12 }) {
      Column({ space: 4 }) {
        Text(t('导出加密备份'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
        Text(t('选择导出格式，全程在设备本地加密生成'))
          .fontSize(12)
          .fontColor(this.p().fgMain)
          .opacity(0.6)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)

      Column() {
        Row({ space: 10 }) {
          Column({ space: 3 }) {
            Row({ space: 6 }) {
              Text(t('锁匣加密备份 (.json)'))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().fgMain)
              Text(t('推荐'))
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().brand)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor(this.p().brandSoft)
            }
            Text(t('使用当前主密码加密，含凭证、文件夹与独立验证器'))
              .fontSize(11)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor(this.p().bgSub) },
        })
        .onClick(() => {
          this.runExportJson();
        })

        Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

        Row({ space: 10 }) {
          Column({ space: 3 }) {
            Text(t('KeePass 数据库 (.kdbx)'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
            Text(t('通用标准格式，可自定义密码导入其他密码管理器'))
              .fontSize(11)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor(this.p().bgSub) },
        })
        .onClick(() => {
          this.showExportSheet = false;
          this.kdbxExportPwd = '';
          setTimeout(() => {
            this.showKdbxExportDialog = true;
          }, 260);
        })
      }
      .width('100%')
      .borderRadius(16)
      .clip(true)
      .backgroundColor(this.p().bgCard)
      .border({ width: 1, color: this.p().border })

      Button(t('取消'))
        .width('100%')
        .height(44)
        .borderRadius(14)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .backgroundColor(this.p().bgCard)
        .fontColor(this.p().fgMain)
        .opacity(0.75)
        .border({ width: 1, color: this.p().border })
        .onClick(() => {
          this.showExportSheet = false;
        })
    }
    .padding({ left: 16, right: 16, top: 14, bottom: 16 })
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }

  @Builder
  WebDavConflictActionSheetBuilder() {
    WebDavConflictSheet()
  }

  // ---- Tier 4 Centered Alert Dialog Overlays ----
  @Builder
  RemoteMasterPwdOverlay() {
    Stack() {
      Column({ space: 14 }) {
        Text(t('输入云端保险箱主密码'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
          .textAlign(TextAlign.Center)

        Text(t('云端备份的加密信息与本机不同，请输入对应的主密码以解密并同步。'))
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.p().fgMain)
          .opacity(0.65)
          .textAlign(TextAlign.Center)

        Row({ space: 6 }) {
          TextInput({ placeholder: t('输入主密码'), text: this.remotePwdInput })
            .type(this.showRemotePwd ? InputType.Normal : InputType.Password)
            .showPasswordIcon(false)
            .enterKeyType(EnterKeyType.Done)
            .fontSize(14)
            .fontColor(this.p().fgMain)
            .placeholderColor(this.p().placeholder)
            .placeholderFont({ size: 14 })
            .padding({ left: 0, right: 0 })
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .height('100%')
            .onChange((v: string) => {
              this.remotePwdInput = v;
            })
            .onSubmit(() => {
              void this.submitRemotePwd();
            })
          SymbolGlyph(this.showRemotePwd ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
            .fontSize(17)
            .fontColor([this.p().fgMain])
            .opacity(0.5)
            .padding({ left: 6, right: 4 })
            .onClick(() => {
              this.showRemotePwd = !this.showRemotePwd;
            })
        }
        .width('100%')
        .height(46)
        .padding({ left: 14, right: 12 })
        .borderRadius(12)
        .backgroundColor(this.p().bgSub)
        .border({ width: 1, color: this.p().border })

        Row({ space: 10 }) {
          Button(t('取消'))
            .layoutWeight(1)
            .height(40)
            .borderRadius(12)
            .fontSize(13)
            .backgroundColor(this.p().bgSub)
            .fontColor(this.p().fgMain)
            .border({ width: 1, color: this.p().border })
            .enabled(!this.remotePwdSubmitting)
            .onClick(() => {
              this.remotePwdInput = '';
              this.showRemotePwd = false;
              vaultStore.cancelRemoteMasterPassword();
            })
          Button(this.remotePwdSubmitting ? t('处理中...') : t('解密并同步'))
            .layoutWeight(1)
            .height(40)
            .borderRadius(12)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .enabled(!this.remotePwdSubmitting)
            .onClick(() => {
              void this.submitRemotePwd();
            })
        }.width('100%')
      }
      .width('84%')
      .constraintSize({ maxWidth: 320 })
      .padding(20)
      .borderRadius(20)
      .backgroundColor(this.p().bgCard)
      .border({ width: 1, color: this.p().border })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  private async submitRemotePwd(): Promise<void> {
    if (this.remotePwdSubmitting) {
      return;
    }
    this.remotePwdSubmitting = true;
    try {
      const ok = await vaultStore.submitRemoteMasterPassword(this.remotePwdInput);
      if (ok) {
        this.remotePwdInput = '';
        this.showRemotePwd = false;
      }
    } finally {
      this.remotePwdSubmitting = false;
    }
  }

  @Builder
  KdbxExportPwdOverlay() {
    Stack() {
      Column({ space: 14 }) {
        Text(t('设置 KeePass 导出密码'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
          .textAlign(TextAlign.Center)

        Text(t('请为导出的 .kdbx 文件设置保护密码（至少 4 位）。'))
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.p().fgMain)
          .opacity(0.65)
          .textAlign(TextAlign.Center)

        Row({ space: 6 }) {
          TextInput({ placeholder: t('输入导出密码'), text: this.kdbxExportPwd })
            .type(this.showKdbxExportPwd ? InputType.Normal : InputType.Password)
            .showPasswordIcon(false)
            .enterKeyType(EnterKeyType.Done)
            .fontSize(14)
            .fontColor(this.p().fgMain)
            .placeholderColor(this.p().placeholder)
            .placeholderFont({ size: 14 })
            .padding({ left: 0, right: 0 })
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .height('100%')
            .onChange((v: string) => {
              this.kdbxExportPwd = v;
            })
            .onSubmit(() => {
              if (!this.kdbxExporting) {
                this.runExportKdbx(this.kdbxExportPwd);
              }
            })
          SymbolGlyph(this.showKdbxExportPwd ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
            .fontSize(17)
            .fontColor([this.p().fgMain])
            .opacity(0.5)
            .padding({ left: 6, right: 4 })
            .onClick(() => {
              this.showKdbxExportPwd = !this.showKdbxExportPwd;
            })
        }
        .width('100%')
        .height(46)
        .padding({ left: 14, right: 12 })
        .borderRadius(12)
        .backgroundColor(this.p().bgSub)
        .border({ width: 1, color: this.p().border })

        Row({ space: 10 }) {
          Button(t('取消'))
            .layoutWeight(1)
            .height(40)
            .borderRadius(12)
            .fontSize(13)
            .backgroundColor(this.p().bgSub)
            .fontColor(this.p().fgMain)
            .border({ width: 1, color: this.p().border })
            .enabled(!this.kdbxExporting)
            .onClick(() => {
              this.showKdbxExportDialog = false;
              this.kdbxExportPwd = '';
              this.showKdbxExportPwd = false;
            })
          Button(this.kdbxExporting ? t('导出中...') : t('导出'))
            .layoutWeight(1)
            .height(40)
            .borderRadius(12)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .opacity(this.kdbxExporting ? 0.6 : 1)
            .enabled(!this.kdbxExporting)
            .onClick(() => {
              this.runExportKdbx(this.kdbxExportPwd);
            })
        }.width('100%')
      }
      .width('84%')
      .constraintSize({ maxWidth: 320 })
      .padding(20)
      .borderRadius(20)
      .backgroundColor(this.p().bgCard)
      .border({ width: 1, color: this.p().border })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  // ---- Main 4-Tab Shell ----
  @Builder
  MainShell() {
    Stack() {
      // Base 4-tab shell stays mounted while DetailView is open so list scroll position is preserved
      Column() {
        if (vaultStore.navStyle === 'floating') {
          Stack({ alignContent: Alignment.Bottom }) {
            Column() {
              if (vaultStore.activeTab === 'vault') {
                this.VaultTab()
              } else if (vaultStore.activeTab === 'totp') {
                this.TotpTab()
              } else if (vaultStore.activeTab === 'generator') {
                this.GeneratorTab()
              } else {
                this.PreferencesTab()
              }
            }
            .width('100%')
            .height('100%')

            this.FloatingNavBar()
          }
          .width('100%')
          .height('100%')
        } else {
          Column() {
            Column() {
              if (vaultStore.activeTab === 'vault') {
                this.VaultTab()
              } else if (vaultStore.activeTab === 'totp') {
                this.TotpTab()
              } else if (vaultStore.activeTab === 'generator') {
                this.GeneratorTab()
              } else {
                this.PreferencesTab()
              }
            }
            .layoutWeight(1)
            .width('100%')

            Column() {
              Row() {
                this.NavBtn('vault', $r('sys.symbol.lock'), $r('sys.symbol.lock_fill'), t('保险箱'), false)
                this.NavBtn('totp', $r('sys.symbol.checkmark_shield'), $r('sys.symbol.checkmark_shield_fill'), t('验证器'), false)
                this.NavBtn('generator', $r('sys.symbol.key'), $r('sys.symbol.key_fill'), t('生成器'), false)
                this.NavBtn('settings', $r('sys.symbol.gearshape'), $r('sys.symbol.gearshape_fill'), t('首选项'), false)
              }
              .width('100%')
              .height(46)
              .translate({ y: 4 })
            }
            .width('100%')
            .backgroundColor(this.p().bgCard)
            .border({ width: { top: 0.5 }, color: this.p().divider })
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .height('100%')
      .translate({ x: this.detailItemId.length > 0 ? -24 : 0 })
      .animation({ duration: 350, curve: curves.cubicBezierCurve(0.2, 0.0, 0.0, 1.0) })

      // Subtle dim scrim behind pushing detail page (native push/pop depth)
      if (this.detailItemId.length > 0) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#1F000000')
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
          .hitTestBehavior(HitTestMode.None)
          .transition(
            TransitionEffect.OPACITY.animation({
              duration: 350,
              curve: Curve.EaseOut,
            })
          )
      }

      // Grounded native right-edge Push / Pop Detail Page overlay
      if (this.detailItemId.length > 0) {
        Column() {
          DetailView({
            itemId: this.detailItemId,
            tickNow: this.tickNow,
            closeLargeTypeTick: this.detailLargeTypeCloseTick,
            onLargeTypeChange: (open: boolean) => {
              this.detailLargeTypeOpen = open;
            },
            onBack: () => {
              this.detailLargeTypeOpen = false;
              this.detailItemId = '';
            },
            onEdit: (item: VaultItem) => {
              this.editingItem = item;
              this.showEditSheet = true;
            },
            onRequestConfirm: (req: ConfirmDialogRequest) => {
              this.requestConfirm(req);
            },
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.p().bgPage)
        .shadow({ radius: 24, color: '#24000000', offsetX: -4, offsetY: 0 })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .transition(
          TransitionEffect.asymmetric(
            TransitionEffect.move(TransitionEdge.END)
              .animation({ duration: 350, curve: curves.cubicBezierCurve(0.2, 0.0, 0.0, 1.0) }),
            TransitionEffect.move(TransitionEdge.END)
              .animation({ duration: 320, curve: curves.cubicBezierCurve(0.2, 0.0, 0.0, 1.0) })
          )
        )
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  FloatingNavBar() {
    Stack({ alignContent: Alignment.Bottom }) {
      // Airy translucent bottom feather scrim so cards softly peek beneath the floating capsule
      Column()
        .width('100%')
        .height(76)
        .linearGradient({
          direction: GradientDirection.Bottom,
          colors: vaultStore.theme === 'dark'
            ? [['#000B0F19', 0.0], ['#590B0F19', 0.55], ['#990B0F19', 1.0]]
            : [['#00F2F2F7', 0.0], ['#59F2F2F7', 0.55], ['#94F2F2F7', 1.0]],
        })
        .hitTestBehavior(HitTestMode.None)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])

      Row() {
        Row() {
          this.NavBtn('vault', $r('sys.symbol.lock'), $r('sys.symbol.lock_fill'), t('保险箱'), true)
          this.NavBtn('totp', $r('sys.symbol.checkmark_shield'), $r('sys.symbol.checkmark_shield_fill'), t('验证器'), true)
          this.NavBtn('generator', $r('sys.symbol.key'), $r('sys.symbol.key_fill'), t('生成器'), true)
          this.NavBtn('settings', $r('sys.symbol.gearshape'), $r('sys.symbol.gearshape_fill'), t('首选项'), true)
        }
        .layoutWeight(1)
        .height(54)
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .borderRadius(27)
        .backgroundColor(vaultStore.theme === 'dark' ? '#BA1E1F29' : '#CCFFFFFF')
        .backdropBlur(28)
        .border({
          width: 0.8,
          color: vaultStore.theme === 'dark' ? '#28FFFFFF' : '#E8EAF4',
          radius: 27,
        })
        .shadow({
          radius: 16,
          color: vaultStore.theme === 'dark' ? '#40000000' : '#16111827',
          offsetY: 4,
        })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 0 })
      .translate({ y: 6 })
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  private tabBounceTrigger(tab: HomeTab): number {
    if (tab === 'vault') {
      return this.tabBounceVault;
    }
    if (tab === 'totp') {
      return this.tabBounceTotp;
    }
    if (tab === 'generator') {
      return this.tabBounceGen;
    }
    return this.tabBounceSettings;
  }

  private bumpTabBounce(tab: HomeTab): void {
    if (tab === 'vault') {
      this.tabBounceVault += 1;
    } else if (tab === 'totp') {
      this.tabBounceTotp += 1;
    } else if (tab === 'generator') {
      this.tabBounceGen += 1;
    } else {
      this.tabBounceSettings += 1;
    }
  }

  @Builder
  NavBtn(tab: HomeTab, iconOutline: Resource, iconFilled: Resource, label: string, _isFloating: boolean) {
    Column({ space: 2 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        SymbolGlyph(vaultStore.activeTab === tab ? iconFilled : iconOutline)
          .fontSize(20)
          .fontColor([vaultStore.activeTab === tab ? this.p().brand : this.p().fgMain])
          .opacity(vaultStore.activeTab === tab ? 1 : 0.48)
          .symbolEffect(
            new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
            this.tabBounceTrigger(tab)
          )
        if (tab === 'settings' && vaultStore.latestReleaseVersion.length > 0) {
          Circle({ width: 6, height: 6 })
            .fill('#EF4444')
            .offset({ x: 3, y: -1 })
        }
      }
      Text(label)
        .fontSize(10.5)
        .fontWeight(vaultStore.activeTab === tab ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(vaultStore.activeTab === tab ? this.p().brand : this.p().fgMain)
        .opacity(vaultStore.activeTab === tab ? 1 : 0.55)
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      vaultStore.activeTab = tab;
      if (tab === 'totp') {
        this.tickNow = Date.now();
      }
      this.bumpTabBounce(tab);
    })
  }

  // ---- TAB 1: VAULT ----
  @Builder
  VaultTab() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column({ space: 10 }) {
        // Header
        Row() {
          Column({ space: 3 }) {
            Text(t('保险箱'))
              .fontSize(21)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.p().fgMain)

            if (vaultStore.activeFolder === ALL_FOLDER_FILTER) {
              Text(tf('共 {n} 条凭证', '{n} credentials', { 'n': this.activeVaultCount() }))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.55)
            } else {
              Row({ space: 4 }) {
                Text(
                  vaultStore.activeFolder === DEFAULT_FOLDER
                    ? t('默认')
                    : vaultStore.activeFolder
                )
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().brand)
                  .maxLines(1)
                  .wordBreak(WordBreak.BREAK_ALL)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 160 })
                Text('✕')
                  .fontSize(10)
                  .fontColor(this.p().brand)
                  .flexShrink(0)
              }
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(10)
              .backgroundColor(this.p().brandSoft)
              .onClick(() => {
                vaultStore.activeFolder = ALL_FOLDER_FILTER;
              })
            }
          }.layoutWeight(1).padding({ right: 8 }).alignItems(HorizontalAlign.Start)

          Row({ space: 6 }) {
            Stack() {
              SymbolGlyph($r('sys.symbol.folder'))
                .fontSize(15)
                .fontColor([this.p().fgMain])
                .opacity(0.85)
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
            .onClick(() => {
              this.showFolderSheet = true;
            })

            Stack({ alignContent: Alignment.TopEnd }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(15)
                  .fontColor([this.p().fgMain])
                  .opacity(0.85)
              }
              .width(32)
              .height(32)
              .borderRadius(16)
              .backgroundColor(this.p().bgCard)
              .border({ width: 0.8, color: this.p().border })

              if (this.trashedCount() > 0) {
                Text(`${this.trashedCount()}`)
                  .fontSize(9.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 4, right: 4 })
                  .height(15)
                  .borderRadius(7.5)
                  .backgroundColor(this.p().danger)
                  .offset({ x: 3, y: -3 })
              }
            }
            .onClick(() => {
              this.showTrashSheet = true;
            })

            Stack() {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor([this.p().brand])
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.p().brandSoft)
            .onClick(() => {
              this.editingItem = null;
              this.showEditSheet = true;
            })
          }
        }.width('100%').justifyContent(FlexAlign.SpaceBetween).alignItems(VerticalAlign.Center)

        // Search Box
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .fontColor([this.p().fgMain])
            .opacity(0.45)
          TextInput({ placeholder: t('搜索标题、账号或网址'), text: vaultStore.searchQuery })
            .fontSize(14)
            .fontColor(this.p().fgMain)
            .placeholderColor(this.p().placeholder)
            .placeholderFont({ size: 14 })
            .padding({ left: 0, right: 0 })
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .height('100%')
            .onChange((v: string) => {
              vaultStore.searchQuery = v;
            })
          if (vaultStore.searchQuery.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle'))
              .fontSize(16)
              .fontColor([this.p().fgMain])
              .opacity(0.45)
              .padding({ left: 4 })
              .onClick(() => {
                vaultStore.searchQuery = '';
              })
          }
        }
        .width('100%')
        .height(42)
        .padding({ left: 14, right: 14 })
        .borderRadius(12)
        .backgroundColor(this.p().bgCard)
        .border({ width: 1, color: this.p().border })

        // Category Pills
        Scroll() {
          Row({ space: 6 }) {
            ForEach(CAT_PILLS, (opt: LabelOption) => {
              Text(t(opt.label))
                .fontSize(12)
                .fontWeight(vaultStore.activeCat === opt.key ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(vaultStore.activeCat === opt.key ? '#FFFFFF' : this.p().fgMain)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(14)
                .backgroundColor(vaultStore.activeCat === opt.key ? this.p().brand : this.p().bgCard)
                .border({
                  width: 1,
                  color: vaultStore.activeCat === opt.key ? this.p().brand : this.p().border,
                })
                .onClick(() => {
                  vaultStore.activeCat = opt.key;
                })
            })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .width('100%')

        // List or Empty State
        if (this.filteredVaultItems().length === 0) {
          Column({ space: 6 }) {
            Text(this.activeVaultCount() === 0 ? t('暂无凭证') : t('未找到匹配的凭证'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
            if (this.activeVaultCount() === 0) {
              Text(t('点击右上角 + 添加第一条凭证'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.45)
            }
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10 }) {
            ForEach(this.filteredVaultItems(), (item: VaultItem) => {
              ListItem() {
                Row({ space: 12 }) {
                  Stack() {
                    Text(item.title.length > 0 ? item.title.charAt(0).toUpperCase() : '?')
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.p().brand)
                  }
                  .width(38)
                  .height(38)
                  .borderRadius(11)
                  .backgroundColor(this.p().brandSoft)

                  Column({ space: 2 }) {
                    Row({ space: 6 }) {
                      Text(item.title)
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.p().fgMain)
                        .maxLines(1)
                        .wordBreak(WordBreak.BREAK_ALL)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                      if (item.isFavorite) {
                        SymbolGlyph($r('sys.symbol.star_fill'))
                          .fontSize(13.5)
                          .fontColor(['#F59E0B'])
                          .flexShrink(0)
                      }
                      if (item.otpSecret && item.otpSecret.length > 0) {
                        Text('2FA')
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.p().success)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.p().successSoft)
                          .maxLines(1)
                          .flexShrink(0)
                      }
                      if (this.expiryBadge(item.expiresAt).show) {
                        Text(this.expiryBadge(item.expiresAt).label)
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(
                            this.expiryBadge(item.expiresAt).expired ? this.p().danger : this.p().warn
                          )
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(
                            this.expiryBadge(item.expiresAt).expired
                              ? this.p().dangerSoft
                              : this.p().warnSoft
                          )
                          .maxLines(1)
                          .flexShrink(0)
                      }
                    }
                    Text(
                      item.username ||
                        item.cardNumber ||
                        item.identityName ||
                        t(normalizeFolderName(item.folder))
                    )
                      .fontSize(12)
                      .fontColor(this.p().fgMain)
                      .opacity(0.55)
                      .maxLines(1)
                      .wordBreak(WordBreak.BREAK_ALL)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)

                  if (this.quickCopyInfo(item).value.length > 0) {
                    Button(this.quickCopyInfo(item).label)
                      .height(28)
                      .padding({ left: 10, right: 10 })
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .borderRadius(14)
                      .backgroundColor(this.p().brandSoft)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        const info = this.quickCopyInfo(item);
                        SecurityService.copySensitive(info.value);
                        vaultStore.showToast(info.toast);
                      })
                  } else {
                    Text('›')
                      .fontSize(18)
                      .fontColor(this.p().fgMain)
                      .opacity(0.35)
                      .padding({ right: 4 })
                  }
                }
                .width('100%')
                .padding(14)
                .borderRadius(16)
                .backgroundColor(this.p().bgCard)
                .border({ width: 1, color: this.p().border })
                .onClick(() => {
                  this.detailItemId = item.id;
                })
              }
            }, (item: VaultItem) => `${item.id}_${item.updatedAt}_${item.isFavorite ? '1' : '0'}_${item.expiresAt ?? ''}_${item.folder ?? ''}`)
          }
          .layoutWeight(1)
          .width('100%')
          .contentEndOffset(vaultStore.navStyle === 'floating' ? 88 : 16)
          .scrollBar(BarState.Off)
          .expandSafeArea(
            vaultStore.navStyle === 'floating' ? [SafeAreaType.SYSTEM] : [],
            vaultStore.navStyle === 'floating' ? [SafeAreaEdge.BOTTOM] : []
          )
        }
      }
      .padding({ left: 16, right: 16, top: 8 })
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }

  // ---- TAB 2: AUTHENTICATOR (2FA) ----
  @Builder
  TotpTab() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column({ space: 10 }) {
        Row() {
          Column({ space: 3 }) {
            Text(t('验证器')).fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.p().fgMain)
            Text(
              tf('共 {n} 个动态令牌', '{n} 2FA tokens', { 'n': vaultStore.standaloneTotps.length })
            )
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
          }.alignItems(HorizontalAlign.Start)

          Stack() {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor([this.p().brand])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.p().brandSoft)
          .onClick(() => {
            this.editingTotp = null;
            this.showTotpAddOptions = true;
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)

        // Search Box
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .fontColor([this.p().fgMain])
            .opacity(0.45)
          TextInput({ placeholder: t('搜索令牌名称或备注账号'), text: vaultStore.totpSearch })
            .fontSize(14)
            .fontColor(this.p().fgMain)
            .placeholderColor(this.p().placeholder)
            .placeholderFont({ size: 14 })
            .padding({ left: 0, right: 0 })
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .height('100%')
            .onChange((v: string) => {
              vaultStore.totpSearch = v;
            })
          if (vaultStore.totpSearch.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle'))
              .fontSize(16)
              .fontColor([this.p().fgMain])
              .opacity(0.45)
              .padding({ left: 4 })
              .onClick(() => {
                vaultStore.totpSearch = '';
              })
          }
        }
        .width('100%')
        .height(42)
        .padding({ left: 14, right: 14 })
        .borderRadius(12)
        .backgroundColor(this.p().bgCard)
        .border({ width: 1, color: this.p().border })

        if (this.filteredTotps().length === 0) {
          Column({ space: 6 }) {
            Text(vaultStore.standaloneTotps.length === 0 ? t('暂无动态令牌') : t('未找到匹配的动态令牌'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
            if (vaultStore.standaloneTotps.length === 0) {
              Text(t('点击右上角 + 扫码或手动添加'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.45)
            }
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 10, scroller: this.totpListScroller }) {
            ForEach(this.filteredTotps(), (tok: StandaloneTotp) => {
              ListItem() {
                this.TotpTokenCard(tok)
              }
              .swipeAction({
                end: {
                  builder: () => {
                    this.TotpSwipeActions(tok)
                  },
                },
              })
            }, (tok: StandaloneTotp) => `${tok.id}_${tok.issuer}_${tok.account}_${tok.secret}`)
          }
          .layoutWeight(1)
          .width('100%')
          .contentEndOffset(vaultStore.navStyle === 'floating' ? 88 : 16)
          .scrollBar(BarState.Off)
          .expandSafeArea(
            vaultStore.navStyle === 'floating' ? [SafeAreaType.SYSTEM] : [],
            vaultStore.navStyle === 'floating' ? [SafeAreaEdge.BOTTOM] : []
          )
        }
      }
      .padding({ left: 16, right: 16, top: 8 })
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  TotpSwipeActions(tok: StandaloneTotp) {
    Row({ space: 6 }) {
      Column({ space: 3 }) {
        SymbolGlyph($r('sys.symbol.square_and_pencil'))
          .fontSize(16)
          .fontColor([this.p().brand])
        Text(t('编辑'))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.p().brand)
      }
      .width(58)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(14)
      .backgroundColor(this.p().brandSoft)
      .onClick(() => {
        this.totpListScroller.closeAllSwipeActions();
        this.editingTotp = tok;
        this.showAddTotpSheet = true;
      })

      Column({ space: 3 }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(16)
          .fontColor(['#FFFFFF'])
        Text(t('删除'))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
      }
      .width(58)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(14)
      .backgroundColor(this.p().danger)
      .onClick(() => {
        this.totpListScroller.closeAllSwipeActions();
        this.requestConfirm({
          title: t('移除动态令牌？'),
          message: t('移除后将不再生成该服务的动态验证码，请确认已在对应平台解绑或保留了备份密钥。'),
          confirmLabel: t('确认移除'),
          isDanger: true,
          onConfirm: () => {
            vaultStore.removeStandaloneTotp(tok.id);
          },
        });
      })
    }
    .padding({ left: 8 })
    .height('100%')
  }

  @Builder
  TotpTokenCard(tok: StandaloneTotp) {
    Row({ space: 12 }) {
      Stack() {
        Text(tok.issuer.length > 0 ? tok.issuer.charAt(0).toUpperCase() : '?')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().brand)
      }
      .width(38)
      .height(38)
      .borderRadius(11)
      .backgroundColor(this.p().brandSoft)
      .flexShrink(0)

      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(tok.issuer)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
            .maxLines(1)
            .wordBreak(WordBreak.BREAK_ALL)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize(
              tok.account.trim().length > 0 && tok.account.trim() !== tok.issuer.trim()
                ? { maxWidth: '62%' }
                : {}
            )
            .flexShrink(1)
          if (tok.secret.trim().toLowerCase().startsWith('steam://')) {
            Text('Steam')
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().brand)
              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor(this.p().brandSoft)
              .flexShrink(0)
          }
          if (tok.account.trim().length > 0 && tok.account.trim() !== tok.issuer.trim()) {
            Text(tok.account)
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.48)
              .maxLines(1)
              .wordBreak(WordBreak.BREAK_ALL)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.liveTotpFor(tok.secret).fmt)
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontFamily('monospace')
          .letterSpacing(1.4)
          .maxLines(1)
          .fontColor(this.liveTotpFor(tok.secret).rem <= 5 ? this.p().danger : this.p().brand)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Stack({ alignContent: Alignment.Center }) {
        Progress({
          value: this.liveTotpFor(tok.secret).rem,
          total: this.liveTotpFor(tok.secret).period,
          type: ProgressType.Ring,
        })
          .width(32)
          .height(32)
          .color(this.liveTotpFor(tok.secret).rem <= 5 ? this.p().danger : this.p().brand)
          .backgroundColor(this.p().bgSub)
          .style({ strokeWidth: 2.5 })
        Text(`${this.liveTotpFor(tok.secret).rem}`)
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontFamily('monospace')
          .fontColor(this.liveTotpFor(tok.secret).rem <= 5 ? this.p().danger : this.p().brand)
      }
      .width(32)
      .height(32)
      .flexShrink(0)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .borderRadius(16)
    .backgroundColor(this.p().bgCard)
    .border({ width: 1, color: this.p().border })
    .onClick(() => {
      const raw = this.liveTotpFor(tok.secret).raw;
      if (raw.length === 0) {
        vaultStore.showToast(t('密钥无效'), true);
        return;
      }
      SecurityService.copySensitive(raw);
      vaultStore.showToast(t('已复制验证码'));
    })
  }

  // ---- TAB 3: GENERATOR ----
  @Builder
  GeneratorTab() {
    Scroll() {
      Column({ space: 14 }) {
        // Header + Mode Segmented Switch
        Row() {
          Text(t('生成器')).fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.p().fgMain)
          Row({ space: 2 }) {
            Text(t('随机密码'))
              .fontSize(12)
              .fontWeight(this.genMode === 'random' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.genMode === 'random' ? this.p().segThumbText : this.p().fgMain)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(8)
              .backgroundColor(this.genMode === 'random' ? this.p().segThumb : Color.Transparent)
              .onClick(() => {
                if (this.genMode !== 'random') {
                  this.genMode = 'random';
                  this.regeneratePassword();
                }
              })
            Text(t('助记词'))
              .fontSize(12)
              .fontWeight(this.genMode === 'bip39' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.genMode === 'bip39' ? this.p().segThumbText : this.p().fgMain)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(8)
              .backgroundColor(this.genMode === 'bip39' ? this.p().segThumb : Color.Transparent)
              .onClick(() => {
                if (this.genMode !== 'bip39') {
                  this.genMode = 'bip39';
                  this.regeneratePassword();
                }
              })
          }
          .padding(3)
          .borderRadius(11)
          .backgroundColor(this.p().segTrack)
        }.width('100%').justifyContent(FlexAlign.SpaceBetween)

        // Colored Password Output Card
        Column({ space: 12 }) {
          Text() {
            ForEach(
              colorizePasswordSegments(this.generatedPwd),
              (seg: ColoredCharSegment) => {
                Span(seg.text).fontColor(seg.color).fontSize(16).fontFamily('monospace')
              },
              (seg: ColoredCharSegment, idx: number) => `${idx}_${seg.text}_${seg.color}`
            )
          }
          .width('100%')
          .constraintSize({ minHeight: 46 })
          .lineHeight(24)
          .wordBreak(WordBreak.BREAK_ALL)

          Row() {
            Text(this.genStrengthLabel())
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.genStrengthFg())
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(12)
              .backgroundColor(this.genStrengthBg())
              .maxLines(1)

            Row({ space: 8 }) {
              Button(t('换一个'))
                .height(30)
                .fontSize(12)
                .borderRadius(8)
                .backgroundColor('#1E293B')
                .fontColor('#FFFFFF')
                .onClick(() => {
                  this.regeneratePassword();
                })
              Button(t('复制'))
                .height(30)
                .fontSize(12)
                .borderRadius(8)
                .backgroundColor(this.p().brand)
                .fontColor('#FFFFFF')
                .onClick(() => {
                  if (this.generatedPwd.length === 0) {
                    return;
                  }
                  vaultStore.pushGenHistory(this.genMode, this.generatedPwd);
                  SecurityService.copySensitive(this.generatedPwd);
                  vaultStore.showToast(t('已复制密码'));
                })
            }
          }.width('100%').justifyContent(FlexAlign.SpaceBetween)
        }
        .width('100%')
        .padding(16)
        .borderRadius(16)
        .backgroundColor('#0F172A')

        // Controls Card (inset grouped)
        Column() {
          if (this.genMode === 'random') {
            Column({ space: 4 }) {
              Row() {
                Text(t('密码长度')).fontSize(14).fontColor(this.p().fgMain)
                Text(`${this.genLen}`)
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontFamily('monospace')
                  .fontColor(this.p().brand)
              }.width('100%').justifyContent(FlexAlign.SpaceBetween)

              Slider({ value: this.genLen, min: 8, max: 48, step: 1 })
                .selectedColor(this.p().brand)
                .onChange((v: number) => {
                  const next = Math.round(v);
                  if (next !== this.genLen) {
                    this.genLen = next;
                    this.regeneratePassword();
                  }
                })
            }.width('100%').padding(16)

            this.GenToggleRow(t('大写字母 (A-Z)'), () => this.genUpper, (on: boolean) => {
              if (!this.canChangeCharset(on)) {
                return;
              }
              this.genUpper = on;
              this.regeneratePassword();
            })
            this.GenToggleRow(t('小写字母 (a-z)'), () => this.genLower, (on: boolean) => {
              if (!this.canChangeCharset(on)) {
                return;
              }
              this.genLower = on;
              this.regeneratePassword();
            })
            this.GenToggleRow(t('数字 (0-9)'), () => this.genNum, (on: boolean) => {
              if (!this.canChangeCharset(on)) {
                return;
              }
              this.genNum = on;
              this.regeneratePassword();
            })
            this.GenToggleRow(t('特殊符号 (!@#$%)'), () => this.genSym, (on: boolean) => {
              if (!this.canChangeCharset(on)) {
                return;
              }
              this.genSym = on;
              this.regeneratePassword();
            })
            this.GenToggleRow(t('排除易混淆字符 (0/O, 1/l/I)'), () => this.genNoAmbiguous, (on: boolean) => {
              this.genNoAmbiguous = on;
              this.regeneratePassword();
            })
          } else {
            Column({ space: 4 }) {
              Row() {
                Text(t('助记词数量')).fontSize(14).fontColor(this.p().fgMain)
                Text(tf('{n} 词', '{n} words', { 'n': this.bipWords }))
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontFamily('monospace')
                  .fontColor(this.p().brand)
              }.width('100%').justifyContent(FlexAlign.SpaceBetween)

              Slider({ value: this.bipWords, min: 3, max: 10, step: 1 })
                .selectedColor(this.p().brand)
                .onChange((v: number) => {
                  const next = Math.round(v);
                  if (next !== this.bipWords) {
                    this.bipWords = next;
                    this.regeneratePassword();
                  }
                })
            }.width('100%').padding(16)

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            Column({ space: 8 }) {
              Text(t('分隔符')).fontSize(14).fontColor(this.p().fgMain).width('100%')
              Row({ space: 4 }) {
                ForEach(BIP_SEPS, (opt: LabelOption) => {
                  Text(t(opt.label))
                    .layoutWeight(1)
                    .textAlign(TextAlign.Center)
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .fontColor(this.bipSep === opt.key ? '#FFFFFF' : this.p().fgMain)
                    .padding({ top: 7, bottom: 7 })
                    .borderRadius(8)
                    .backgroundColor(this.bipSep === opt.key ? this.p().brand : Color.Transparent)
                    .onClick(() => {
                      if (this.bipSep !== opt.key) {
                        this.bipSep = opt.key;
                        this.regeneratePassword();
                      }
                    })
                })
              }
              .width('100%')
              .padding(4)
              .borderRadius(12)
              .backgroundColor(this.p().bgSub)
              .border({ width: 1, color: this.p().border })
            }.width('100%').padding(16)

            this.GenToggleRow(t('单词首字母大写'), () => this.bipCap, (on: boolean) => {
              this.bipCap = on;
              this.regeneratePassword();
            })
          }
        }
        .width('100%')
        .borderRadius(16)
        .backgroundColor(this.p().bgCard)
        .border({ width: 1, color: this.p().border })

        // Recent History (max 6, Clear hidden when empty)
        Column({ space: 6 }) {
          Row() {
            Text(t('最近生成'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
            if ((this.genMode === 'bip39' ? vaultStore.genBip39History : vaultStore.genRandomHistory).length > 0) {
              Text(t('清空'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().danger)
                .onClick(() => {
                  const targetMode = this.genMode;
                  this.requestConfirm({
                    title: t('清空最近生成记录？'),
                    message: t('清空后将无法找回此前生成的临时密码，请确认重要密码已保存至保险箱。'),
                    confirmLabel: t('确认清空'),
                    isDanger: true,
                    onConfirm: () => {
                      vaultStore.clearGenHistory(targetMode);
                    },
                  });
                })
            }
          }.width('100%').padding({ left: 4, right: 4 }).justifyContent(FlexAlign.SpaceBetween)

          Column() {
            if ((this.genMode === 'bip39' ? vaultStore.genBip39History : vaultStore.genRandomHistory).length === 0) {
              Text(t('暂无记录'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.45)
                .padding(16)
                .width('100%')
                .textAlign(TextAlign.Center)
            } else {
              ForEach(
                this.genMode === 'bip39' ? vaultStore.genBip39History : vaultStore.genRandomHistory,
                (pwd: string, idx: number) => {
                  if (idx > 0) {
                    Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
                  }
                  Row({ space: 10 }) {
                    Text(pwd)
                      .fontSize(12)
                      .fontFamily('monospace')
                      .fontColor(this.p().fgMain)
                      .maxLines(1)
                      .wordBreak(WordBreak.BREAK_ALL)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Text(t('复制'))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        SecurityService.copySensitive(pwd);
                        vaultStore.showToast(t('已复制密码'));
                      })
                  }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
                },
                (pwd: string) => `${this.genMode}:${pwd}`
              )
            }
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 1, color: this.p().border })
        }
      }
      .padding({ left: 16, right: 16, top: 16, bottom: vaultStore.navStyle === 'floating' ? 96 : 20 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
  }

  @Builder
  GenToggleRow(label: string, getOn: () => boolean, onToggle: (on: boolean) => void) {
    Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
    Row() {
      Text(label).fontSize(14).fontColor(this.p().fgMain).layoutWeight(1).padding({ right: 12 })
      this.ControlledSwitch(getOn, onToggle)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
  }

  @Builder
  ControlledSwitch(getIsOn: () => boolean, onToggle: (next: boolean) => void) {
    Stack() {
      Toggle({ type: ToggleType.Switch, isOn: getIsOn() })
        .selectedColor(this.p().brand)
        .hitTestBehavior(HitTestMode.None)
    }
    .onClick(() => {
      SecurityService.hapticClick();
      onToggle(!getIsOn());
    })
  }

  // ---- TAB 4: PREFERENCES ----
  @Builder
  PreferencesTab() {
    Scroll() {
      Column({ space: 16 }) {
        Text(t('首选项'))
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
          .width('100%')

        // Group 1: Security & Privacy
        Column({ space: 6 }) {
          Text(t('安全与隐私'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
            .opacity(0.55)
            .padding({ left: 8 })
            .width('100%')

          Column() {
            Row() {
              Text(t('修改主密码')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
              Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              this.showChangePwdSheet = true;
            })

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(t('应用锁')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                Text(
                  vaultStore.requireUnlock
                    ? t('开启后启动或切后台超时需验证身份')
                    : t('当前未开启，仅依赖手机锁屏保护')
                ).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              this.ControlledSwitch(() => vaultStore.requireUnlock, (on: boolean) => {
                if (on && !vaultStore.requireUnlock) {
                  vaultStore.requireUnlock = true;
                  vaultStore.recordUserActivity();
                  vaultStore.saveMeta();
                  if (!vaultStore.bioFaceOn && !vaultStore.bioFingerOn && !vaultStore.gestureOn) {
                    this.showAppLockGuideSheet = true;
                  }
                } else if (!on && vaultStore.requireUnlock) {
                  this.requestAppLockEnable('disable_lock');
                }
              })
            }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })

            if (vaultStore.requireUnlock) {
              Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(t('面容识别')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                  Text(t('设备支持时优先使用面容解锁')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                this.ControlledSwitch(() => vaultStore.bioFaceOn, (on: boolean) => {
                  if (on && !vaultStore.bioFaceOn) {
                    this.requestAppLockEnable('face');
                  } else if (!on && vaultStore.bioFaceOn) {
                    vaultStore.bioFaceOn = false;
                    vaultStore.saveMeta();
                    vaultStore.showToast(t('已关闭面容识别'));
                  }
                })
              }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })

              Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(t('指纹识别')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                  Text(t('面容不可用或失败时快速切换指纹')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                this.ControlledSwitch(() => vaultStore.bioFingerOn, (on: boolean) => {
                  if (on && !vaultStore.bioFingerOn) {
                    this.requestAppLockEnable('finger');
                  } else if (!on && vaultStore.bioFingerOn) {
                    vaultStore.bioFingerOn = false;
                    vaultStore.saveMeta();
                    vaultStore.showToast(t('已关闭指纹识别'));
                  }
                })
              }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })

              Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(t('手势密码')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                  Text(t('绘制九宫格图案，作为快捷或备用解锁方式')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                this.ControlledSwitch(() => vaultStore.gestureOn, (on: boolean) => {
                  if (on && !vaultStore.gestureOn) {
                    this.requestAppLockEnable('gesture');
                  } else if (!on && vaultStore.gestureOn) {
                    vaultStore.gestureOn = false;
                    vaultStore.gesturePattern = '';
                    vaultStore.saveMeta();
                    vaultStore.showToast(t('已关闭手势密码'));
                  }
                })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })

              if (vaultStore.gestureOn) {
                Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
                Row() {
                  Text(t('修改手势密码')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
                  Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
                }
                .width('100%')
                .height(48)
                .padding({ left: 16, right: 16 })
                .onClick(() => {
                  this.showGestureSetup = true;
                })
              }

              Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
              Row() {
                Text(t('自动锁定')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
                Row({ space: 4 }) {
                  Text(t(vaultStore.autoLock)).fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
                  Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
                }
              }
              .width('100%')
              .height(48)
              .padding({ left: 16, right: 16 })
              .onClick(() => {
                this.showAutoLockSheet = true;
              })
            }

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(t('防截屏与后台隐私保护')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                Text(t('禁止截屏录屏，切出应用时自动保护')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: vaultStore.privacyMask })
                .selectedColor(this.p().brand)
                .onChange((on: boolean) => {
                  vaultStore.privacyMask = on;
                  SecurityService.setPrivacyMode(on);
                  vaultStore.saveMeta();
                })
            }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 1, color: this.p().border })
        }

        // Group 2: Sync & Backup
        Column({ space: 6 }) {
          Text(t('同步与备份'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
            .opacity(0.55)
            .padding({ left: 8 })
            .width('100%')

          Column() {
            // WebDAV Row
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text(t('WebDAV 同步')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                if (vaultStore.webdavConfigured) {
                  Text(this.webdavOuterSubtitle())
                    .fontSize(11)
                    .fontColor(this.p().fgMain)
                    .opacity(0.55)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)

              Row({ space: 6 }) {
                if (vaultStore.webdavConfigured) {
                  Circle({ width: 7, height: 7 }).fill(this.p().success)
                  Text(t('已连接')).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.p().success)
                } else {
                  Text(t('未配置')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
                }
                Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 13, bottom: 13 })
            .onClick(() => {
              this.webdavOnboardingMode = false;
              this.showWebDavSheet = true;
            })

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            // Import Row
            Row() {
              Text(t('导入凭证')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
              Row({ space: 4 }) {
                Text('JSON / KDBX / CSV').fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
                Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
              }
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              this.showImportSheet = true;
            })

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            // Export Row
            Row() {
              Text(t('导出加密备份')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
              Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              this.showExportSheet = true;
            })
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 1, color: this.p().border })
        }

        // Group 3: General (NO language switcher!)
        Column({ space: 6 }) {
          Text(t('通用'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
            .opacity(0.55)
            .padding({ left: 8 })
            .width('100%')

          Column() {
            Row() {
              Text(t('外观模式')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
              Row({ space: 2 }) {
                Text(t('自动'))
                  .fontSize(12)
                  .fontWeight(vaultStore.themePreference === 'system' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(vaultStore.themePreference === 'system' ? this.p().segThumbText : this.p().fgMain)
                  .opacity(vaultStore.themePreference === 'system' ? 1 : 0.62)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(8)
                  .backgroundColor(vaultStore.themePreference === 'system' ? this.p().segThumb : Color.Transparent)
                  .shadow(
                    vaultStore.themePreference === 'system'
                      ? { radius: 4, color: vaultStore.theme === 'dark' ? '#33000000' : '#14000000', offsetY: 1 }
                      : { radius: 0, color: Color.Transparent }
                  )
                  .onClick(() => {
                    vaultStore.setThemePreference('system');
                  })
                Text(t('浅色'))
                  .fontSize(12)
                  .fontWeight(vaultStore.themePreference === 'light' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(vaultStore.themePreference === 'light' ? this.p().segThumbText : this.p().fgMain)
                  .opacity(vaultStore.themePreference === 'light' ? 1 : 0.62)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(8)
                  .backgroundColor(vaultStore.themePreference === 'light' ? this.p().segThumb : Color.Transparent)
                  .shadow(
                    vaultStore.themePreference === 'light'
                      ? { radius: 4, color: vaultStore.theme === 'dark' ? '#33000000' : '#14000000', offsetY: 1 }
                      : { radius: 0, color: Color.Transparent }
                  )
                  .onClick(() => {
                    vaultStore.setThemePreference('light');
                  })
                Text(t('深色'))
                  .fontSize(12)
                  .fontWeight(vaultStore.themePreference === 'dark' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(vaultStore.themePreference === 'dark' ? this.p().segThumbText : this.p().fgMain)
                  .opacity(vaultStore.themePreference === 'dark' ? 1 : 0.62)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(8)
                  .backgroundColor(vaultStore.themePreference === 'dark' ? this.p().segThumb : Color.Transparent)
                  .shadow(
                    vaultStore.themePreference === 'dark'
                      ? { radius: 4, color: vaultStore.theme === 'dark' ? '#33000000' : '#14000000', offsetY: 1 }
                      : { radius: 0, color: Color.Transparent }
                  )
                  .onClick(() => {
                    vaultStore.setThemePreference('dark');
                  })
              }
              .padding(3)
              .borderRadius(10)
              .backgroundColor(this.p().segTrack)
            }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            Row() {
              Text(t('导航栏样式')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
              Row({ space: 2 }) {
                Text(t('经典'))
                  .fontSize(12)
                  .fontWeight(vaultStore.navStyle === 'classic' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(vaultStore.navStyle === 'classic' ? this.p().segThumbText : this.p().fgMain)
                  .opacity(vaultStore.navStyle === 'classic' ? 1 : 0.62)
                  .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                  .borderRadius(8)
                  .backgroundColor(vaultStore.navStyle === 'classic' ? this.p().segThumb : Color.Transparent)
                  .shadow(
                    vaultStore.navStyle === 'classic'
                      ? { radius: 4, color: vaultStore.theme === 'dark' ? '#33000000' : '#14000000', offsetY: 1 }
                      : { radius: 0, color: Color.Transparent }
                  )
                  .onClick(() => {
                    vaultStore.navStyle = 'classic';
                    vaultStore.saveMeta();
                  })
                Text(t('悬浮'))
                  .fontSize(12)
                  .fontWeight(vaultStore.navStyle === 'floating' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(vaultStore.navStyle === 'floating' ? this.p().segThumbText : this.p().fgMain)
                  .opacity(vaultStore.navStyle === 'floating' ? 1 : 0.62)
                  .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                  .borderRadius(8)
                  .backgroundColor(vaultStore.navStyle === 'floating' ? this.p().segThumb : Color.Transparent)
                  .shadow(
                    vaultStore.navStyle === 'floating'
                      ? { radius: 4, color: vaultStore.theme === 'dark' ? '#33000000' : '#14000000', offsetY: 1 }
                      : { radius: 0, color: Color.Transparent }
                  )
                  .onClick(() => {
                    vaultStore.navStyle = 'floating';
                    vaultStore.saveMeta();
                  })
              }
              .padding(3)
              .borderRadius(10)
              .backgroundColor(this.p().segTrack)
            }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            Row() {
              Text(t('关于锁匣')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).layoutWeight(1)
              Row({ space: 6 }) {
                if (vaultStore.latestReleaseVersion.length > 0) {
                  Text('NEW')
                    .fontSize(8)
                    .lineHeight(10)
                    .letterSpacing(0.3)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(vaultStore.theme === 'dark' ? '#FCA5A5' : '#DC2626')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(6)
                    .backgroundColor(vaultStore.theme === 'dark' ? '#2EEF4444' : '#FEE2E2')
                }
                Text(`v${SecurityService.getAppVersion()}`).fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
                Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
              }
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              this.showAboutSheet = true;
            })
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 1, color: this.p().border })
        }
      }
      .padding({ left: 16, right: 16, top: 16, bottom: vaultStore.navStyle === 'floating' ? 96 : 20 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
  }
}
