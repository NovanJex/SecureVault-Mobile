import { t } from '../i18n/AppI18n';
import { evaluatePasswordStrength } from '../models/VaultModels';
import { SecurityService } from '../services/SecurityService';
import { vaultStore } from '../state/VaultStore';
import { GesturePad } from './GesturePad';
import { getPalette, sheetScrollMaxHeight, ThemePalette } from './UiTheme';

@ComponentV2
export struct OnboardingView {
  @Param onCreateVault: () => void = () => {};
  @Param onRestoreBackup: () => void = () => {};
  @Local pulseOn: boolean = false;

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  @Builder
  FeatureCard(iconRes: Resource, tintBg: string, tintFg: string, title: string, desc: string) {
    Row({ space: 14 }) {
      Stack() {
        Circle({ width: 40, height: 40 }).fill(tintBg)
        SymbolGlyph(iconRes)
          .fontSize(19)
          .fontColor([tintFg])
      }
      Column({ space: 3 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.p().fgMain)
        Text(desc)
          .fontSize(12)
          .fontColor(this.p().fgMain)
          .opacity(0.55)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(16)
    .borderRadius(16)
    .backgroundColor(this.p().bgCard)
    .border({ width: 1, color: this.p().border })
  }

  build() {
    Scroll() {
      Column({ space: 20 }) {
        Column({ space: 14 }) {
          Stack() {
            // Prototype: w-24 outer ring (indigo/15 animate-pulse) · inset-2.5 inner ring (indigo/20) · w-14 gradient core
            Circle({ width: 96, height: 96 })
              .fill('#264F46E5')
              .opacity(this.pulseOn ? 0.42 : 1.0)
              .scale(this.pulseOn ? { x: 1.08, y: 1.08 } : { x: 0.96, y: 0.96 })
              .animation({
                duration: 1600,
                curve: Curve.EaseInOut,
                iterations: -1,
                playMode: PlayMode.Alternate,
              })
              .onAppear(() => {
                this.pulseOn = true;
              })
            Circle({ width: 76, height: 76 }).fill('#334F46E5')
            Stack() {
              Image($r('app.media.brand_shield_lock_white'))
                .width(30)
                .height(30)
                .objectFit(ImageFit.Contain)
            }
            .width(56)
            .height(56)
            .borderRadius(28)
            .linearGradient({
              angle: 45,
              colors: [['#4F46E5', 0.0], ['#8B5CF6', 1.0]],
            })
            .shadow({ radius: 14, color: '#4D4F46E5', offsetX: 0, offsetY: 6 })
          }
          .width(108)
          .height(108)
          Column({ space: 6 }) {
            Text(t('锁匣 · SecureVault'))
              .fontSize(21)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.p().fgMain)
            Text(t('本地加密密码管理器 · 手机与电脑安全同步'))
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
          }
        }
        .margin({ top: 36 })

        Column({ space: 12 }) {
          this.FeatureCard(
            $r('sys.symbol.lock'),
            '#1A4F46E5',
            '#4F46E5',
            t('本地离线加密'),
            t('不设官方服务器，主密码仅由你本人掌握')
          )
          this.FeatureCard(
            $r('sys.symbol.icloud'),
            '#1A0284C7',
            '#0284C7',
            t('自主多端同步'),
            t('连接个人网盘或 NAS，多端加密互通')
          )
          this.FeatureCard(
            $r('sys.symbol.checkmark_shield'),
            '#1A059669',
            '#059669',
            t('灵活应用锁'),
            t('支持面容、指纹与手势密码，按需自由开启')
          )
        }
        .padding({ left: 20, right: 20 })

        Column({ space: 10 }) {
          Button(t('创建新保险箱'))
            .width('100%')
            .height(48)
            .borderRadius(24)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .backgroundColor(Color.Transparent)
            .linearGradient({
              angle: 90,
              colors: [['#4F46E5', 0.0], ['#7C3AED', 1.0]],
            })
            .shadow({ radius: 14, color: '#384F46E5', offsetX: 0, offsetY: 6 })
            .onClick(() => {
              this.onCreateVault();
            })

          Button(t('从备份恢复或导入'))
            .width('100%')
            .height(48)
            .borderRadius(24)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().bgCard)
            .fontColor(this.p().fgMain)
            .border({ width: 1, color: this.p().border })
            .onClick(() => {
              this.onRestoreBackup();
            })
        }
        .padding({ left: 20, right: 20, bottom: 28 })
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
      .justifyContent(FlexAlign.SpaceBetween)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(1)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
  }
}

@ComponentV2
export struct CreateVaultSheet {
  @Param onClose: () => void = () => {};
  @Local pwd1: string = '';
  @Local pwd2: string = '';
  @Local showPwd1: boolean = false;
  @Local showPwd2: boolean = false;
  @Local submitting: boolean = false;

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private strengthText(): string {
    if (this.pwd1.length === 0) {
      return '';
    }
    const s = evaluatePasswordStrength(this.pwd1);
    if (s === 'strong') {
      return t('强度：高');
    }
    if (s === 'medium') {
      return t('强度：中等');
    }
    return t('强度：偏弱');
  }

  private strengthColor(): string {
    const s = evaluatePasswordStrength(this.pwd1);
    if (s === 'strong') {
      return this.p().success;
    }
    if (s === 'medium') {
      return this.p().warn;
    }
    return this.p().danger;
  }

  private matchText(): string {
    if (this.pwd2.length === 0) {
      return '';
    }
    return this.pwd1 === this.pwd2 ? t('✓ 一致') : t('两次输入不一致');
  }

  private matchColor(): string {
    return this.pwd1 === this.pwd2 ? this.p().success : this.p().danger;
  }

  build() {
    Column() {
      // Sheet Header
      Stack({ alignContent: Alignment.Center }) {
        Text(t('创建新保险箱'))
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
        Column({ space: 14 }) {
          Column({ space: 4 }) {
            Text(t('设置主密码'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
            Text(t('用于本地加密你的全部凭证，建议包含字母、数字与符号。'))
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 4, right: 4 })

          // Field 1: Master Password
          Column({ space: 6 }) {
            Row() {
              Text(t('主密码（至少 8 位）'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.6)
              Text(this.strengthText())
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.strengthColor())
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
            .justifyContent(FlexAlign.SpaceBetween)

            Row({ space: 6 }) {
              TextInput({ placeholder: t('输入高强度主密码'), text: this.pwd1 })
                .type(this.showPwd1 ? InputType.Normal : InputType.Password)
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
                  this.pwd1 = v;
                })
              SymbolGlyph(this.showPwd1 ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                .fontSize(17)
                .fontColor([this.p().fgMain])
                .opacity(0.5)
                .padding({ left: 6, right: 4 })
                .onClick(() => {
                  this.showPwd1 = !this.showPwd1;
                })
            }
            .width('100%')
            .height(46)
            .padding({ left: 14, right: 12 })
            .borderRadius(12)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })
          }

          // Field 2: Confirm Password
          Column({ space: 6 }) {
            Row() {
              Text(t('确认主密码'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.6)
              Text(this.matchText())
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.matchColor())
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
            .justifyContent(FlexAlign.SpaceBetween)

            Row({ space: 6 }) {
              TextInput({ placeholder: t('再次输入以确认'), text: this.pwd2 })
                .type(this.showPwd2 ? InputType.Normal : InputType.Password)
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
                  this.pwd2 = v;
                })
                .onSubmit(() => {
                  void this.submitCreate();
                })
              SymbolGlyph(this.showPwd2 ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                .fontSize(17)
                .fontColor([this.p().fgMain])
                .opacity(0.5)
                .padding({ left: 6, right: 4 })
                .onClick(() => {
                  this.showPwd2 = !this.showPwd2;
                })
            }
            .width('100%')
            .height(46)
            .padding({ left: 14, right: 12 })
            .borderRadius(12)
            .backgroundColor(this.p().bgCard)
            .border({
              width: 1,
              color:
                this.pwd2.length > 0 && this.pwd1 !== this.pwd2
                  ? this.p().danger
                  : this.p().border,
            })
          }

          // Notice card
          Column({ space: 6 }) {
            Text(t('• 主密码仅由你本人掌握，无法找回或重置，请妥善牢记或手写备份。'))
              .fontSize(11)
              .lineHeight(17)
              .fontColor(this.p().fgMain)
              .opacity(0.75)
            Text(t('• 日常打开默认直接进入，如需每次验证身份，可在「首选项」中开启应用锁。'))
              .fontSize(11)
              .lineHeight(17)
              .fontColor(this.p().fgMain)
              .opacity(0.75)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .borderRadius(16)
          .backgroundColor(this.p().bgSub)
          .border({ width: 1, color: this.p().border })

          Button(this.submitting ? t('处理中...') : t('创建并进入'))
            .width('100%')
            .height(46)
            .borderRadius(16)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .enabled(!this.submitting)
            .onClick(() => {
              void this.submitCreate();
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

  private async submitCreate(): Promise<void> {
    if (this.submitting) {
      return;
    }
    if (this.pwd1.length < 8) {
      vaultStore.showToast(t('主密码至少 8 位'), true);
      return;
    }
    if (this.pwd1 !== this.pwd2) {
      vaultStore.showToast(t('两次密码输入不一致'), true);
      return;
    }
    this.submitting = true;
    try {
      const ok = await vaultStore.createFreshVault(this.pwd1);
      if (ok) {
        this.onClose();
      }
    } catch (e) {
      vaultStore.showToast((e as Error).message || t('创建失败，请重试'), true);
    } finally {
      this.submitting = false;
    }
  }
}

@ComponentV2
export struct UnlockView {
  @Local unlockPwd: string = '';
  @Local showPwd: boolean = false;
  @Local unlockMode: 'biometric' | 'gesture' | 'password' = 'password';
  @Local unlocking: boolean = false;
  @Local bioAuthenticating: boolean = false;
  @Local pwdError: string = '';
  @Local bioError: string = '';
  @Local gestureFails: number = 0;
  @Local pulseOn: boolean = false;
  @Local scanOn: boolean = false;
  @Local shakeX: number = 0;
  private autoBioTriggered: boolean = false;

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private isDark(): boolean {
    return vaultStore.theme === 'dark';
  }

  private hasBiometric(): boolean {
    return vaultStore.bioFaceOn || vaultStore.bioFingerOn;
  }

  private hasGesture(): boolean {
    return vaultStore.gestureOn && vaultStore.gesturePattern.length >= 4 && !vaultStore.isGestureLockedOut();
  }

  private isBothBiometric(): boolean {
    return vaultStore.bioFaceOn && vaultStore.bioFingerOn;
  }

  private biometricPrimaryLabel(): string {
    if (this.isBothBiometric()) {
      return t('轻触使用面容 / 指纹解锁');
    }
    return vaultStore.bioFaceOn ? t('轻触使用面容识别解锁') : t('轻触使用指纹识别解锁');
  }

  private biometricSubLabel(): string {
    if (this.isBothBiometric()) {
      return t('优先面容 · 失败时可切换指纹');
    }
    return vaultStore.bioFaceOn ? t('仅在设备本地完成验证') : t('按压指纹传感器以解锁');
  }

  private biometricShortLabel(): string {
    if (this.isBothBiometric()) {
      return t('面容 / 指纹解锁');
    }
    return vaultStore.bioFaceOn ? t('面容解锁') : t('指纹解锁');
  }

  private pillBg(): string {
    return this.isDark() ? '#14FFFFFF' : '#0B0F172A';
  }

  private softBtnBg(): string {
    return this.isDark() ? '#12FFFFFF' : '#100F172A';
  }

  private softBtnFg(): string {
    return this.isDark() ? '#57F8FAFC' : '#5C0F172A';
  }

  @Builder
  SwitchPill(label: string, onTap: () => void) {
    Text(label)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.p().fgSub)
      .padding({ left: 13, right: 13, top: 7, bottom: 7 })
      .borderRadius(999)
      .backgroundColor(this.pillBg())
      .onClick(onTap)
  }

  aboutToAppear(): void {
    const shouldAutoBio = !vaultStore.suppressNextAutoBio;
    vaultStore.suppressNextAutoBio = false;
    if (this.hasBiometric()) {
      this.unlockMode = 'biometric';
      if (shouldAutoBio && !this.autoBioTriggered) {
        this.autoBioTriggered = true;
        setTimeout(() => {
          if (vaultStore.screen === 'unlock' && this.unlockMode === 'biometric') {
            this.runBiometric(true);
          }
        }, 220);
      }
    } else if (this.hasGesture()) {
      this.unlockMode = 'gesture';
    } else {
      this.unlockMode = 'password';
    }
  }

  private async submitMasterPassword(): Promise<void> {
    if (this.unlocking || this.unlockPwd.length === 0) {
      return;
    }
    this.unlocking = true;
    this.pwdError = '';
    try {
      const ok = await vaultStore.unlockWithPassword(this.unlockPwd);
      if (ok) {
        this.unlockPwd = '';
      } else {
        this.pwdError = t('主密码不正确，请重试');
        this.triggerShake();
      }
    } finally {
      this.unlocking = false;
    }
  }

  private triggerShake(): void {
    const seq: number[] = [-7, 7, -5, 5, -2, 0];
    seq.forEach((dx: number, idx: number) => {
      setTimeout(() => {
        this.shakeX = dx;
      }, idx * 52);
    });
  }

  private async runBiometric(isAuto: boolean = false): Promise<void> {
    if (this.bioAuthenticating) {
      return;
    }
    this.bioAuthenticating = true;
    this.bioError = '';
    const authStartedAt = Date.now();
    const hasGesture = this.hasGesture();
    const customFallbackLabel = hasGesture ? t('使用手势密码') : t('使用主密码');
    try {
      if (vaultStore.hasBioBoundKey()) {
        const bioRes = await SecurityService.authenticateAndUnwrapBioHuks(
          vaultStore.getBioWrappedKeyB64(),
          vaultStore.bioFaceOn,
          vaultStore.bioFingerOn,
          customFallbackLabel
        );
        if (bioRes.outcome === 'success') {
          const authElapsed = Date.now() - authStartedAt;
          const revealDelayMs = authElapsed >= 1800 ? 520 : 260;
          const unlocked = await vaultStore.unlockWithBioHuksKey(bioRes.key, revealDelayMs);
          if (!unlocked) {
            this.unlockMode = 'password';
          }
        } else if (bioRes.outcome === 'switch_custom') {
          this.unlockMode = hasGesture ? 'gesture' : 'password';
        } else if (bioRes.outcome === 'failed') {
          this.unlockMode = hasGesture ? 'gesture' : 'password';
          vaultStore.showToast(
            hasGesture ? t('生物识别未通过，已切换手势密码') : t('生物识别密钥已变更或暂不可用，请使用主密码解锁'),
            true
          );
        }
        return;
      }
      const outcome = await SecurityService.authenticateBiometricDetailed(
        vaultStore.bioFaceOn,
        vaultStore.bioFingerOn,
        customFallbackLabel
      );
      if (outcome === 'success') {
        const authElapsed = Date.now() - authStartedAt;
        // Fast pass (<1.8s): 260ms; Retry modal shown (>=1.8s): 520ms for checkmark + slide-out dismiss
        const revealDelayMs = authElapsed >= 1800 ? 520 : 260;
        const unlocked = await vaultStore.unlockWithBiometricSuccess(revealDelayMs);
        if (!unlocked) {
          // Local HUKS key unwrap failed: fall back directly to master password so user is never stuck
          this.unlockMode = 'password';
        }
      } else if (outcome === 'switch_custom') {
        this.unlockMode = hasGesture ? 'gesture' : 'password';
      } else if (outcome === 'failed') {
        if (hasGesture) {
          this.unlockMode = 'gesture';
          vaultStore.showToast(t('生物识别未通过，已切换手势密码'), true);
        } else {
          this.unlockMode = 'password';
          vaultStore.showToast(t('生物识别暂不可用，请使用主密码解锁'), true);
        }
      }
    } finally {
      this.bioAuthenticating = false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Seamless top atmospheric radial glow extending behind the system status bar
      Column()
        .width('100%')
        .height(380)
        .radialGradient({
          center: ['50%', 40],
          radius: 320,
          colors: this.isDark()
            ? [['#2E6366F1', 0.0], ['#128B5CF6', 0.45], ['#000B0F19', 1.0]]
            : [['#1A6366F1', 0.0], ['#0A7C3AED', 0.45], ['#00F2F2F7', 1.0]],
        })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
        .hitTestBehavior(HitTestMode.None)

      Scroll() {
        Column() {
          Blank().layoutWeight(4)

          // Brand Hero + Floating Vault Card (optically centered slightly above midpoint)
          Column({ space: 0 }) {
            // Brand hero (matches onboarding breathing concentric rings)
            Column({ space: 12 }) {
              Stack() {
                Circle({ width: 92, height: 92 })
                  .fill('#1F4F46E5')
                  .opacity(this.pulseOn ? 0.36 : 0.92)
                  .scale(this.pulseOn ? { x: 1.08, y: 1.08 } : { x: 0.95, y: 0.95 })
                  .animation({
                    duration: 1800,
                    curve: Curve.EaseInOut,
                    iterations: -1,
                    playMode: PlayMode.Alternate,
                  })
                  .onAppear(() => {
                    this.pulseOn = true;
                  })
                Circle({ width: 70, height: 70 }).fill('#294F46E5')
                Stack() {
                  Image($r('app.media.brand_shield_lock_white'))
                    .width(27)
                    .height(27)
                    .objectFit(ImageFit.Contain)
                }
                .width(54)
                .height(54)
                .borderRadius(27)
                .linearGradient({
                  angle: 135,
                  colors: [['#4F46E5', 0.0], ['#8B5CF6', 1.0]],
                })
                .shadow({ radius: 22, color: '#594F46E5', offsetX: 0, offsetY: 10 })
              }
              .width(96)
              .height(96)

              Column({ space: 6 }) {
                Text(t('锁匣 · SecureVault'))
                  .fontSize(21)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.p().fgMain)

                Text(t('保险库已锁定，验证身份以继续'))
                  .fontSize(13)
                  .fontColor(this.p().fgSub)
                  .textAlign(TextAlign.Center)
                  .padding({ left: 16, right: 16 })
              }
            }
            .margin({ top: 24, bottom: 26 })

            // Minimalist Floating Vault Card
            Column({ space: 0 }) {
              if (this.unlockMode === 'biometric' && this.hasBiometric()) {
                Column({ space: 0 }) {
                  Column({ space: 14 }) {
                    Stack() {
                      Stack()
                        .width(90)
                        .height(90)
                        .borderRadius(45)
                        .backgroundColor(this.isDark() ? '#146366F1' : '#0D4F46E5')
                      Stack() {
                        Image(
                          vaultStore.bioFaceOn
                            ? $r('app.media.ic_face_unlock')
                            : $r('app.media.ic_fingerprint_unlock')
                        )
                          .width(34)
                          .height(34)
                          .fillColor(this.p().brand)
                          .objectFit(ImageFit.Contain)
                          .translate({ y: vaultStore.bioFaceOn ? (this.scanOn ? 3 : -3) : 0 })
                          .opacity(vaultStore.bioFaceOn ? (this.scanOn ? 1.0 : 0.72) : 1.0)
                          .animation(
                            vaultStore.bioFaceOn
                              ? {
                                  duration: 1500,
                                  curve: Curve.EaseInOut,
                                  iterations: -1,
                                  playMode: PlayMode.Alternate,
                                }
                              : undefined
                          )
                          .onAppear(() => {
                            this.scanOn = true;
                          })
                      }
                      .width(74)
                      .height(74)
                      .borderRadius(37)
                      .backgroundColor(this.p().brandSoft)
                    }
                    .width(90)
                    .height(90)

                    Column({ space: 5 }) {
                      Text(this.bioAuthenticating ? t('正在验证...') : this.biometricPrimaryLabel())
                        .fontSize(15)
                        .fontWeight(600)
                        .fontColor(this.p().brand)
                      Text(this.biometricSubLabel())
                        .fontSize(11.5)
                        .fontColor(this.p().fgSub)
                        .opacity(0.8)
                    }

                    if (this.bioError.length > 0) {
                      Text(this.bioError)
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.p().danger)
                        .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                        .borderRadius(999)
                        .backgroundColor(this.p().dangerSoft)
                        .textAlign(TextAlign.Center)
                    }
                  }
                  .width('100%')
                  .padding({ top: 14, bottom: 10 })
                  .onClick(() => {
                    this.runBiometric(false);
                  })

                  Row({ space: 10 }) {
                    if (this.hasGesture()) {
                      this.SwitchPill(t('手势密码'), () => {
                        this.bioError = '';
                        this.unlockMode = 'gesture';
                      })
                    }
                    this.SwitchPill(t('主密码'), () => {
                      this.bioError = '';
                      this.unlockMode = 'password';
                    })
                  }
                  .margin({ top: 16 })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Center)
                .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
              } else if (this.unlockMode === 'gesture' && this.hasGesture()) {
                Column({ space: 0 }) {
                  GesturePad({
                    onPatternComplete: async (pat: string) => {
                      const patternMatched = vaultStore.verifyGesturePattern(pat);
                      const ok = await vaultStore.unlockWithGesture(pat);
                      if (ok) {
                        // Unlocked and fail count cleared inside vaultStore
                      } else if (patternMatched) {
                        // Pattern matched but HUKS key unwrap failed: switch directly to master password
                        vaultStore.resetGestureFailCount();
                        this.unlockMode = 'password';
                      } else if (vaultStore.recordGestureFailure()) {
                        this.unlockMode = 'password';
                        vaultStore.showToast(t('手势连续错误过多，请使用主密码解锁'), true);
                      }
                    },
                  })
                  Row({ space: 10 }) {
                    if (this.hasBiometric()) {
                      this.SwitchPill(this.biometricShortLabel(), () => {
                        this.unlockMode = 'biometric';
                        this.runBiometric(false);
                      })
                    }
                    this.SwitchPill(t('主密码'), () => {
                      this.unlockMode = 'password';
                    })
                  }
                  .margin({ top: 16 })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Center)
                .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
              } else {
                Column({ space: 12 }) {
                  Row({ space: 10 }) {
                    SymbolGlyph($r('sys.symbol.key'))
                      .fontSize(17)
                      .fontColor([
                        this.pwdError.length > 0
                          ? this.p().danger
                          : (this.unlockPwd.length > 0 ? this.p().brand : this.p().fgMain),
                      ])
                      .opacity(this.pwdError.length > 0 || this.unlockPwd.length > 0 ? 0.92 : 0.38)
                    TextInput({ placeholder: t('输入主密码'), text: this.unlockPwd })
                      .type(this.showPwd ? InputType.Normal : InputType.Password)
                      .showPasswordIcon(false)
                      .enterKeyType(EnterKeyType.Go)
                      .fontSize(15)
                      .fontColor(this.p().fgMain)
                      .placeholderColor(this.p().placeholder)
                      .placeholderFont({ size: 15 })
                      .padding({ left: 0, right: 0 })
                      .backgroundColor(Color.Transparent)
                      .layoutWeight(1)
                      .height('100%')
                      .onChange((v: string) => {
                        this.unlockPwd = v;
                        if (this.pwdError.length > 0) {
                          this.pwdError = '';
                        }
                      })
                      .onSubmit(() => {
                        this.submitMasterPassword();
                      })
                    SymbolGlyph(this.showPwd ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                      .fontSize(18)
                      .fontColor([this.p().fgMain])
                      .opacity(0.45)
                      .padding({ left: 6, right: 2 })
                      .onClick(() => {
                        this.showPwd = !this.showPwd;
                      })
                  }
                  .width('100%')
                  .height(50)
                  .padding({ left: 14, right: 12 })
                  .borderRadius(14)
                  .backgroundColor(this.p().bgSub)
                  .border({
                    width: 1.5,
                    color: this.pwdError.length > 0
                      ? this.p().danger
                      : (this.unlockPwd.length > 0 ? this.p().brand : Color.Transparent),
                  })
                  .translate({ x: this.shakeX })
                  .animation({ duration: 50, curve: Curve.EaseInOut })

                  if (this.pwdError.length > 0) {
                    Text(this.pwdError)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.p().danger)
                      .width('100%')
                      .padding({ left: 4 })
                  }

                  Row({ space: 8 }) {
                    if (this.unlocking) {
                      LoadingProgress()
                        .width(18)
                        .height(18)
                        .color('#FFFFFF')
                    }
                    Text(this.unlocking ? t('解锁中...') : t('解锁'))
                      .fontSize(15)
                      .fontWeight(600)
                      .fontColor(!this.unlocking && this.unlockPwd.length > 0 ? '#FFFFFF' : (this.unlocking ? '#FFFFFF' : this.softBtnFg()))
                  }
                  .justifyContent(FlexAlign.Center)
                  .width('100%')
                  .height(50)
                  .borderRadius(14)
                  .backgroundColor(this.unlockPwd.length > 0 ? Color.Transparent : this.softBtnBg())
                  .linearGradient(
                    this.unlockPwd.length > 0
                      ? {
                          angle: 135,
                          colors: [['#4F46E5', 0.0], ['#7C3AED', 1.0]],
                        }
                      : undefined
                  )
                  .shadow(
                    this.unlockPwd.length > 0
                      ? { radius: 18, color: '#454F46E5', offsetX: 0, offsetY: 8 }
                      : undefined
                  )
                  .enabled(!this.unlocking && this.unlockPwd.length > 0)
                  .onClick(() => {
                    this.submitMasterPassword();
                  })

                  if (this.hasBiometric() || this.hasGesture()) {
                    Row({ space: 10 }) {
                      if (this.hasBiometric()) {
                        this.SwitchPill(this.biometricShortLabel(), () => {
                          this.unlockMode = 'biometric';
                          this.runBiometric(false);
                        })
                      }
                      if (this.hasGesture()) {
                        this.SwitchPill(t('手势密码'), () => {
                          this.unlockMode = 'gesture';
                        })
                      }
                    }
                    .margin({ top: 6 })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Center)
                .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
              }
            }
            .width('100%')
            .padding(20)
            .borderRadius(24)
            .backgroundColor(this.p().bgCard)
            .border({
              width: 1,
              color: this.isDark() ? '#1AFFFFFF' : '#0F0F172A',
            })
            .shadow({
              radius: this.isDark() ? 36 : 30,
              color: this.isDark() ? '#80000000' : '#140F172A',
              offsetX: 0,
              offsetY: 12,
            })
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .padding({ left: 22, right: 22 })
          .alignItems(HorizontalAlign.Center)

          Blank().layoutWeight(5)

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.checkmark_shield'))
              .fontSize(12)
              .fontColor([this.p().fgSub])
              .opacity(0.65)
            Text(t('本地数据已加密保护'))
              .fontSize(11)
              .fontColor(this.p().fgSub)
              .opacity(0.7)
          }
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(999)
          .backgroundColor(this.pillBg())
          .margin({ top: 24, bottom: SecurityService.sheetBottomPad(18) })
        }
        .width('100%')
        .constraintSize({ minHeight: '100%' })
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(1)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}

@ComponentV2
export struct GestureSetupSheet {
  @Param onClose: () => void = () => {};
  @Local isEditMode: boolean = false;
  @Local verifiedOld: boolean = false;
  @Local useMasterPwd: boolean = false;
  @Local pwdInput: string = '';
  @Local showPwd: boolean = false;
  @Local verifyingPwd: boolean = false;
  @Local firstDraw: string = '';

  aboutToAppear(): void {
    this.isEditMode = vaultStore.gestureOn && vaultStore.gesturePattern.length >= 4;
    this.verifiedOld = !this.isEditMode;
    this.useMasterPwd = false;
    this.pwdInput = '';
    this.firstDraw = '';
  }

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private promptTitle(): string {
    if (!this.verifiedOld) {
      return t('请绘制原手势密码');
    }
    if (this.firstDraw.length > 0) {
      return t('请再绘制一次以确认');
    }
    return this.isEditMode ? t('绘制新解锁图案（至少 4 个点）') : t('绘制解锁图案（至少 4 个点）');
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Text(this.isEditMode ? t('修改手势密码') : t('设置手势密码'))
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

      if (!this.verifiedOld && this.useMasterPwd) {
        Column({ space: 16 }) {
          Text(t('验证主密码以修改手势密码'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)

          Row({ space: 8 }) {
            TextInput({ text: this.pwdInput, placeholder: t('输入当前主密码') })
              .type(this.showPwd ? InputType.Normal : InputType.Password)
              .showPasswordIcon(false)
              .enterKeyType(EnterKeyType.Done)
              .layoutWeight(1)
              .height(42)
              .fontSize(14)
              .fontColor(this.p().fgMain)
              .placeholderColor(this.p().fgSub)
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .onChange((v: string) => {
                this.pwdInput = v;
              })
              .onSubmit(() => {
                void this.submitMasterPwdVerify();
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

          Button(this.verifyingPwd ? t('处理中...') : t('验证'))
            .width('100%')
            .height(44)
            .borderRadius(12)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .enabled(!this.verifyingPwd)
            .onClick(() => {
              void this.submitMasterPwdVerify();
            })

          Text(t('返回绘制原手势'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().brand)
            .padding({ top: 4, bottom: 4 })
            .onClick(() => {
              this.useMasterPwd = false;
              this.pwdInput = '';
            })
        }
        .padding({ left: 24, right: 24, top: 24, bottom: 16 })
        .width('100%')
      } else {
        Column({ space: 18 }) {
          Text(this.promptTitle())
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)

          GesturePad({
            onPatternComplete: (pat: string) => {
              if (!this.verifiedOld) {
                if (vaultStore.isGestureLockedOut()) {
                  vaultStore.showToast(t('手势错误次数过多，请改用主密码验证'), true);
                  this.useMasterPwd = true;
                  return;
                }
                if (vaultStore.verifyGesturePattern(pat)) {
                  vaultStore.resetGestureFailCount();
                  this.verifiedOld = true;
                } else {
                  if (vaultStore.recordGestureFailure()) {
                    vaultStore.showToast(t('手势错误次数过多，请改用主密码验证'), true);
                    this.useMasterPwd = true;
                  } else {
                    vaultStore.showToast(t('原手势密码不正确，请重试'), true);
                  }
                }
                return;
              }
              if (pat.length < 4) {
                vaultStore.showToast(t('至少连接 4 个点'), true);
                return;
              }
              if (this.firstDraw.length === 0) {
                if (this.isEditMode && vaultStore.verifyGesturePattern(pat)) {
                  vaultStore.showToast(t('新图案不能与原手势密码相同'), true);
                  return;
                }
                this.firstDraw = pat;
              } else if (pat !== this.firstDraw) {
                this.firstDraw = '';
                vaultStore.showToast(t('两次绘制不一致'), true);
              } else {
                vaultStore.setGesturePattern(pat);
                vaultStore.gestureOn = true;
                vaultStore.saveMeta();
                this.firstDraw = '';
                this.onClose();
                vaultStore.showToast(this.isEditMode ? t('手势密码已更新') : t('手势密码已设置'));
              }
            },
          })

          if (!this.verifiedOld) {
            Text(t('忘记手势密码？使用主密码验证'))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().brand)
              .padding({ top: 2, bottom: 4 })
              .onClick(() => {
                this.useMasterPwd = true;
              })
          }
        }
        .padding(24)
        .width('100%')
      }
    }
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }

  private async submitMasterPwdVerify(): Promise<void> {
    if (this.verifyingPwd) {
      return;
    }
    if (this.pwdInput.length === 0) {
      vaultStore.showToast(t('请输入当前主密码'), true);
      return;
    }
    this.verifyingPwd = true;
    try {
      const ok = await vaultStore.verifyMasterPassword(this.pwdInput);
      if (!ok) {
        vaultStore.showToast(t('主密码不正确'), true);
        return;
      }
      this.pwdInput = '';
      this.useMasterPwd = false;
      this.verifiedOld = true;
    } finally {
      this.verifyingPwd = false;
    }
  }
}
