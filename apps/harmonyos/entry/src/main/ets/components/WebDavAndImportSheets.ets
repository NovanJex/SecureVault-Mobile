import { common } from '@kit.AbilityKit';
import { t, tf } from '../i18n/AppI18n';
import {
  BatchTotpImportResult,
  ConfirmDialogRequest,
  evaluatePasswordStrength,
  ExternalLinkRequest,
  ImportSourceKey,
  ImportStep,
  ImportStrategy,
  MergeConflict,
  ParsedOtpUri,
  StandaloneTotp,
  VaultItem,
  WebDavPreset,
  WebDavPresetKey
} from '../models/VaultModels';
import { SecurityService } from '../services/SecurityService';
import { normalizeWebDavUrlPreview, vaultStore } from '../state/VaultStore';
import { GesturePad } from './GesturePad';
import { DESKTOP_WEBSITE_URL, getPalette, sheetScrollMaxHeight, ThemePalette } from './UiTheme';

const WEBDAV_PRESETS: WebDavPreset[] = [
  {
    key: 'generic',
    label: '通用 WebDAV',
    placeholder: 'https://your-server.com/dav/SecureVault/',
    tip: '适用 Alist / InfiniCLOUD 等任意标准 HTTPS WebDAV 服务',
  },
  {
    key: 'nextcloud',
    label: 'Nextcloud',
    placeholder: 'https://cloud.example.com/remote.php/dav/files/username/SecureVault/',
    tip: '路径位于「文件 → 设置」，需在「安全」中创建应用密码',
  },
  {
    key: 'nas',
    label: 'NAS',
    placeholder: 'https://nas.example.com:5006/SecureVault/',
    tip: '适用群晖 / 飞牛 / 威联通等，需开启 HTTPS WebDAV 端口',
  },
  {
    key: 'jianguoyun',
    label: '坚果云',
    placeholder: 'https://dav.jianguoyun.com/dav/SecureVault/',
    tip: '需在网页版「安全选项 → 第三方应用」生成专用密码',
  },
];

@ComponentV2
export struct WebDavSheet {
  @Param isOnboardingRestore: boolean = false;
  @Param onClose: () => void = () => {};
  @Param onRequestConfirm: (req: ConfirmDialogRequest) => void = () => {};
  @Param onOpenExternalLink: (req: ExternalLinkRequest) => void = () => {};

  @Local preset: WebDavPresetKey = 'generic';
  @Local guideOpen: boolean = false;
  @Local wdUrl: string = '';
  @Local wdUser: string = '';
  @Local wdPass: string = '';
  @Local showPass: boolean = false;
  @Local testing: boolean = false;

  aboutToAppear(): void {
    this.wdUrl = vaultStore.webdavUrl;
    this.wdUser = vaultStore.webdavUser;
    this.wdPass = '';
  }

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private currentPreset(): WebDavPreset {
    for (let i = 0; i < WEBDAV_PRESETS.length; i++) {
      if (WEBDAV_PRESETS[i].key === this.preset) {
        return WEBDAV_PRESETS[i];
      }
    }
    return WEBDAV_PRESETS[0];
  }

  private isUntouchedPresetUrl(url: string): boolean {
    const trimmed = url.trim();
    if (trimmed.length === 0) {
      return true;
    }
    for (let i = 0; i < WEBDAV_PRESETS.length; i++) {
      if (trimmed === WEBDAV_PRESETS[i].placeholder) {
        return true;
      }
    }
    return false;
  }

  private selectPreset(pr: WebDavPreset): void {
    this.preset = pr.key;
    if (this.isUntouchedPresetUrl(this.wdUrl)) {
      this.wdUrl = pr.key === 'jianguoyun' ? pr.placeholder : '';
    }
  }

  private hasUnsavedChanges(): boolean {
    if (!vaultStore.webdavConfigured) {
      return false;
    }
    if (this.wdPass.length > 0) {
      return true;
    }
    const norm = normalizeWebDavUrlPreview(this.wdUrl);
    return norm !== vaultStore.webdavUrl || this.wdUser.trim() !== vaultStore.webdavUser;
  }

  build() {
    Column() {
      // Header
      Stack({ alignContent: Alignment.Center }) {
        Text(this.isOnboardingRestore ? t('从 WebDAV 云端恢复') : t('WebDAV 同步'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 60, right: 60 })

        Row() {
          Text(t('关闭'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
            .opacity(0.6)
            .onClick(() => {
              this.onClose();
            })
          Row() {
            if (vaultStore.webdavConfigured) {
              Circle({ width: 8, height: 8 }).fill(this.p().success)
            }
          }.width(36).justifyContent(FlexAlign.End)
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(44)
      .padding({ left: 16, right: 16 })
      .border({ width: { bottom: 0.5 }, color: this.p().divider })

      Scroll() {
        Column({ space: 14 }) {
          // Collapsible Universal Guide
          Column() {
            Row({ space: 8 }) {
              Stack() {
                Circle({ width: 20, height: 20 }).fill(this.p().brandSoft)
                Text('?').fontSize(11).fontWeight(FontWeight.Bold).fontColor(this.p().brand)
              }
              Text(t('不知道怎么填？查看通用图文指引'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().fgMain)
                .layoutWeight(1)
              Text(this.guideOpen ? '▲' : '▼')
                .fontSize(10)
                .fontColor(this.p().fgMain)
                .opacity(0.5)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .onClick(() => {
              this.guideOpen = !this.guideOpen;
            })

            if (this.guideOpen) {
              Divider().strokeWidth(0.5).color(this.p().divider)
              Column({ space: 10 }) {
                // Native schematic card
                Column({ space: 8 }) {
                  Row({ space: 6 }) {
                    Column({ space: 2 }) {
                      Text(t('锁匣本机加密')).fontSize(11).fontWeight(FontWeight.Bold).fontColor(this.p().fgMain)
                      Text(t('仅你掌握主密码')).fontSize(10).fontColor(this.p().brand)
                    }
                    .layoutWeight(1)
                    .padding(8)
                    .borderRadius(10)
                    .backgroundColor(this.p().brandSoft)

                    Column({ space: 2 }) {
                      Text('vault.enc')
                        .fontSize(9)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#FFFFFF')
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(8)
                        .backgroundColor(this.p().brand)
                      Text('───▶').fontSize(10).fontColor(this.p().brand)
                    }

                    Column({ space: 2 }) {
                      Text(t('你的网盘 / NAS')).fontSize(11).fontWeight(FontWeight.Bold).fontColor(this.p().fgMain)
                      Text(t('仅存加密文件')).fontSize(10).fontColor(this.p().success)
                    }
                    .layoutWeight(1)
                    .padding(8)
                    .borderRadius(10)
                    .backgroundColor(this.p().successSoft)
                  }.width('100%')

                  Column({ space: 4 }) {
                    Text(t('在任意网盘 / NAS 后台「WebDAV 设置」页找到这 3 项：'))
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.p().fgMain)
                      .opacity(0.6)
                    Text(t('1. 服务器地址：https://.../dav/文件夹/'))
                      .fontSize(10)
                      .fontColor(this.p().brand)
                    Text(t('2. 账号 + 3. 应用专用密码（非网盘登录密码）'))
                      .fontSize(10)
                      .fontColor(this.p().fgMain)
                      .opacity(0.8)
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding(8)
                  .borderRadius(10)
                  .backgroundColor(this.p().bgCard)
                }
                .width('100%')
                .padding(10)
                .borderRadius(12)
                .backgroundColor(this.p().bgSub)
                .border({ width: 1, color: this.p().border })

                // 3-step text
                Column({ space: 6 }) {
                  Text(t('第 1 步 · 开启 WebDAV 并复制地址：在你的网盘或 NAS 后台开启 WebDAV（需 https://），直接填目录即可，程序会自动补全 /vault.enc。'))
                    .fontSize(11).lineHeight(17).fontColor(this.p().fgMain).opacity(0.8)
                  Text(t('第 2 步 · 生成应用专用密码：大多数网盘禁止直接用登录密码连接 WebDAV，请在网盘「安全设置 / 第三方应用」中新建一个授权密码。'))
                    .fontSize(11).lineHeight(17).fontColor(this.p().fgMain).opacity(0.8)
                  Text(t('第 3 步 · 多端保持一致：手机端与电脑端填写相同服务器地址并使用相同主密码，即可随时双向同步。'))
                    .fontSize(11).lineHeight(17).fontColor(this.p().fgMain).opacity(0.8)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.padding(14)
            }
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 1, color: this.p().border })

          // Provider Presets
          Column({ space: 6 }) {
            Text(t('常用服务参考格式（可选）'))
              .fontSize(11)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
              .padding({ left: 4 })
              .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(WEBDAV_PRESETS, (pr: WebDavPreset) => {
                Text(t(pr.label))
                  .fontSize(11)
                  .fontWeight(this.preset === pr.key ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.preset === pr.key ? this.p().brand : this.p().fgMain)
                  .opacity(this.preset === pr.key ? 1 : 0.75)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(8)
                  .backgroundColor(this.preset === pr.key ? this.p().brandSoft : this.p().bgCard)
                  .border({
                    width: 1,
                    color: this.preset === pr.key ? this.p().brand : this.p().border,
                  })
                  .onClick(() => {
                    this.selectPreset(pr);
                  })
              })
            }.width('100%')

            Text(t(this.currentPreset().tip))
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
              .padding({ left: 4, right: 4 })
              .width('100%')
          }

          // Server URL
          Column({ space: 6 }) {
            Text(t('服务器地址 *')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
            Row() {
              TextInput({ placeholder: this.currentPreset().placeholder, text: this.wdUrl })
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height('100%')
                .onChange((v: string) => {
                  this.wdUrl = v;
                })
            }.width('100%').height(46).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })

            if (normalizeWebDavUrlPreview(this.wdUrl).length > 0) {
              Text(
                tf('实际同步文件：{url}', 'Sync target: {url}', {
                  'url': normalizeWebDavUrlPreview(this.wdUrl),
                })
              )
                .fontSize(10)
                .fontColor(this.p().brand)
                .padding({ left: 4, right: 4 })
                .width('100%')
            }
          }

          // Username
          Column({ space: 6 }) {
            Text(t('账号 *')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
            Row() {
              TextInput({ placeholder: t('输入网盘 / NAS 用户名或邮箱'), text: this.wdUser })
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height('100%')
                .onChange((v: string) => {
                  this.wdUser = v;
                })
            }.width('100%').height(46).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })
          }

          // Password with eye
          Column({ space: 6 }) {
            Text(t('应用专用密码 / 授权码 *')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
            Row({ space: 6 }) {
              TextInput({
                placeholder:
                  vaultStore.webdavConfigured && !this.isOnboardingRestore
                    ? t('留空则沿用已保存的授权密码')
                    : t('输入 WebDAV 专用密码'),
                text: this.wdPass,
              })
                .type(this.showPass ? InputType.Normal : InputType.Password)
                .showPasswordIcon(false)
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .layoutWeight(1)
                .height('100%')
                .onChange((v: string) => {
                  this.wdPass = v;
                })
              SymbolGlyph(this.showPass ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                .fontSize(17)
                .fontColor([this.p().fgMain])
                .opacity(0.5)
                .padding({ left: 6, right: 4 })
                .onClick(() => {
                  this.showPass = !this.showPass;
                })
            }.width('100%').height(46).padding({ left: 14, right: 12 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })
          }

          if (!this.isOnboardingRestore) {
            // Auto-Sync Toggle
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(t('自动同步')).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                Text(t('启动或修改凭证后自动与云端保持一致'))
                  .fontSize(11)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: vaultStore.webdavAutoSync })
                .selectedColor(this.p().brand)
                .onChange((on: boolean) => {
                  vaultStore.setWebDavAutoSync(on);
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })

            if (vaultStore.webdavConfigured) {
              Row() {
                Row({ space: 4 }) {
                  Text(t('同步状态：')).fontSize(11).fontColor(this.p().fgMain).opacity(0.7)
                  Text(t('已连接')).fontSize(11).fontWeight(FontWeight.Bold).fontColor(this.p().success)
                }
                Text(
                  vaultStore.webdavLastSync.length > 0
                    ? tf('上次同步：{t}', 'Last synced: {t}', { 't': vaultStore.webdavLastSync })
                    : t('尚未同步')
                )
                  .fontSize(11)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .borderRadius(12)
              .backgroundColor(this.p().bgSub)
              .border({ width: 1, color: this.p().border })
              .justifyContent(FlexAlign.SpaceBetween)
            }
          }

          // Action buttons
          Row({ space: 10 }) {
            Button(this.testing ? t('测试中...') : t('测试连接'), { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(44)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(this.p().bgCard)
              .fontColor(this.p().fgMain)
              .border({ width: 1, color: this.p().border, radius: 14 })
              .borderRadius(14)
              .opacity(this.testing || vaultStore.webdavSyncing ? 0.55 : 1)
              .enabled(!this.testing && !vaultStore.webdavSyncing)
              .onClick(async () => {
                this.testing = true;
                await vaultStore.testWebDavConnection(this.wdUrl, this.wdUser, this.wdPass);
                this.testing = false;
              })

            Button(this.isOnboardingRestore ? t('下载并恢复') : t('保存配置'), { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(44)
              .borderRadius(14)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(this.p().brand)
              .fontColor('#FFFFFF')
              .opacity(this.testing || vaultStore.webdavSyncing ? 0.55 : 1)
              .enabled(!this.testing && !vaultStore.webdavSyncing)
              .onClick(async () => {
                if (this.isOnboardingRestore) {
                  const ok = await vaultStore.restoreFromWebDavOnboarding(
                    this.wdUrl,
                    this.wdUser,
                    this.wdPass
                  );
                  if (ok) {
                    vaultStore.showRemotePwdPrompt = false;
                    this.onClose();
                    setTimeout(() => {
                      vaultStore.showRemotePwdPrompt = true;
                    }, 280);
                  }
                } else {
                  if (vaultStore.saveWebDavSettings(this.wdUrl, this.wdUser, this.wdPass)) {
                    this.wdPass = '';
                  }
                }
              })
          }.width('100%')

          if (!this.isOnboardingRestore) {
            Row({ space: 10 }) {
              Button(vaultStore.webdavSyncing ? t('同步中...') : t('立即同步'), { type: ButtonType.Normal })
                .layoutWeight(1)
                .height(44)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .backgroundColor(vaultStore.webdavConfigured ? this.p().brandSoft : this.p().bgCard)
                .fontColor(vaultStore.webdavConfigured ? this.p().brand : this.p().fgSub)
                .border(
                  vaultStore.webdavConfigured
                    ? { width: 0, radius: 14 }
                    : { width: 1, color: this.p().border, radius: 14 }
                )
                .borderRadius(14)
                .opacity(this.testing || vaultStore.webdavSyncing ? 0.55 : 1)
                .enabled(!this.testing && !vaultStore.webdavSyncing)
                .onClick(async () => {
                  if (this.hasUnsavedChanges()) {
                    vaultStore.showToast(t('配置有修改，请先保存配置'), true);
                    return;
                  }
                  await vaultStore.syncWebDav(true);
                  if (vaultStore.showRemotePwdPrompt || vaultStore.showWebDavConflict) {
                    const needRemotePwd = vaultStore.showRemotePwdPrompt;
                    const needConflict = vaultStore.showWebDavConflict;
                    vaultStore.showRemotePwdPrompt = false;
                    vaultStore.showWebDavConflict = false;
                    this.onClose();
                    setTimeout(() => {
                      if (needRemotePwd) {
                        vaultStore.showRemotePwdPrompt = true;
                      } else if (needConflict) {
                        vaultStore.showWebDavConflict = true;
                      }
                    }, 280);
                  }
                })

              if (vaultStore.webdavConfigured) {
                Button(t('断开同步'), { type: ButtonType.Normal })
                  .height(44)
                  .padding({ left: 18, right: 18 })
                  .borderRadius(14)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .backgroundColor(this.p().dangerSoft)
                  .fontColor(this.p().danger)
                  .opacity(this.testing || vaultStore.webdavSyncing ? 0.55 : 1)
                  .enabled(!this.testing && !vaultStore.webdavSyncing)
                  .onClick(() => {
                    this.onRequestConfirm({
                      title: t('断开 WebDAV 同步？'),
                      message: t('将清除本机保存的服务器地址与密码，不会删除你本机或云端已有的备份数据。'),
                      confirmLabel: t('确认断开'),
                      isDanger: true,
                      onConfirm: () => {
                        vaultStore.disconnectWebDav();
                        this.wdUrl = '';
                        this.wdUser = '';
                        this.wdPass = '';
                      },
                    });
                  })
              }
            }.width('100%')

            // 底部单行配套桌面端轻提示条
            Row({ space: 10 }) {
              Text(t('电脑端同步 · Win / macOS / Linux / 鸿蒙'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.68)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Button(t('获取桌面端'), { type: ButtonType.Normal })
                .height(30)
                .padding({ left: 10, right: 10 })
                .borderRadius(8)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().brand)
                .backgroundColor(this.p().bgCard)
                .border({ width: 1, color: this.p().border })
                .onClick(() => {
                  this.onOpenExternalLink({
                    title: t('桌面端官网'),
                    url: t(DESKTOP_WEBSITE_URL),
                  });
                })
            }
            .width('100%')
            .padding({ left: 12, right: 10, top: 8, bottom: 8 })
            .margin({ top: 4 })
            .borderRadius(12)
            .backgroundColor(this.p().bgSub)
            .border({ width: 1, color: this.p().border })
          }
        }
        .padding({ left: 16, right: 16, top: 16, bottom: 16 })
      }
      .width('100%')
      .constraintSize({ maxHeight: sheetScrollMaxHeight() })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }
}

@ComponentV2
export struct ImportFlowSheet {
  @Param onClose: () => void = () => {};
  @Param onRequestConfirm: (req: ConfirmDialogRequest) => void = () => {};

  @Local step: ImportStep = 'pick';
  @Local source: ImportSourceKey = 'suoxia';
  @Local strategy: ImportStrategy = 'skip';
  @Local pickedFileName: string = '';
  @Local pickedTempPath: string = '';
  @Local keyfileName: string = '';
  @Local keyfileTempPath: string = '';
  @Local badge: string = '';
  @Local decryptPwd: string = '';
  @Local showDecryptPwd: boolean = false;
  @Local onboardingPwd1: string = '';
  @Local onboardingPwd2: string = '';
  @Local showObPwd1: boolean = false;
  @Local showObPwd2: boolean = false;
  @Local busy: boolean = false;
  @Local parsedItems: VaultItem[] = [];
  @Local parsedTotps: StandaloneTotp[] = [];
  private pickingGuard: boolean = false;
  @Local parsedFoldersCount: number = 0;
  @Local parsedTotpCount: number = 0;

  aboutToDisappear(): void {
    this.cleanupTempFile();
  }

  private cleanupTempFile(): void {
    if (this.pickedTempPath.length > 0) {
      SecurityService.deleteTempFile(this.pickedTempPath);
      this.pickedTempPath = '';
    }
    if (this.keyfileTempPath.length > 0) {
      SecurityService.deleteTempFile(this.keyfileTempPath);
      this.keyfileTempPath = '';
      this.keyfileName = '';
    }
  }

  private async pickKeyfile(): Promise<void> {
    if (this.pickingGuard || this.busy) {
      return;
    }
    this.pickingGuard = true;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const tempPath = vaultStore.getTempPath(`keyfile_tmp_${Date.now()}`);
      const picked = await SecurityService.pickFileToTempPath(ctx, tempPath, []);
      if (!picked) {
        return;
      }
      if (this.keyfileTempPath.length > 0) {
        SecurityService.deleteTempFile(this.keyfileTempPath);
      }
      this.keyfileName = picked.fileName;
      this.keyfileTempPath = picked.tempPath;
    } catch (_) {
      vaultStore.showToast(t('无法读取所选密钥文件'), true);
    } finally {
      this.pickingGuard = false;
    }
  }

  private clearKeyfile(): void {
    if (this.keyfileTempPath.length > 0) {
      SecurityService.deleteTempFile(this.keyfileTempPath);
      this.keyfileTempPath = '';
    }
    this.keyfileName = '';
  }

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private needsOnboardingMasterPwd(): boolean {
    return !vaultStore.hasVault && this.decryptPwd.length < 8;
  }

  private obStrengthText(): string {
    if (this.onboardingPwd1.length === 0) {
      return '';
    }
    const s = evaluatePasswordStrength(this.onboardingPwd1);
    if (s === 'strong') {
      return t('强度：高');
    }
    if (s === 'medium') {
      return t('强度：中等');
    }
    return t('强度：偏弱');
  }

  private obStrengthColor(): string {
    const s = evaluatePasswordStrength(this.onboardingPwd1);
    if (s === 'strong') {
      return this.p().success;
    }
    if (s === 'medium') {
      return this.p().warn;
    }
    return this.p().danger;
  }

  private obMatchText(): string {
    if (this.onboardingPwd2.length === 0) {
      return '';
    }
    return this.onboardingPwd1 === this.onboardingPwd2 ? t('✓ 一致') : t('两次输入不一致');
  }

  private obMatchColor(): string {
    return this.onboardingPwd1 === this.onboardingPwd2 ? this.p().success : this.p().danger;
  }

  private async pickSource(src: ImportSourceKey): Promise<void> {
    if (this.pickingGuard || this.busy) {
      return;
    }
    this.pickingGuard = true;
    this.source = src;
    this.strategy = 'skip';
    this.decryptPwd = '';
    this.onboardingPwd1 = '';
    this.onboardingPwd2 = '';
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      let suffixes: string[] = ['.json'];
      if (src === 'kdbx') {
        suffixes = ['.kdbx'];
      } else if (src === 'browser') {
        suffixes = ['.csv', '.json'];
      }
      const tempPath = vaultStore.getTempPath(`import_tmp_${Date.now()}`);
      const picked = await SecurityService.pickFileToTempPath(ctx, tempPath, suffixes);
      if (!picked) {
        return;
      }
      this.cleanupTempFile();
      this.pickedFileName = picked.fileName;
      this.pickedTempPath = picked.tempPath;
      this.busy = true;
      const res = await vaultStore.parseImportFile(src, picked.tempPath, '');
      this.badge = res.badge;
      if (res.needsPassword) {
        this.step = 'decrypt';
      } else {
        this.cleanupTempFile();
        const totps = res.standaloneTotps ?? [];
        if (res.items.length === 0 && totps.length === 0) {
          vaultStore.showToast(t('未在文件中识别到有效凭证'), true);
          return;
        }
        this.parsedItems = res.items;
        this.parsedTotps = totps;
        this.parsedFoldersCount = res.folders.length;
        this.parsedTotpCount = res.totpCount;
        this.step = 'preview';
      }
    } catch (_) {
      this.cleanupTempFile();
      vaultStore.showToast(t('文件解析失败，请确认文件格式正确'), true);
    } finally {
      this.pickingGuard = false;
      this.busy = false;
    }
  }

  private async runDecrypt(): Promise<void> {
    const hasKeyfile = this.source === 'kdbx' && this.keyfileTempPath.length > 0;
    if (this.decryptPwd.trim().length === 0 && !hasKeyfile) {
      vaultStore.showToast(t('请输入备份文件解密密码'), true);
      return;
    }
    this.busy = true;
    try {
      const res = await vaultStore.parseImportFile(
        this.source,
        this.pickedTempPath,
        this.decryptPwd,
        hasKeyfile ? this.keyfileTempPath : undefined
      );
      const totps = res.standaloneTotps ?? [];
      if (res.items.length === 0 && totps.length === 0) {
        vaultStore.showToast(t('未在文件中识别到有效凭证'), true);
        return;
      }
      this.cleanupTempFile();
      this.badge = res.badge;
      this.parsedItems = res.items;
      this.parsedTotps = totps;
      this.parsedFoldersCount = res.folders.length;
      this.parsedTotpCount = res.totpCount;
      this.step = 'preview';
      vaultStore.showToast(t('备份文件解密成功'));
    } catch (_) {
      vaultStore.showToast(t('解密失败，请检查文件密码'), true);
    } finally {
      this.busy = false;
    }
  }

  private dedupKey(item: VaultItem): string {
    const sub = (item.username && item.username.length > 0)
      ? item.username
      : (item.cardNumber && item.cardNumber.length > 0 ? item.cardNumber : '');
    return `${item.title}|${sub}`;
  }

  private isDuplicate(item: VaultItem): boolean {
    const key = this.dedupKey(item);
    for (let i = 0; i < vaultStore.items.length; i++) {
      const cur = vaultStore.items[i];
      if (!cur.deletedAt && this.dedupKey(cur) === key) {
        return true;
      }
    }
    return false;
  }

  private newTotpCount(): number {
    if (this.parsedTotps.length === 0) {
      return 0;
    }
    const existing: Set<string> = new Set<string>(
      vaultStore.standaloneTotps.map((tp: StandaloneTotp) => tp.secret.trim().toUpperCase())
    );
    let c = 0;
    for (let i = 0; i < this.parsedTotps.length; i++) {
      const sec = this.parsedTotps[i].secret.trim().toUpperCase();
      if (sec.length > 0 && !existing.has(sec)) {
        existing.add(sec);
        c += 1;
      }
    }
    return c;
  }

  private isNoOpSkip(): boolean {
    return this.strategy === 'skip' && this.finalImportCount() === 0 && this.newTotpCount() === 0;
  }

  private dupCount(): number {
    let c = 0;
    for (let i = 0; i < this.parsedItems.length; i++) {
      if (this.isDuplicate(this.parsedItems[i])) {
        c += 1;
      }
    }
    return c;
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

  private finalImportCount(): number {
    if (this.strategy === 'skip') {
      return this.parsedItems.length - this.dupCount();
    }
    return this.parsedItems.length;
  }

  private async executeConfirmedImport(strategy: ImportStrategy, masterPwd: string): Promise<void> {
    this.busy = true;
    try {
      const added = await vaultStore.executeImport(this.parsedItems, strategy, masterPwd, this.parsedTotps);
      if (added >= 0) {
        this.cleanupTempFile();
        this.onClose();
      }
    } finally {
      this.busy = false;
    }
  }

  private confirmAndImport(): void {
    if (this.busy) {
      return;
    }
    if (this.isNoOpSkip()) {
      vaultStore.showToast(t('所有条目均已存在，无需重复导入'), true);
      return;
    }
    const needPwd = this.needsOnboardingMasterPwd();
    if (needPwd) {
      if (this.onboardingPwd1.length < 8) {
        vaultStore.showToast(t('主密码至少 8 位'), true);
        return;
      }
      if (this.onboardingPwd1 !== this.onboardingPwd2) {
        vaultStore.showToast(t('两次密码输入不一致'), true);
        return;
      }
    }
    const effectivePwd = needPwd ? this.onboardingPwd1 : this.decryptPwd;
    if (this.strategy === 'overwrite') {
      this.onRequestConfirm({
        title: t('确认覆盖当前保险箱？'),
        message: tf(
          '当前保险箱中所有现有凭证将被清空，并替换为导入文件中的 {n} 条凭证，此操作无法撤销。',
          'All existing credentials will be cleared and replaced with {n} imported credentials. This cannot be undone.',
          { 'n': this.parsedItems.length }
        ),
        confirmLabel: t('确认覆盖'),
        isDanger: true,
        onConfirm: () => {
          this.executeConfirmedImport('overwrite', effectivePwd);
        },
      });
      return;
    }
    this.executeConfirmedImport(this.strategy, effectivePwd);
  }

  @Builder
  StrategyRow(
    key: ImportStrategy,
    title: string,
    tag: string,
    desc: string,
    isDanger: boolean
  ) {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(title)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(isDanger ? this.p().danger : this.p().fgMain)
          if (tag.length > 0) {
            Text(tag)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(isDanger ? this.p().danger : this.p().brand)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(6)
              .backgroundColor(isDanger ? this.p().dangerSoft : this.p().brandSoft)
          }
        }
        Text(desc)
          .fontSize(11)
          .fontColor(this.p().fgMain)
          .opacity(0.55)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)

      Stack() {
        Circle({ width: 18, height: 18 })
          .fill(Color.Transparent)
          .stroke(
            this.strategy === key
              ? (isDanger ? this.p().danger : this.p().brand)
              : this.p().fgSub
          )
          .strokeWidth(2)
        if (this.strategy === key) {
          Circle({ width: 8, height: 8 })
            .fill(isDanger ? this.p().danger : this.p().brand)
        }
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .stateStyles({
      normal: { .backgroundColor(Color.Transparent) },
      pressed: { .backgroundColor(this.p().bgSub) },
    })
    .onClick(() => {
      this.strategy = key;
    })
  }

  build() {
    Column() {
      // Header
      Stack({ alignContent: Alignment.Center }) {
        Text(
          this.step === 'pick'
            ? t('导入凭证')
            : (this.step === 'decrypt' ? t('解密备份文件') : t('导入预览'))
        )
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 60, right: 60 })

        Row() {
          if (this.step === 'pick') {
            Text(t('关闭'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
              .onClick(() => {
                this.onClose();
              })
          } else {
            Row() {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(16)
                .fontColor([this.p().fgMain])
                .opacity(0.8)
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.p().bgSub)
            .border({ width: 0.8, color: this.p().border })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.cleanupTempFile();
              this.step = 'pick';
            })
          }
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(44)
      .padding({ left: 16, right: 16 })
      .border({ width: { bottom: 0.5 }, color: this.p().divider })

      if (this.step === 'pick') {
        Scroll() {
          Column({ space: 12 }) {
            Text(t('请选择要导入的文件格式'))
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
              .padding({ left: 4 })
              .width('100%')

            Column() {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(t('锁匣加密备份 (.json)')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                  Text(t('从电脑端或另一台手机导出的加密备份')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
              }
              .width('100%').padding(16)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor(this.p().bgSub) },
              })
              .onClick(() => {
                this.pickSource('suoxia');
              })

              Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(t('KeePass 数据库 (.kdbx)')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                  Text(t('支持密码 / 密钥文件、文件夹与 2FA 动态密钥')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
              }
              .width('100%').padding(16)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor(this.p().bgSub) },
              })
              .onClick(() => {
                this.pickSource('kdbx');
              })

              Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(t('浏览器 / 第三方密码 (.csv / .json)')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                  Text(t('自动识别 Chrome、Edge、Safari、Firefox、1Password、LastPass、Bitwarden 等')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
              }
              .width('100%').padding(16)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor(this.p().bgSub) },
              })
              .onClick(() => {
                this.pickSource('browser');
              })
            }
            .width('100%')
            .borderRadius(16)
            .clip(true)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })

            Text(t('所有文件解析与解密均在设备本地离线完成，不会上传至任何服务器。'))
              .fontSize(11)
              .lineHeight(17)
              .fontColor(this.p().fgMain)
              .opacity(0.55)
              .padding({ left: 4, right: 4 })
              .width('100%')
          }
          .padding({ left: 16, right: 16, top: 16, bottom: 16 })
        }
        .width('100%')
        .constraintSize({ maxHeight: sheetScrollMaxHeight() })
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
      } else if (this.step === 'decrypt') {
        Scroll() {
          Column({ space: 14 }) {
            Column({ space: 6 }) {
              Text(this.badge)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().brand)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .borderRadius(6)
                .backgroundColor(this.p().brandSoft)
              Text(this.pickedFileName)
                .fontSize(11)
                .fontColor(this.p().fgMain)
                .opacity(0.75)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
              Text(t('该文件受密码保护，请输入备份对应的解密密码。'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.55)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(16)
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })

            Column({ space: 6 }) {
              Text(this.source === 'kdbx' ? t('数据库密码（若仅用密钥文件可留空）') : t('文件解密密码 *')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
              Row({ space: 6 }) {
                TextInput({ placeholder: t('输入备份文件密码'), text: this.decryptPwd })
                  .type(this.showDecryptPwd ? InputType.Normal : InputType.Password)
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
                    this.decryptPwd = v;
                  })
                  .onSubmit(() => {
                    if (!this.busy) {
                      this.runDecrypt();
                    }
                  })
                SymbolGlyph(this.showDecryptPwd ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                  .fontSize(17)
                  .fontColor([this.p().fgMain])
                  .opacity(0.5)
                  .padding({ left: 6, right: 4 })
                  .onClick(() => {
                    this.showDecryptPwd = !this.showDecryptPwd;
                  })
              }.width('100%').height(46).padding({ left: 14, right: 12 }).borderRadius(12)
                .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })
            }

            if (this.source === 'kdbx') {
              Column({ space: 6 }) {
                Text(t('密钥文件（可选）')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text(this.keyfileName.length > 0 ? this.keyfileName : t('选择密钥文件 (.keyx / .key)'))
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.keyfileName.length > 0 ? this.p().fgMain : this.p().brand)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.keyfileName.length > 0 ? t('已附加密钥文件') : t('未配置密钥文件可直接留空'))
                      .fontSize(11)
                      .fontColor(this.keyfileName.length > 0 ? this.p().success : this.p().fgMain)
                      .opacity(this.keyfileName.length > 0 ? 1 : 0.5)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.keyfileName.length > 0) {
                    Text(t('清除'))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.p().fgMain)
                      .opacity(0.6)
                      .padding({ left: 8, right: 4, top: 4, bottom: 4 })
                      .onClick(() => {
                        this.clearKeyfile();
                      })
                  } else {
                    Text('›').fontSize(18).fontColor(this.p().fgMain).opacity(0.4)
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .borderRadius(14)
                .backgroundColor(this.p().bgCard)
                .border({ width: 1, color: this.p().border })
                .onClick(() => {
                  this.pickKeyfile();
                })
              }
              .width('100%')
            }

            Button(this.busy ? t('处理中...') : t('解密并解析文件'))
              .width('100%')
              .height(46)
              .borderRadius(16)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(this.p().brand)
              .fontColor('#FFFFFF')
              .enabled(!this.busy)
              .onClick(() => {
                this.runDecrypt();
              })
          }
          .padding({ left: 16, right: 16, top: 16, bottom: 16 })
        }
        .width('100%')
        .constraintSize({ maxHeight: sheetScrollMaxHeight() })
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
      } else {
        // Step 3: Preview + 3 Strategies
        Scroll() {
          Column({ space: 14 }) {
            // Summary Card
            Column({ space: 10 }) {
              Column({ space: 4 }) {
                Text(this.badge)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().brand)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(6)
                  .backgroundColor(this.p().brandSoft)
                Text(this.pickedFileName)
                  .fontSize(11)
                  .fontColor(this.p().fgMain)
                  .opacity(0.75)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }.width('100%').alignItems(HorizontalAlign.Start)

              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(`${this.parsedItems.length}`).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.p().fgMain)
                  Text(t('识别条数')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).padding(10).borderRadius(12).backgroundColor(this.p().bgSub)
                  .border({ width: 1, color: this.p().border })

                Column({ space: 2 }) {
                  Text(`${this.parsedItems.length - this.dupCount()}`).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.p().success)
                  Text(t('新增条目')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).padding(10).borderRadius(12).backgroundColor(this.p().bgSub)
                  .border({ width: 1, color: this.p().border })

                Column({ space: 2 }) {
                  Text(`${this.dupCount()}`).fontSize(16).fontWeight(FontWeight.Bold)
                    .fontColor(this.dupCount() > 0 ? this.p().warn : this.p().fgSub)
                  Text(t('重复条目')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }.layoutWeight(1).padding(10).borderRadius(12).backgroundColor(this.p().bgSub)
                  .border({ width: 1, color: this.p().border })
              }.width('100%')
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })

            // Preview Items (up to 15)
            Column() {
              Text(
                tf('内容预览（共 {n} 条 · {f} 个文件夹）', 'Preview ({n} items · {f} folders)', {
                  'n': this.parsedItems.length,
                  'f': this.parsedFoldersCount,
                })
              )
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().fgMain)
                .opacity(0.55)
                .width('100%')
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })

              ForEach(this.parsedItems.slice(0, 15), (r: VaultItem) => {
                Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
                Row({ space: 8 }) {
                  Column({ space: 2 }) {
                    Text(r.title).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(r.username || r.cardNumber || r.identityEmail || t('加密备忘'))
                      .fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)

                  Text(this.isDuplicate(r) ? t('重复') : t('新增'))
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isDuplicate(r) ? this.p().warn : this.p().success)
                    .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                    .borderRadius(6)
                    .backgroundColor(this.isDuplicate(r) ? this.p().warnSoft : this.p().successSoft)
                }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })
              }, (r: VaultItem) => r.id)

              if (this.parsedItems.length > 15) {
                Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16, right: 16 })
                Text(
                  tf('仅预览前 15 条，其余 {n} 条将一并导入', 'Showing first 15 of {n} remaining items', {
                    'n': this.parsedItems.length - 15,
                  })
                )
                  .fontSize(11)
                  .fontColor(this.p().fgMain)
                  .opacity(0.5)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 10, bottom: 10 })
              }
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })

            // 3 Strategies (only when importing into an existing non-empty vault)
            if (vaultStore.hasVault && this.activeVaultCount() > 0) {
              Column({ space: 6 }) {
                Text(t('选择导入方式'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
                  .padding({ left: 4 })
                  .width('100%')

                Column() {
                  this.StrategyRow(
                    'skip',
                    t('合并并跳过重复项'),
                    t('推荐'),
                    tf(
                      '仅新增 {newN} 条不重复凭证，自动跳过 {dupN} 条重复项',
                      'Add {newN} unique items, skip {dupN} duplicates',
                      { 'newN': this.parsedItems.length - this.dupCount(), 'dupN': this.dupCount() }
                    ),
                    false
                  )
                  Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
                  this.StrategyRow(
                    'merge',
                    t('全部合并（保留重复项）'),
                    '',
                    tf(
                      '将全部 {n} 条凭证追加至当前保险箱',
                      'Append all {n} credentials to current vault',
                      { 'n': this.parsedItems.length }
                    ),
                    false
                  )
                  Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
                  this.StrategyRow(
                    'overwrite',
                    t('完全覆盖当前保险箱'),
                    t('谨慎'),
                    tf(
                      '清空现有 {cur} 条凭证，并以导入文件完整替换',
                      'Clear {cur} existing credentials and replace with file',
                      { 'cur': this.activeVaultCount() }
                    ),
                    true
                  )
                }
                .width('100%')
                .borderRadius(16)
                .clip(true)
                .backgroundColor(this.p().bgCard)
                .border({ width: 1, color: this.p().border })
              }
            }
            // Onboarding Master Password setup when importing into a brand-new vault without >=8-char file password
            if (this.needsOnboardingMasterPwd()) {
              Column({ space: 12 }) {
                Column({ space: 3 }) {
                  Text(t('设置本机主密码'))
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.p().fgMain)
                  Text(t('首次导入需要设置本机主密码以加密保存凭证'))
                    .fontSize(12)
                    .fontColor(this.p().fgMain)
                    .opacity(0.6)
                }.width('100%').alignItems(HorizontalAlign.Start)

                Column({ space: 6 }) {
                  Row() {
                    Text(t('主密码（至少 8 位）'))
                      .fontSize(12)
                      .fontColor(this.p().fgMain)
                      .opacity(0.6)
                    Text(this.obStrengthText())
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.obStrengthColor())
                  }
                  .width('100%')
                  .padding({ left: 2, right: 2 })
                  .justifyContent(FlexAlign.SpaceBetween)

                  Row({ space: 6 }) {
                    TextInput({ placeholder: t('输入高强度主密码'), text: this.onboardingPwd1 })
                      .type(this.showObPwd1 ? InputType.Normal : InputType.Password)
                      .showPasswordIcon(false)
                      .fontSize(14)
                      .fontColor(this.p().fgMain)
                      .placeholderColor(this.p().placeholder)
                      .placeholderFont({ size: 14 })
                      .padding({ left: 0, right: 0 })
                      .backgroundColor(Color.Transparent)
                      .layoutWeight(1)
                      .height('100%')
                      .onChange((v: string) => {
                        this.onboardingPwd1 = v;
                      })
                    SymbolGlyph(this.showObPwd1 ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                      .fontSize(17)
                      .fontColor([this.p().fgMain])
                      .opacity(0.5)
                      .padding({ left: 6, right: 4 })
                      .onClick(() => {
                        this.showObPwd1 = !this.showObPwd1;
                      })
                  }
                  .width('100%')
                  .height(46)
                  .padding({ left: 14, right: 12 })
                  .borderRadius(12)
                  .backgroundColor(this.p().bgSub)
                  .border({ width: 1, color: this.p().border })
                }

                Column({ space: 6 }) {
                  Row() {
                    Text(t('确认主密码'))
                      .fontSize(12)
                      .fontColor(this.p().fgMain)
                      .opacity(0.6)
                    Text(this.obMatchText())
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.obMatchColor())
                  }
                  .width('100%')
                  .padding({ left: 2, right: 2 })
                  .justifyContent(FlexAlign.SpaceBetween)

                  Row({ space: 6 }) {
                    TextInput({ placeholder: t('再次输入以确认'), text: this.onboardingPwd2 })
                      .type(this.showObPwd2 ? InputType.Normal : InputType.Password)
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
                        this.onboardingPwd2 = v;
                      })
                      .onSubmit(() => {
                        if (!this.busy) {
                          this.confirmAndImport();
                        }
                      })
                    SymbolGlyph(this.showObPwd2 ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                      .fontSize(17)
                      .fontColor([this.p().fgMain])
                      .opacity(0.5)
                      .padding({ left: 6, right: 4 })
                      .onClick(() => {
                        this.showObPwd2 = !this.showObPwd2;
                      })
                  }
                  .width('100%')
                  .height(46)
                  .padding({ left: 14, right: 12 })
                  .borderRadius(12)
                  .backgroundColor(this.p().bgSub)
                  .border({
                    width: 1,
                    color:
                      this.onboardingPwd2.length > 0 && this.onboardingPwd1 !== this.onboardingPwd2
                        ? this.p().danger
                        : this.p().border,
                  })
                }
              }
              .width('100%')
              .padding(14)
              .borderRadius(16)
              .backgroundColor(this.p().bgCard)
              .border({ width: 1, color: this.p().border })
            }
          }
          .padding(16)
        }
        .width('100%')
        .constraintSize({ maxHeight: sheetScrollMaxHeight(144) })
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)

        // Sticky Footer CTA
        Column() {
          Button(
            this.busy
              ? t('处理中...')
              : (this.strategy === 'overwrite'
                ? tf('覆盖并导入（{n} 条）', 'Overwrite & Import ({n})', { 'n': this.finalImportCount() })
                : tf('确认导入（{n} 条）', 'Confirm Import ({n})', { 'n': this.finalImportCount() }))
          )
            .width('100%')
            .height(46)
            .borderRadius(16)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.strategy === 'overwrite' ? this.p().danger : this.p().brand)
            .fontColor('#FFFFFF')
            .opacity(this.busy || this.isNoOpSkip() ? 0.5 : 1)
            .enabled(!this.busy)
            .onClick(() => {
              this.confirmAndImport();
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 16 })
        .border({ width: { top: 0.5 }, color: this.p().divider })
      }
    }
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }
}

@ComponentV2
export struct ChangeMasterPwdSheet {
  @Param onClose: () => void = () => {};
  @Local curPwd: string = '';
  @Local newPwd: string = '';
  @Local confirmPwd: string = '';
  @Local showCur: boolean = false;
  @Local showNew: boolean = false;
  @Local showConfirm: boolean = false;
  @Local submitting: boolean = false;

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private sameAsCurrent(): boolean {
    return this.curPwd.length > 0 && this.newPwd.length > 0 && this.newPwd === this.curPwd;
  }

  private newPwdTooShort(): boolean {
    return this.newPwd.length > 0 && this.newPwd.length < 8;
  }

  private newPwdInvalid(): boolean {
    return this.sameAsCurrent() || this.newPwdTooShort();
  }

  private canSubmit(): boolean {
    return (
      !this.submitting &&
      this.curPwd.length > 0 &&
      this.newPwd.length >= 8 &&
      !this.sameAsCurrent() &&
      this.confirmPwd === this.newPwd
    );
  }

  private strengthText(): string {
    if (this.newPwd.length === 0) {
      return '';
    }
    if (this.sameAsCurrent()) {
      return t('不能与当前主密码相同');
    }
    if (this.newPwdTooShort()) {
      return t('至少 8 位');
    }
    const s = evaluatePasswordStrength(this.newPwd);
    if (s === 'strong') {
      return t('强度：高');
    }
    if (s === 'medium') {
      return t('强度：中等');
    }
    return t('强度：偏弱');
  }

  private strengthColor(): string {
    if (this.newPwdInvalid()) {
      return this.p().danger;
    }
    const s = evaluatePasswordStrength(this.newPwd);
    if (s === 'strong') {
      return this.p().success;
    }
    if (s === 'medium') {
      return this.p().warn;
    }
    return this.p().danger;
  }

  private matchText(): string {
    if (this.confirmPwd.length === 0) {
      return '';
    }
    if (this.newPwd !== this.confirmPwd) {
      return t('两次输入不一致');
    }
    if (this.newPwdInvalid()) {
      return '';
    }
    return t('✓ 一致');
  }

  private matchColor(): string {
    return this.newPwd === this.confirmPwd && !this.newPwdInvalid() ? this.p().success : this.p().danger;
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Text(t('修改主密码'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 60, right: 60 })

        Row() {
          Text(t('取消'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
            .opacity(0.6)
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(44)
      .padding({ left: 16, right: 16 })
      .border({ width: { bottom: 0.5 }, color: this.p().divider })

      Scroll() {
        Column({ space: 12 }) {
          Column({ space: 6 }) {
            Text(t('当前主密码')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
            Row({ space: 6 }) {
              TextInput({ placeholder: t('输入当前主密码'), text: this.curPwd })
                .type(this.showCur ? InputType.Normal : InputType.Password)
                .showPasswordIcon(false)
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .layoutWeight(1)
                .height('100%')
                .onChange((v: string) => {
                  this.curPwd = v;
                })
              SymbolGlyph(this.showCur ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                .fontSize(17).fontColor([this.p().fgMain]).opacity(0.5).padding({ left: 6, right: 4 })
                .onClick(() => {
                  this.showCur = !this.showCur;
                })
            }.width('100%').height(46).padding({ left: 14, right: 12 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })
          }

          Column({ space: 6 }) {
            Row() {
              Text(t('新主密码')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
              Text(this.strengthText())
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.strengthColor())
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
            .justifyContent(FlexAlign.SpaceBetween)
            Row({ space: 6 }) {
              TextInput({ placeholder: t('至少 8 位'), text: this.newPwd })
                .type(this.showNew ? InputType.Normal : InputType.Password)
                .showPasswordIcon(false)
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .layoutWeight(1)
                .height('100%')
                .onChange((v: string) => {
                  this.newPwd = v;
                })
              SymbolGlyph(this.showNew ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                .fontSize(17).fontColor([this.p().fgMain]).opacity(0.5).padding({ left: 6, right: 4 })
                .onClick(() => {
                  this.showNew = !this.showNew;
                })
            }.width('100%').height(46).padding({ left: 14, right: 12 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({
                width: 1,
                color: this.newPwdInvalid() ? this.p().danger : this.p().border,
              })
          }

          Column({ space: 6 }) {
            Row() {
              Text(t('确认新主密码')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
              Text(this.matchText())
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.matchColor())
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
            .justifyContent(FlexAlign.SpaceBetween)
            Row({ space: 6 }) {
              TextInput({ placeholder: t('再次输入新主密码'), text: this.confirmPwd })
                .type(this.showConfirm ? InputType.Normal : InputType.Password)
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
                  this.confirmPwd = v;
                })
                .onSubmit(() => {
                  void this.submitChangePwd();
                })
              SymbolGlyph(this.showConfirm ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                .fontSize(17).fontColor([this.p().fgMain]).opacity(0.5).padding({ left: 6, right: 4 })
                .onClick(() => {
                  this.showConfirm = !this.showConfirm;
                })
            }.width('100%').height(46).padding({ left: 14, right: 12 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({
                width: 1,
                color:
                  this.confirmPwd.length > 0 && this.newPwd !== this.confirmPwd
                    ? this.p().danger
                    : this.p().border,
              })
          }

          Text(t('修改后将使用新密码重新加密本地数据；同步到云端后，其他设备需使用新主密码解锁。'))
            .fontSize(11)
            .lineHeight(17)
            .fontColor(this.p().fgMain)
            .opacity(0.5)
            .padding({ left: 4, right: 4 })
            .width('100%')

          Button(this.submitting ? t('处理中...') : t('确认修改'))
            .width('100%')
            .height(46)
            .borderRadius(16)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .opacity(this.canSubmit() ? 1 : 0.45)
            .margin({ top: 4 })
            .enabled(this.canSubmit())
            .onClick(() => {
              void this.submitChangePwd();
            })
        }
        .padding({ left: 16, right: 16, top: 16, bottom: 16 })
      }
      .width('100%')
      .constraintSize({ maxHeight: sheetScrollMaxHeight() })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }

  private async submitChangePwd(): Promise<void> {
    if (this.submitting) {
      return;
    }
    if (this.curPwd.length === 0) {
      vaultStore.showToast(t('请输入当前主密码'), true);
      return;
    }
    if (this.newPwd.length < 8) {
      vaultStore.showToast(t('主密码至少 8 位'), true);
      return;
    }
    if (this.newPwd === this.curPwd) {
      vaultStore.showToast(t('新主密码不能与当前主密码相同'), true);
      return;
    }
    if (this.newPwd !== this.confirmPwd) {
      vaultStore.showToast(t('两次密码输入不一致'), true);
      return;
    }
    this.submitting = true;
    try {
      const ok = await vaultStore.changeMasterPassword(this.curPwd, this.newPwd);
      if (ok) {
        this.onClose();
      }
    } finally {
      this.submitting = false;
    }
  }
}

@ComponentV2
export struct VerifyPwdSheet {
  @Param onCancel: () => void = () => {};
  @Param onVerified: () => void = () => {};
  @Param allowGestureVerify: boolean = false;
  @Param isDisableLock: boolean = false;
  @Local pwd: string = '';
  @Local showPwd: boolean = false;
  @Local verifying: boolean = false;
  @Local useGesture: boolean = false;

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  aboutToAppear(): void {
    this.useGesture =
      this.allowGestureVerify && vaultStore.gestureOn && vaultStore.gesturePattern.length >= 4;
  }

  build() {
    Column({ space: 14 }) {
      Text(this.useGesture ? t('验证手势密码') : t('验证主密码'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.p().fgMain)
      Text(
        this.useGesture
          ? t('绘制当前手势图案以确认身份')
          : (this.isDisableLock ? t('关闭应用锁前需先验证身份') : t('请先验证当前身份以继续'))
      )
        .fontSize(12)
        .fontColor(this.p().fgMain)
        .opacity(0.6)
        .textAlign(TextAlign.Center)

      if (this.useGesture) {
        GesturePad({
          onPatternComplete: (pat: string) => {
            if (vaultStore.verifyGesturePattern(pat)) {
              this.onVerified();
            } else {
              vaultStore.showToast(t('手势图案错误'), true);
            }
          },
        })

        Row({ space: 16 }) {
          Text(t('取消'))
            .fontSize(13)
            .fontColor(this.p().fgSub)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .onClick(() => {
              this.onCancel();
            })
          Text(t('改用主密码验证'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().brand)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .onClick(() => {
              this.useGesture = false;
            })
        }
      } else {
        Row({ space: 6 }) {
          TextInput({ placeholder: t('输入当前主密码'), text: this.pwd })
            .type(this.showPwd ? InputType.Normal : InputType.Password)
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
              this.pwd = v;
            })
            .onSubmit(() => {
              void this.submitVerifyPwd();
            })
          SymbolGlyph(this.showPwd ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
            .fontSize(17)
            .fontColor([this.p().fgMain])
            .opacity(0.5)
            .padding({ left: 6, right: 4 })
            .onClick(() => {
              this.showPwd = !this.showPwd;
            })
        }
        .width('100%')
        .height(46)
        .padding({ left: 14, right: 12 })
        .borderRadius(12)
        .backgroundColor(this.p().bgCard)
        .border({ width: 1, color: this.p().border })

        Row({ space: 10 }) {
          Button(t('取消'))
            .layoutWeight(1)
            .height(42)
            .borderRadius(12)
            .fontSize(13)
            .backgroundColor(this.p().bgSub)
            .fontColor(this.p().fgMain)
            .border({ width: 1, color: this.p().border })
            .onClick(() => {
              this.onCancel();
            })
          Button(this.verifying ? t('处理中...') : (this.isDisableLock ? t('确认关闭') : t('确认验证')))
            .layoutWeight(1)
            .height(42)
            .borderRadius(12)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .enabled(!this.verifying)
            .onClick(() => {
              void this.submitVerifyPwd();
            })
        }.width('100%')
      }
    }
    .padding({ left: 20, right: 20, top: 20, bottom: 16 })
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }

  private async submitVerifyPwd(): Promise<void> {
    if (this.verifying) {
      return;
    }
    if (this.pwd.length === 0) {
      vaultStore.showToast(t('请输入当前主密码'), true);
      return;
    }
    this.verifying = true;
    try {
      const ok = await vaultStore.verifyMasterPassword(this.pwd);
      if (!ok) {
        vaultStore.showToast(t('主密码不正确'), true);
        return;
      }
      this.pwd = '';
      this.onVerified();
    } finally {
      this.verifying = false;
    }
  }
}

@ComponentV2
export struct WebDavConflictSheet {
  @Local choices: Record<string, string> = {};
  @Local revision: number = 0;

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  aboutToAppear(): void {
    const init: Record<string, string> = {};
    const list = vaultStore.pendingMergeConflicts;
    for (let i = 0; i < list.length; i++) {
      init[list[i].id] = 'local';
    }
    this.choices = init;
  }

  private setChoice(id: string, side: string): void {
    const next: Record<string, string> = {};
    const keys = Object.keys(this.choices);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.choices[keys[i]];
    }
    next[id] = side;
    this.choices = next;
    this.revision += 1;
  }

  private setAll(side: string): void {
    const next: Record<string, string> = {};
    const list = vaultStore.pendingMergeConflicts;
    for (let i = 0; i < list.length; i++) {
      next[list[i].id] = side;
    }
    this.choices = next;
    this.revision += 1;
  }

  private getChoice(id: string): string {
    return this.choices[id] ?? 'local';
  }

  private itemTitle(c: MergeConflict): string {
    const lt = c.local && typeof c.local['title'] === 'string' ? (c.local['title'] as string) : '';
    const rt = c.remote && typeof c.remote['title'] === 'string' ? (c.remote['title'] as string) : '';
    const title = lt.length > 0 ? lt : rt;
    return title.length > 0 ? title : t('未命名条目');
  }

  private fieldPreview(obj: Record<string, Object> | null, field: string): string {
    if (!obj) {
      return t('（空）');
    }
    const raw = obj[field];
    if (raw === undefined || raw === null) {
      return t('（空）');
    }
    if (typeof raw === 'string') {
      if (raw.length === 0) {
        return t('（空）');
      }
      if (field === 'password' || field === 'cardCvv' || field === 'otpSecret') {
        return '••••••••';
      }
      return raw.length > 36 ? `${raw.slice(0, 36)}…` : raw;
    }
    return String(raw);
  }

  build() {
    Column({ space: 12 }) {
      Text(t('发现同步冲突'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.p().fgMain)

      Text(t('被覆盖的密码会自动保存到历史密码中'))
        .fontSize(11.5)
        .fontColor(this.p().fgMain)
        .opacity(0.62)
        .textAlign(TextAlign.Center)

      Row({ space: 8 }) {
        Button(t('全部保留本机'))
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.p().brand)
          .backgroundColor(this.p().brandSoft)
          .borderRadius(10)
          .onClick(() => {
            this.setAll('local');
          })
        Button(t('全部使用云端'))
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.p().fgMain)
          .backgroundColor(this.p().bgCard)
          .border({ width: 0.8, color: this.p().border })
          .borderRadius(10)
          .onClick(() => {
            this.setAll('remote');
          })
      }
      .width('100%')

      Scroll() {
        Column({ space: 10 }) {
          ForEach(
            vaultStore.pendingMergeConflicts,
            (c: MergeConflict) => {
              Column({ space: 8 }) {
                Row() {
                  Text(this.itemTitle(c))
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.p().fgMain)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(c.kind === 'both_modified' ? t('双端修改') : t('删除冲突'))
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(c.kind === 'both_modified' ? '#D97706' : '#EF4444')
                    .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                    .borderRadius(8)
                    .backgroundColor(c.kind === 'both_modified' ? '#FEF3C7' : '#FEE2E2')
                }
                .width('100%')

                if (c.kind === 'local_deleted_remote_modified') {
                  Text(`${t('本机')}: ${t('本机已删除')}  ·  ${t('云端')}: ${this.itemTitle(c)}`)
                    .fontSize(11.5)
                    .fontColor(this.p().fgMain)
                    .opacity(0.65)
                    .width('100%')
                } else if (c.kind === 'remote_deleted_local_modified') {
                  Text(`${t('本机')}: ${this.itemTitle(c)}  ·  ${t('云端')}: ${t('云端已删除')}`)
                    .fontSize(11.5)
                    .fontColor(this.p().fgMain)
                    .opacity(0.65)
                    .width('100%')
                }

                if (c.changedFields.length > 0) {
                  Column({ space: 4 }) {
                    ForEach(
                      c.changedFields.slice(0, 4),
                      (field: string) => {
                        Text(`${field} · ${t('本机')}: ${this.fieldPreview(c.local, field)} / ${t('云端')}: ${this.fieldPreview(c.remote, field)}`)
                          .fontSize(11)
                          .fontColor(this.p().fgMain)
                          .opacity(0.75)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      },
                      (field: string) => `${c.id}_${field}`
                    )
                  }
                  .width('100%')
                  .padding(8)
                  .borderRadius(8)
                  .backgroundColor(this.p().bgSub)
                }

                Row({ space: 8 }) {
                  Button(t('保留本机'))
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.getChoice(c.id) === 'local' ? Color.White : this.p().fgMain)
                    .backgroundColor(this.getChoice(c.id) === 'local' ? this.p().brand : this.p().bgSub)
                    .borderRadius(10)
                    .onClick(() => {
                      this.setChoice(c.id, 'local');
                    })
                  Button(t('使用云端'))
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.getChoice(c.id) === 'remote' ? Color.White : this.p().fgMain)
                    .backgroundColor(this.getChoice(c.id) === 'remote' ? this.p().brand : this.p().bgSub)
                    .borderRadius(10)
                    .onClick(() => {
                      this.setChoice(c.id, 'remote');
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(12)
              .borderRadius(14)
              .backgroundColor(this.p().bgCard)
              .border({ width: 0.8, color: this.p().border })
            },
            (c: MergeConflict) => `${c.id}_${this.revision}`
          )
        }
        .width('100%')
      }
      .constraintSize({ maxHeight: 340 })
      .width('100%')

      Button(t('确认合并并同步'))
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .backgroundColor(this.p().brand)
        .borderRadius(12)
        .enabled(!vaultStore.webdavSyncing)
        .onClick(() => {
          const finalMap: Record<string, string> = {};
          const list = vaultStore.pendingMergeConflicts;
          for (let i = 0; i < list.length; i++) {
            const id = list[i].id;
            finalMap[id] = this.choices[id] ?? 'local';
          }
          vaultStore.applyPendingMergeResolutions(finalMap).catch(() => {});
        })

      Row() {
        Text(t('取消'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.p().fgMain)
          .opacity(0.75)
      }
      .width('100%')
      .height(44)
      .borderRadius(12)
      .backgroundColor(this.p().bgCard)
      .border({ width: 0.8, color: this.p().border })
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        vaultStore.cancelPendingMerge();
      })
    }
    .padding({ left: 16, right: 16, top: 16, bottom: 20 })
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }
}

@ComponentV2
export struct TotpAddOptionsSheet {
  @Param onScan: () => void = () => {};
  @Param onManual: () => void = () => {};
  @Param onImportFile: () => void = () => {};
  @Param onClose: () => void = () => {};

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  build() {
    Column({ space: 12 }) {
      Text(t('添加 2FA 验证器'))
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.p().fgMain)

      Column() {
        Column({ space: 2 }) {
          Text(t('扫码添加')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
          Text(t('支持单条二维码与 Google 批量迁移码')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        .onClick(() => {
          this.onScan();
        })

        Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16, right: 16 })

        Column({ space: 2 }) {
          Text(t('手动输入密钥')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain)
          Text('Base32 / otpauth:// / steam://').fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        .onClick(() => {
          this.onManual();
        })

        Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16, right: 16 })

        Column({ space: 2 }) {
          Text(t('从文件批量导入')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().brand)
          Text(t('Aegis / 2FAS / Ente Auth (.json / .2fas / .txt)')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 14, bottom: 14 })
        .onClick(() => {
          this.onImportFile();
        })
      }
      .width('100%')
      .borderRadius(16)
      .clip(true)
      .backgroundColor(this.p().bgCard)
      .border({ width: 0.8, color: this.p().border })

      Row() {
        Text(t('取消')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.p().fgMain).opacity(0.7)
      }
      .width('100%')
      .height(44)
      .borderRadius(14)
      .backgroundColor(this.p().bgCard)
      .border({ width: 0.8, color: this.p().border })
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.onClose();
      })
    }
    .padding({ left: 16, right: 16, top: 16, bottom: 20 })
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }
}

@ComponentV2
export struct BatchTotpImportSheet {
  @Param batch: BatchTotpImportResult | null = null;
  @Param onClose: () => void = () => {};

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private sourceLabel(src: string): string {
    if (src === 'google_migration') {
      return t('Google Authenticator 迁移码');
    }
    if (src === 'aegis') {
      return t('Aegis 导出文件');
    }
    if (src === '2fas') {
      return t('2FAS 导出文件');
    }
    if (src === 'json') {
      return t('JSON 令牌文件');
    }
    return t('2FA 文本列表');
  }

  private isDuplicate(secret: string): boolean {
    const existing = vaultStore.existingTotpDedupKeys();
    return existing.has(vaultStore.totpDedupKey(secret));
  }

  private countNew(tokens: ParsedOtpUri[]): number {
    const existing = vaultStore.existingTotpDedupKeys();
    let count = 0;
    for (let i = 0; i < tokens.length; i++) {
      if (!existing.has(vaultStore.totpDedupKey(tokens[i].secret))) {
        count += 1;
      }
    }
    return count;
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Text(t('批量导入 2FA 令牌'))
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
        Row() {
          Text(t('取消'))
            .fontSize(14)
            .fontColor(this.p().fgMain)
            .opacity(0.6)
            .onClick(() => {
              this.onClose();
            })
          Blank()
        }
        .width('100%')
      }
      .width('100%')
      .height(48)
      .padding({ left: 16, right: 16 })

      Divider().strokeWidth(0.5).color(this.p().divider)

      if (this.batch) {
        Scroll() {
          Column({ space: 14 }) {
            Column({ space: 10 }) {
              Row() {
                Text(this.sourceLabel(this.batch.source))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().brand)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(6)
                  .backgroundColor(this.p().brandSoft)
                Blank()
                Text(tf('共 {count} 项', '{count} total', { 'count': this.batch.tokens.length }))
                  .fontSize(11)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
              }
              .width('100%')

              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text(String(this.countNew(this.batch.tokens)))
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.p().success)
                  Text(t('将新增导入')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }
                .layoutWeight(1)
                .padding({ top: 8, bottom: 8 })
                .borderRadius(12)
                .backgroundColor(this.p().bgSub)

                Column({ space: 2 }) {
                  Text(String(this.batch.tokens.length - this.countNew(this.batch.tokens)))
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.p().fgMain)
                    .opacity(0.55)
                  Text(t('重复已跳过')).fontSize(11).fontColor(this.p().fgMain).opacity(0.55)
                }
                .layoutWeight(1)
                .padding({ top: 8, bottom: 8 })
                .borderRadius(12)
                .backgroundColor(this.p().bgSub)
              }
              .width('100%')

              if (this.batch.skippedHotp > 0) {
                Text(tf(
                  '已自动跳过 {count} 个不支持的计数器型（HOTP）令牌。',
                  'Skipped {count} unsupported counter-based (HOTP) tokens.',
                  { 'count': this.batch.skippedHotp }
                ))
                  .fontSize(11)
                  .fontColor(this.p().warn)
                  .width('100%')
              }
            }
            .width('100%')
            .padding(14)
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })

            Column() {
              ForEach(this.batch.tokens, (tk: ParsedOtpUri, idx: number) => {
                if (idx > 0) {
                  Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 14 })
                }
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text(tk.issuer.length > 0 ? tk.issuer : t('两步验证'))
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.p().fgMain)
                      .opacity(this.isDuplicate(tk.secret) ? 0.45 : 1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (tk.account.length > 0) {
                      Text(tk.account)
                        .fontSize(11)
                        .fontColor(this.p().fgMain)
                        .opacity(this.isDuplicate(tk.secret) ? 0.35 : 0.55)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(this.isDuplicate(tk.secret) ? t('已存在') : t('新增'))
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isDuplicate(tk.secret) ? this.p().fgMain : this.p().success)
                    .opacity(this.isDuplicate(tk.secret) ? 0.45 : 1)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(8)
                    .backgroundColor(this.isDuplicate(tk.secret) ? this.p().bgSub : '#1A059669')
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              }, (tk: ParsedOtpUri, idx: number) => `${idx}_${tk.secret}`)
            }
            .width('100%')
            .borderRadius(16)
            .clip(true)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })

            Button(
              this.countNew(this.batch.tokens) > 0
                ? tf('确认导入 {count} 个令牌', 'Import {count} Tokens', { 'count': this.countNew(this.batch.tokens) })
                : t('所有令牌均已存在')
            )
              .width('100%')
              .height(46)
              .borderRadius(16)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .backgroundColor(this.countNew(this.batch.tokens) > 0 ? this.p().brand : this.p().bgSub)
              .fontColor(this.countNew(this.batch.tokens) > 0 ? '#FFFFFF' : this.p().fgMain)
              .enabled(this.countNew(this.batch.tokens) > 0)
              .onClick(() => {
                if (this.batch) {
                  vaultStore.addStandaloneTotpsBatch(this.batch.tokens);
                }
                this.onClose();
              })
          }
          .padding({ left: 16, right: 16, top: 16, bottom: 20 })
        }
        .width('100%')
        .constraintSize({ maxHeight: sheetScrollMaxHeight() })
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }
}
