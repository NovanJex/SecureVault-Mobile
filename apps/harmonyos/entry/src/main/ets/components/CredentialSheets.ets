import { common } from '@kit.AbilityKit';
import { RustCoreBridge } from '../bridge/RustCoreBridge';
import { t, tf } from '../i18n/AppI18n';
import {
  ALL_FOLDER_FILTER,
  BatchTotpImportResult,
  ConfirmDialogRequest,
  DEFAULT_FOLDER,
  formatDisplayUpdatedAt,
  ItemType,
  LiveTotpDisplay,
  normalizeFolderName,
  PasswordHistoryEntry,
  StandaloneTotp,
  VaultItem
} from '../models/VaultModels';
import { SecurityService } from '../services/SecurityService';
import { vaultStore } from '../state/VaultStore';
import { ColoredCharSegment, colorizePasswordSegments, getPalette, sheetScrollMaxHeight, ThemePalette } from './UiTheme';

interface ItemTypeOption {
  type: ItemType;
  label: string;
}

interface CustomFieldDraft {
  id: string;
  key: string;
  value: string;
}

const TYPE_OPTIONS: ItemTypeOption[] = [
  { type: 'login', label: '登录' },
  { type: 'card', label: '卡券' },
  { type: 'note', label: '备忘' },
  { type: 'identity', label: '密保' },
];

@ComponentV2
export struct DetailView {
  @Param itemId: string = '';
  @Param tickNow: number = 0;
  @Param closeLargeTypeTick: number = 0;
  @Param onLargeTypeChange: (open: boolean) => void = () => {};
  @Param onBack: () => void = () => {};
  @Param onEdit: (item: VaultItem) => void = () => {};
  @Param onRequestConfirm: (req: ConfirmDialogRequest) => void = () => {};
  @Local showSecret: boolean = false;
  @Local showMoreSheet: boolean = false;
  @Local showLargeType: boolean = false;
  @Local revealedHistIdx: number = -1;

  @Monitor('closeLargeTypeTick')
  onExternalCloseLargeType(): void {
    if (this.showLargeType) {
      this.showLargeType = false;
    }
  }

  @Monitor('showLargeType')
  onLargeTypeToggle(): void {
    this.onLargeTypeChange(this.showLargeType);
  }

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private currentItem(): VaultItem | null {
    for (let i = 0; i < vaultStore.items.length; i++) {
      if (vaultStore.items[i].id === this.itemId) {
        return vaultStore.items[i];
      }
    }
    return null;
  }

  private cur(): VaultItem {
    const found = this.currentItem();
    if (found !== null) {
      return found;
    }
    return {
      id: '',
      type: 'login',
      title: '',
      folder: DEFAULT_FOLDER,
      updatedAt: '',
    };
  }

  private customFieldKeys(): string[] {
    const cf = this.cur().customFields;
    if (!cf) {
      return [];
    }
    return Object.keys(cf).filter((k: string) => (cf[k] ?? '').length > 0);
  }

  private expiryDiffDays(dateStr: string): number | null {
    if (dateStr.length < 10) {
      return null;
    }
    const parts = dateStr.slice(0, 10).split('-');
    if (parts.length !== 3) {
      return null;
    }
    const y = parseInt(parts[0], 10);
    const m = parseInt(parts[1], 10);
    const d = parseInt(parts[2], 10);
    if (Number.isNaN(y) || Number.isNaN(m) || Number.isNaN(d)) {
      return null;
    }
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const targetStart = new Date(y, m - 1, d).getTime();
    return Math.round((targetStart - todayStart) / 86400000);
  }

  private isExpiredDate(dateStr: string): boolean {
    const diff = this.expiryDiffDays(dateStr);
    return diff !== null && diff < 0;
  }

  private isDueToday(dateStr: string): boolean {
    const diff = this.expiryDiffDays(dateStr);
    return diff === 0;
  }

  private typeLabel(itemType: ItemType): string {
    for (let i = 0; i < TYPE_OPTIONS.length; i++) {
      if (TYPE_OPTIONS[i].type === itemType) {
        return t(TYPE_OPTIONS[i].label);
      }
    }
    return t('登录');
  }

  private totpCacheSec: number = -1;
  private totpCacheSecret: string = '';
  private totpCacheVal: LiveTotpDisplay | null = null;

  private liveTotp(secret: string): LiveTotpDisplay {
    const sec = Math.floor(this.tickNow / 1000);
    if (this.totpCacheVal !== null && this.totpCacheSec === sec && this.totpCacheSecret === secret) {
      return this.totpCacheVal;
    }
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
      const out: LiveTotpDisplay = { fmt: fmt, raw: code, rem: res.remaining, period: period };
      this.totpCacheSec = sec;
      this.totpCacheSecret = secret;
      this.totpCacheVal = out;
      return out;
    } catch (_) {
      return { fmt: '--- ---', raw: '', rem: 30, period: 30 };
    }
  }

  @Builder
  MoreActionSheet() {
    Column({ space: 10 }) {
      Text(this.cur().title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.p().fgMain)
        .opacity(0.6)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({ bottom: 2 })

      Column() {
        Row() {
          Text(this.cur().isFavorite ? t('取消收藏') : t('加入收藏'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().fgMain)
        }
        .width('100%')
        .height(52)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          vaultStore.toggleFavorite(this.cur().id);
          this.showMoreSheet = false;
        })

        Divider()
          .strokeWidth(0.5)
          .color(this.p().divider)
          .margin({ left: 16, right: 16 })

        Row() {
          Text(t('移入回收站'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().danger)
        }
        .width('100%')
        .height(52)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.showMoreSheet = false;
          this.onRequestConfirm({
            title: tf('将「{name}」移入回收站？', 'Move "{name}" to Trash?', { 'name': this.cur().title }),
            message: t('移入后该凭证将从列表隐藏，30 天内可在回收站随时恢复。'),
            confirmLabel: t('确认移入'),
            isDanger: true,
            onConfirm: () => {
              vaultStore.moveToTrash(this.cur().id);
              this.onBack();
            },
          });
        })
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor(this.p().bgCard)
      .border({ width: 0.8, color: this.p().border })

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
        this.showMoreSheet = false;
      })
    }
    .padding({ left: 16, right: 16, top: 12, bottom: 16 })
    .width('100%')
    .backgroundColor(this.p().bgPage)
  }

  build() {
    Stack() {
      if (this.currentItem() !== null) {
        this.DetailBody()
      } else {
        Row()
          .width(0)
          .height(0)
          .onAppear(() => {
            this.onBack();
          })
      }

      if (this.showLargeType && this.currentItem() !== null) {
        Stack() {
          Column({ space: 16 }) {
            Text(t('大字查看'))
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.p().fgMain)

            // Large colorized monospace display box
            Column({ space: 10 }) {
              Text() {
                ForEach(
                  colorizePasswordSegments(
                    (this.currentItem() as VaultItem).password ?? '',
                    vaultStore.theme === 'dark'
                  ),
                  (seg: ColoredCharSegment) => {
                    Span(seg.text)
                      .fontColor(seg.color)
                      .fontSize(28)
                      .fontWeight(FontWeight.Bold)
                      .fontFamily('monospace')
                      .letterSpacing(2.5)
                  },
                  (seg: ColoredCharSegment, idx: number) => `${idx}_${seg.text}_${seg.color}`
                )
              }
              .textAlign(TextAlign.Center)
              .lineHeight(38)
              .width('100%')

              // Color legend (Letters / Digits / Symbols)
              Row({ space: 14 }) {
                Row({ space: 4 }) {
                  Circle({ width: 6, height: 6 })
                    .fill(vaultStore.theme === 'dark' ? '#FFFFFF' : '#0F172A')
                  Text(t('字母'))
                    .fontSize(11)
                    .fontColor(this.p().fgMain)
                    .opacity(0.55)
                }
                Row({ space: 4 }) {
                  Circle({ width: 6, height: 6 })
                    .fill(vaultStore.theme === 'dark' ? '#38BDF8' : '#0284C7')
                  Text(t('数字'))
                    .fontSize(11)
                    .fontColor(this.p().fgMain)
                    .opacity(0.55)
                }
                Row({ space: 4 }) {
                  Circle({ width: 6, height: 6 })
                    .fill(vaultStore.theme === 'dark' ? '#FBBF24' : '#D97706')
                  Text(t('符号'))
                    .fontSize(11)
                    .fontColor(this.p().fgMain)
                    .opacity(0.55)
                }
              }
              .justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 20, bottom: 14 })
            .borderRadius(14)
            .backgroundColor(vaultStore.theme === 'dark' ? '#0B0F19' : this.p().bgSub)
            .border({ width: 0.8, color: this.p().border })

            Row({ space: 10 }) {
              Button(t('复制密码'), { type: ButtonType.Normal })
                .layoutWeight(1)
                .height(42)
                .borderRadius(12)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .backgroundColor(this.p().brandSoft)
                .fontColor(this.p().brand)
                .onClick(() => {
                  const pwd = (this.currentItem() as VaultItem).password ?? '';
                  if (pwd.length > 0) {
                    SecurityService.copySensitive(pwd);
                    vaultStore.showToast(t('已复制密码'));
                  }
                })

              Button(t('关闭'), { type: ButtonType.Normal })
                .layoutWeight(1)
                .height(42)
                .borderRadius(12)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .backgroundColor(this.p().bgSub)
                .fontColor(this.p().fgMain)
                .border({ width: 0.8, color: this.p().border, radius: 12 })
                .onClick(() => {
                  this.showLargeType = false;
                })
            }.width('100%')
          }
          .padding(20)
          .width('86%')
          .constraintSize({ maxWidth: 340 })
          .borderRadius(20)
          .backgroundColor(this.p().bgCard)
          .border({ width: 0.8, color: this.p().border })
          .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
          .onClick(() => {
            // Stop backdrop dismissal when tapping inside card
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => {
          this.showLargeType = false;
        })
      }
    }
    .width('100%')
    .height('100%')
    .gesture(
      PanGesture({ direction: PanDirection.Right, distance: 60 }).onActionEnd(() => {
        if (this.showLargeType) {
          this.showLargeType = false;
          return;
        }
        this.onBack();
      })
    )
  }

  @Builder
  DetailBody() {
    Column() {
      // Top Nav Bar (Stack for true dead-center title)
      Stack({ alignContent: Alignment.Center }) {
        Text(this.cur().title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.p().fgMain)
          .maxLines(1)
          .wordBreak(WordBreak.BREAK_ALL)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 100, right: 100 })

        Row() {
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(16)
              .fontColor([this.p().fgMain])
              .opacity(0.8)
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 0.8, color: this.p().border })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.onBack();
          })

          Row({ space: 8 }) {
            Text(t('编辑'))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().fgMain)
              .opacity(0.85)
              .height(32)
              .padding({ left: 12, right: 12 })
              .borderRadius(16)
              .backgroundColor(this.p().bgCard)
              .border({ width: 0.8, color: this.p().border })
              .textAlign(TextAlign.Center)
              .onClick(() => {
                this.onEdit(this.cur());
              })
            Row() {
              SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                .fontSize(17)
                .fontColor([this.p().fgMain])
                .opacity(0.8)
            }
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.showMoreSheet = true;
            })
          }.alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(48)
      .padding({ left: 16, right: 16 })
      .border({ width: { bottom: 0.5 }, color: this.p().divider })

      Scroll() {
        Column({ space: 12 }) {
          // Header Card
          Row({ space: 12 }) {
            Stack() {
              Text(this.cur().title.length > 0 ? this.cur().title.charAt(0).toUpperCase() : '?')
                .fontSize(17)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.p().brand)
            }
            .width(42)
            .height(42)
            .borderRadius(12)
            .backgroundColor(this.p().brandSoft)

            Column({ space: 3 }) {
              Text(this.cur().title)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.p().fgMain)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Row({ space: 6 }) {
                Text(this.typeLabel(this.cur().type))
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().brand)
                  .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                  .borderRadius(5)
                  .backgroundColor(this.p().brandSoft)
                Text(`${t(normalizeFolderName(this.cur().folder))} · ${formatDisplayUpdatedAt(this.cur().updatedAt)}`)
                  .fontSize(11)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              if ((this.cur().expiresAt ?? '').length > 0) {
                Row({ space: 4 }) {
                  Text(
                    this.isExpiredDate(this.cur().expiresAt ?? '')
                      ? tf('已过期 · {d}', 'Expired · {d}', { 'd': this.cur().expiresAt ?? '' })
                      : (this.isDueToday(this.cur().expiresAt ?? '')
                        ? tf('今日到期 · {d}', 'Due today · {d}', { 'd': this.cur().expiresAt ?? '' })
                        : tf('到期：{d}', 'Expires: {d}', { 'd': this.cur().expiresAt ?? '' }))
                  )
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(
                      this.isExpiredDate(this.cur().expiresAt ?? '') ||
                        this.isDueToday(this.cur().expiresAt ?? '')
                        ? this.p().danger
                        : this.p().warn
                    )
                }
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor(
                  this.isExpiredDate(this.cur().expiresAt ?? '') ||
                    this.isDueToday(this.cur().expiresAt ?? '')
                    ? this.p().dangerSoft
                    : this.p().warnSoft
                )
                .margin({ top: 2 })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Stack() {
              SymbolGlyph(this.cur().isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                .fontSize(18)
                .fontColor([this.cur().isFavorite ? '#F59E0B' : this.p().fgSub])
            }
            .width(32)
            .height(32)
            .onClick(() => {
              vaultStore.toggleFavorite(this.cur().id);
            })
          }
          .width('100%')
          .padding(16)
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 0.8, color: this.p().border })

          // Type-specific fields
          if (this.cur().type === 'card') {
            Column({ space: 12 }) {
              if ((this.cur().cardName ?? '').length > 0) {
                Column({ space: 3 }) {
                  Text(t('持卡人')).fontSize(12).fontColor(this.p().fgMain).opacity(0.55)
                  Row({ space: 12 }) {
                    Text(this.cur().cardName ?? '')
                      .fontSize(13.5)
                      .fontColor(this.p().fgMain)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Button(t('复制'))
                      .height(26)
                      .padding({ left: 11, right: 11 })
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .borderRadius(13)
                      .backgroundColor(this.p().brandSoft)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        SecurityService.copySensitive(this.cur().cardName ?? '');
                        vaultStore.showToast(t('已复制持卡人'));
                      })
                  }.width('100%').alignItems(VerticalAlign.Center)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }

              Column({ space: 3 }) {
                Text(t('卡号')).fontSize(12).fontColor(this.p().fgMain).opacity(0.55)
                Row({ space: 12 }) {
                  Text(this.cur().cardNumber || '-')
                    .fontSize(13.5)
                    .fontFamily('monospace')
                    .fontColor(this.p().fgMain)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if ((this.cur().cardNumber ?? '').length > 0) {
                    Button(t('复制'))
                      .height(26)
                      .padding({ left: 11, right: 11 })
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .borderRadius(13)
                      .backgroundColor(this.p().brandSoft)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        SecurityService.copySensitive(this.cur().cardNumber ?? '');
                        vaultStore.showToast(t('已复制卡号'));
                      })
                  }
                }.width('100%').alignItems(VerticalAlign.Center)
              }.width('100%').alignItems(HorizontalAlign.Start)

              Column({ space: 3 }) {
                Text(t('有效期')).fontSize(12).fontColor(this.p().fgMain).opacity(0.55)
                Row({ space: 12 }) {
                  Text(this.cur().cardExpiry || '-')
                    .fontSize(13.5)
                    .fontFamily('monospace')
                    .fontColor(this.p().fgMain)
                    .layoutWeight(1)
                  if ((this.cur().cardExpiry ?? '').length > 0) {
                    Button(t('复制'))
                      .height(26)
                      .padding({ left: 11, right: 11 })
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .borderRadius(13)
                      .backgroundColor(this.p().brandSoft)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        SecurityService.copySensitive(this.cur().cardExpiry ?? '');
                        vaultStore.showToast(t('已复制有效期'));
                      })
                  }
                }.width('100%').alignItems(VerticalAlign.Center)
              }.width('100%').alignItems(HorizontalAlign.Start)

              Column({ space: 3 }) {
                Text(t('安全码 CVV')).fontSize(12).fontColor(this.p().fgMain).opacity(0.55)
                Row({ space: 10 }) {
                  Text(
                    (this.cur().cardCvv ?? '').length === 0
                      ? '-'
                      : (this.showSecret ? (this.cur().cardCvv ?? '') : '•••')
                  )
                    .fontSize(13.5)
                    .fontFamily('monospace')
                    .fontColor(this.p().fgMain)
                    .opacity((this.cur().cardCvv ?? '').length === 0 ? 0.55 : 1)
                    .layoutWeight(1)
                  if ((this.cur().cardCvv ?? '').length > 0) {
                    Row({ space: 6 }) {
                      Stack() {
                        SymbolGlyph(this.showSecret ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                          .fontSize(14)
                          .fontColor([this.p().fgMain])
                          .opacity(0.65)
                      }
                      .width(26)
                      .height(26)
                      .borderRadius(13)
                      .backgroundColor(this.p().bgSub)
                      .onClick(() => {
                        this.showSecret = !this.showSecret;
                      })
                      Button(t('复制'))
                        .height(26)
                        .padding({ left: 11, right: 11 })
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .borderRadius(13)
                        .backgroundColor(this.p().brandSoft)
                        .fontColor(this.p().brand)
                        .onClick(() => {
                          SecurityService.copySensitive(this.cur().cardCvv ?? '');
                          vaultStore.showToast(t('已复制安全码'));
                        })
                    }.alignItems(VerticalAlign.Center)
                  }
                }.width('100%').alignItems(VerticalAlign.Center)
              }.width('100%').alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
          } else if (this.cur().type === 'note') {
            Column({ space: 10 }) {
              Row() {
                Text(t('加密备忘正文')).fontSize(12).fontColor(this.p().fgMain).opacity(0.55)
                Row({ space: 6 }) {
                  if ((this.cur().notes ?? '').length > 0) {
                    Stack() {
                      SymbolGlyph(this.showSecret ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                        .fontSize(14)
                        .fontColor([this.p().fgMain])
                        .opacity(0.65)
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor(this.p().bgSub)
                    .onClick(() => {
                      this.showSecret = !this.showSecret;
                    })
                    Button(t('复制'))
                      .height(26)
                      .padding({ left: 11, right: 11 })
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .borderRadius(13)
                      .backgroundColor(this.p().brandSoft)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        SecurityService.copySensitive(this.cur().notes ?? '');
                        vaultStore.showToast(t('已复制备忘'));
                      })
                  }
                }.alignItems(VerticalAlign.Center)
              }.width('100%').justifyContent(FlexAlign.SpaceBetween).alignItems(VerticalAlign.Center)

              Text(
                (this.cur().notes ?? '').length === 0
                  ? t('无内容')
                  : (this.showSecret ? (this.cur().notes ?? '') : '••••••••••••••••••••')
              )
                .fontSize(13.5)
                .lineHeight(22)
                .fontColor(this.p().fgMain)
                .opacity(this.showSecret ? 1 : 0.72)
                .width('100%')
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
          } else if (this.cur().type === 'identity') {
            Column({ space: 12 }) {
              if ((this.cur().identityName ?? '').length > 0) {
                this.IdentityFieldRow(t('姓名'), () => this.cur().identityName ?? '', t('已复制姓名'))
              }
              if ((this.cur().identityEmail ?? '').length > 0) {
                this.IdentityFieldRow(t('邮箱'), () => this.cur().identityEmail ?? '', t('已复制邮箱'))
              }
              if ((this.cur().identityPhone ?? '').length > 0) {
                this.IdentityFieldRow(t('手机号'), () => this.cur().identityPhone ?? '', t('已复制电话'))
              }
              if ((this.cur().identityAddress ?? '').length > 0) {
                this.IdentityFieldRow(t('地址 / 证件信息'), () => this.cur().identityAddress ?? '', t('已复制地址'))
              }
              if (
                (this.cur().identityName ?? '').length === 0 &&
                (this.cur().identityEmail ?? '').length === 0 &&
                (this.cur().identityPhone ?? '').length === 0 &&
                (this.cur().identityAddress ?? '').length === 0
              ) {
                Text(t('暂无身份详情'))
                  .fontSize(12)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
                  .padding({ top: 12, bottom: 12 })
                  .width('100%')
                  .textAlign(TextAlign.Center)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
          } else {
            // Login type — clean divider-free compact card (label on line 1, value + actions on same centerline on line 2)
            Column({ space: 12 }) {
              // Row 1: Username
              Column({ space: 3 }) {
                Text(t('账号'))
                  .fontSize(12)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
                Row({ space: 12 }) {
                  Text(this.cur().username || '-')
                    .fontSize(13.5)
                    .fontColor(this.p().fgMain)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if ((this.cur().username ?? '').length > 0) {
                    Button(t('复制'))
                      .height(26)
                      .padding({ left: 11, right: 11 })
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .borderRadius(13)
                      .backgroundColor(this.p().brandSoft)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        SecurityService.copySensitive(this.cur().username ?? '');
                        vaultStore.showToast(t('已复制账号'));
                      })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              // Row 2: Password
              Column({ space: 3 }) {
                Text(t('密码'))
                  .fontSize(12)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
                Row({ space: 10 }) {
                  if (this.showSecret) {
                    Text() {
                      ForEach(
                        colorizePasswordSegments(this.cur().password ?? '', vaultStore.theme === 'dark'),
                        (seg: ColoredCharSegment) => {
                          Span(seg.text)
                            .fontColor(seg.color)
                            .fontSize(13.5)
                            .fontFamily('monospace')
                        },
                        (seg: ColoredCharSegment, idx: number) => `${idx}_${seg.text}_${seg.color}`
                      )
                    }
                    .layoutWeight(1)
                  } else {
                    Text((this.cur().password ?? '').length === 0 ? '-' : '••••••••••••')
                      .fontSize(13.5)
                      .fontFamily('monospace')
                      .fontColor(this.p().fgMain)
                      .opacity((this.cur().password ?? '').length === 0 ? 0.55 : 0.72)
                      .layoutWeight(1)
                  }

                  if ((this.cur().password ?? '').length > 0) {
                    Row({ space: 6 }) {
                      Stack() {
                        SymbolGlyph(this.showSecret ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                          .fontSize(14)
                          .fontColor([this.p().fgMain])
                          .opacity(0.65)
                      }
                      .width(26)
                      .height(26)
                      .borderRadius(13)
                      .backgroundColor(this.p().bgSub)
                      .onClick(() => {
                        this.showSecret = !this.showSecret;
                      })

                      Text(t('大字'))
                        .height(26)
                        .padding({ left: 9, right: 9 })
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.p().fgMain)
                        .opacity(0.72)
                        .borderRadius(13)
                        .backgroundColor(this.p().bgSub)
                        .textAlign(TextAlign.Center)
                        .onClick(() => {
                          this.showLargeType = true;
                        })

                      Button(t('复制'))
                        .height(26)
                        .padding({ left: 11, right: 11 })
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .borderRadius(13)
                        .backgroundColor(this.p().brandSoft)
                        .fontColor(this.p().brand)
                        .onClick(() => {
                          SecurityService.copySensitive(this.cur().password ?? '');
                          vaultStore.showToast(t('已复制密码'));
                        })
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              if ((this.cur().url ?? '').length > 0) {
                // Row 3: Website URL
                Column({ space: 3 }) {
                  Text(t('网址'))
                    .fontSize(12)
                    .fontColor(this.p().fgMain)
                    .opacity(0.55)
                  Row({ space: 12 }) {
                    Text(this.cur().url ?? '')
                      .fontSize(13.5)
                      .fontColor(this.p().brand)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)

                    Button(t('打开'))
                      .height(26)
                      .padding({ left: 11, right: 11 })
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .borderRadius(13)
                      .backgroundColor(this.p().brandSoft)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        const ctx = getContext(this) as common.UIAbilityContext;
                        const raw = (this.cur().url ?? '').trim();
                        if (raw.length === 0) {
                          return;
                        }
                        const lower = raw.toLowerCase();
                        let fullUrl = raw;
                        if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
                          if (raw.includes('://')) {
                            vaultStore.showToast(t('无效的网址格式'), true);
                            return;
                          }
                          fullUrl = `https://${raw}`;
                        }
                        SecurityService.openExternalUrl(ctx, fullUrl);
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
          }

          // Live OTP Card
          if ((this.cur().otpSecret ?? '').length > 0) {
            this.DetailOtpCard()
          }

          // Notes Card (non-note types)
          if (this.cur().type !== 'note' && (this.cur().notes ?? '').length > 0) {
            Column({ space: 6 }) {
              Row() {
                Text(t('备注')).fontSize(12).fontColor(this.p().fgMain).opacity(0.55)
                Button(t('复制'))
                  .height(26)
                  .padding({ left: 11, right: 11 })
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .borderRadius(13)
                  .backgroundColor(this.p().brandSoft)
                  .fontColor(this.p().brand)
                  .onClick(() => {
                    SecurityService.copySensitive(this.cur().notes ?? '');
                    vaultStore.showToast(t('已复制备忘'));
                  })
              }.width('100%').justifyContent(FlexAlign.SpaceBetween).alignItems(VerticalAlign.Center)

              Text(this.cur().notes ?? '').fontSize(13.5).lineHeight(20).fontColor(this.p().fgMain)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
          }

          // Custom Fields Card (desktop / KDBX imported custom fields)
          if (this.customFieldKeys().length > 0) {
            Column({ space: 12 }) {
              Text(t('自定义字段'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().fgMain)
                .opacity(0.55)
                .width('100%')

              ForEach(this.customFieldKeys(), (cfKey: string) => {
                this.IdentityFieldRow(
                  cfKey,
                  () => (this.cur().customFields ?? {})[cfKey] ?? '',
                  t('已复制')
                )
              }, (cfKey: string) => cfKey)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
          }

          // Password History
          if ((this.cur().passwordHistory ?? []).length > 0) {
            Column() {
              Text(t('历史密码'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().fgMain)
                .opacity(0.6)
                .width('100%')
                .padding({ left: 16, right: 16, top: 12, bottom: 10 })

              ForEach(this.cur().passwordHistory ?? [], (h: PasswordHistoryEntry, idx: number) => {
                Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16, right: 16 })
                Row({ space: 8 }) {
                  Column({ space: 2 }) {
                    if (this.revealedHistIdx === idx) {
                      Text() {
                        ForEach(
                          colorizePasswordSegments(h.password, vaultStore.theme === 'dark'),
                          (seg: ColoredCharSegment) => {
                            Span(seg.text)
                              .fontColor(seg.color)
                              .fontSize(13)
                              .fontFamily('monospace')
                          },
                          (seg: ColoredCharSegment, sIdx: number) => `${sIdx}_${seg.text}_${seg.color}`
                        )
                      }
                      .width('100%')
                    } else {
                      Text('••••••••••••')
                        .fontSize(13)
                        .fontFamily('monospace')
                        .fontColor(this.p().fgMain)
                        .opacity(0.75)
                    }
                    Text(h.changedAt).fontSize(11).fontColor(this.p().fgMain).opacity(0.5)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  Row({ space: 10 }) {
                    Stack() {
                      SymbolGlyph(
                        this.revealedHistIdx === idx ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye')
                      )
                        .fontSize(14)
                        .fontColor([this.p().fgMain])
                        .opacity(0.65)
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor(this.p().bgSub)
                    .onClick(() => {
                      this.revealedHistIdx = this.revealedHistIdx === idx ? -1 : idx;
                    })
                    Text(t('复制'))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        SecurityService.copySensitive(h.password);
                        vaultStore.showToast(t('已复制密码'));
                      })
                    Text(t('恢复'))
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.p().brand)
                      .onClick(() => {
                        this.revealedHistIdx = -1;
                        vaultStore.restorePasswordFromHistory(this.cur().id, h.password);
                        vaultStore.showToast(t('已恢复该历史密码'));
                      })
                  }.alignItems(VerticalAlign.Center)
                }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 }).alignItems(VerticalAlign.Center)
              }, (h: PasswordHistoryEntry, idx: number) => `${idx}_${h.changedAt}_${h.password}`)
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor(this.p().bgCard)
            .border({ width: 0.8, color: this.p().border })
          }
        }
        .padding({ left: 16, right: 16, top: 14, bottom: SecurityService.sheetBottomPad(20) })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.p().bgPage)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .bindSheet($$this.showMoreSheet, this.MoreActionSheet(), {
      detents: [SheetSize.FIT_CONTENT],
      dragBar: true,
      showClose: false,
      backgroundColor: this.p().bgPage,
      onDisappear: () => {
        this.showMoreSheet = false;
      },
    })
  }

  @Builder
  IdentityFieldRow(label: string, getValue: () => string, toastMsg: string = t('已复制')) {
    Column({ space: 3 }) {
      Text(label).fontSize(12).fontColor(this.p().fgMain).opacity(0.55)
      Row({ space: 12 }) {
        Text(getValue())
          .fontSize(13.5)
          .fontColor(this.p().fgMain)
          .wordBreak(WordBreak.BREAK_ALL)
          .layoutWeight(1)
        Button(t('复制'))
          .height(26)
          .padding({ left: 11, right: 11 })
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .borderRadius(13)
          .backgroundColor(this.p().brandSoft)
          .fontColor(this.p().brand)
          .onClick(() => {
            const val = getValue();
            if (val.length === 0) {
              return;
            }
            SecurityService.copySensitive(val);
            vaultStore.showToast(toastMsg);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DetailOtpCard() {
    Column({ space: 6 }) {
      Text(t('两步动态验证码'))
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.p().brand)

      Row({ space: 10 }) {
        Text(this.liveTotp(this.cur().otpSecret ?? '').fmt)
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontFamily('monospace')
          .fontColor(this.liveTotp(this.cur().otpSecret ?? '').rem <= 5 ? this.p().danger : this.p().fgMain)
          .maxLines(1)
          .layoutWeight(1)

        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            Progress({
              value: this.liveTotp(this.cur().otpSecret ?? '').rem,
              total: this.liveTotp(this.cur().otpSecret ?? '').period,
              type: ProgressType.Ring,
            })
              .width(30)
              .height(30)
              .color(this.liveTotp(this.cur().otpSecret ?? '').rem <= 5 ? this.p().danger : this.p().brand)
              .backgroundColor(this.p().bgSub)
              .style({ strokeWidth: 2.5 })
            Text(`${this.liveTotp(this.cur().otpSecret ?? '').rem}`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.liveTotp(this.cur().otpSecret ?? '').rem <= 5 ? this.p().danger : this.p().brand)
          }
          .width(30)
          .height(30)

          Button(t('复制'))
            .height(30)
            .padding({ left: 14, right: 14 })
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .borderRadius(15)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .onClick(() => {
              const raw = this.liveTotp(this.cur().otpSecret ?? '').raw;
              if (raw.length === 0) {
                vaultStore.showToast(t('密钥无效'), true);
                return;
              }
              SecurityService.copySensitive(raw);
              vaultStore.showToast(t('已复制验证码'));
            })
        }.alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .borderRadius(16)
    .backgroundColor(this.p().bgCard)
    .border({ width: 1, color: this.p().border })
  }
}

@ComponentV2
export struct EditCredentialSheet {
  @Param editItem: VaultItem | null = null;
  @Param onClose: () => void = () => {};
  @Param onSaved: (saved: VaultItem) => void = () => {};

  @Local efType: ItemType = 'login';
  @Local efTitle: string = '';
  @Local efFolder: string = DEFAULT_FOLDER;
  @Local efUser: string = '';
  @Local efPass: string = '';
  @Local efShowPass: boolean = false;
  @Local efUrl: string = '';
  @Local efOtp: string = '';
  @Local efCardName: string = '';
  @Local efCardNo: string = '';
  @Local efCardExp: string = '';
  @Local efCardCvv: string = '';
  @Local efShowCvv: boolean = false;
  @Local efIdName: string = '';
  @Local efIdEmail: string = '';
  @Local efIdPhone: string = '';
  @Local efIdAddr: string = '';
  @Local efNotes: string = '';
  @Local efExpiresAt: string = '';
  @Local efCustomRows: CustomFieldDraft[] = [];

  @Local showQuickGen: boolean = false;
  @Local quickGenPwd: string = '';

  aboutToAppear(): void {
    const it = this.editItem;
    this.efType = it ? it.type : 'login';
    this.efTitle = it ? it.title : '';
    this.efFolder = it
      ? normalizeFolderName(it.folder)
      : (vaultStore.activeFolder !== ALL_FOLDER_FILTER ? normalizeFolderName(vaultStore.activeFolder) : DEFAULT_FOLDER);
    this.efUser = it?.username ?? '';
    this.efPass = it?.password ?? '';
    this.efShowPass = it === null;
    this.efUrl = it?.url ?? '';
    this.efOtp = it?.otpSecret ?? '';
    this.efCardName = it?.cardName ?? '';
    this.efCardNo = it?.cardNumber ?? '';
    this.efCardExp = it?.cardExpiry ?? '';
    this.efCardCvv = it?.cardCvv ?? '';
    this.efShowCvv = it === null;
    this.efIdName = it?.identityName ?? '';
    this.efIdEmail = it?.identityEmail ?? '';
    this.efIdPhone = it?.identityPhone ?? '';
    this.efIdAddr = it?.identityAddress ?? '';
    this.efNotes = it?.notes ?? '';
    this.efExpiresAt = it?.expiresAt ?? '';
    const rows: CustomFieldDraft[] = [];
    if (it && it.customFields) {
      const keys = Object.keys(it.customFields);
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        rows.push({ id: `cf_${i}_${Date.now()}`, key: k, value: it.customFields[k] ?? '' });
      }
    }
    this.efCustomRows = rows;
  }

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private segIndex(): number {
    for (let i = 0; i < TYPE_OPTIONS.length; i++) {
      if (TYPE_OPTIONS[i].type === this.efType) {
        return i;
      }
    }
    return 0;
  }

  private titlePlaceholder(): string {
    if (this.efType === 'card') {
      return t('例如：招商银行信用卡');
    }
    if (this.efType === 'note') {
      return t('例如：服务器恢复秘钥');
    }
    if (this.efType === 'identity') {
      return t('例如：个人常用身份');
    }
    return t('例如：GitHub、微信');
  }

  private folderChoices(): string[] {
    return [DEFAULT_FOLDER, ...vaultStore.folders];
  }

  private regenQuickPwd(): void {
    try {
      this.quickGenPwd = RustCoreBridge.generatePassword(18, true, true, true, true, true);
    } catch (_) {
      this.quickGenPwd = '';
    }
  }

  private async scanOtpForEdit(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const raw = await SecurityService.scanQrCode(ctx);
    if (!raw) {
      return;
    }
    try {
      const parsed = RustCoreBridge.parseOtpauthUri(raw);
      this.efOtp = parsed.secret;
      vaultStore.showToast(t('已识别并填入两步验证密钥'));
    } catch (_) {
      vaultStore.showToast(t('无法识别该二维码，请扫描有效的两步验证二维码'), true);
    }
  }

  private pickExpiresDate(): void {
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    let startDate = todayStart;
    let endDate = new Date(now.getFullYear() + 30, 11, 31);
    let initial = todayStart;

    if (this.efExpiresAt.length >= 10) {
      const parts = this.efExpiresAt.slice(0, 10).split('-');
      if (parts.length === 3) {
        const y = parseInt(parts[0], 10);
        const m = parseInt(parts[1], 10);
        const d = parseInt(parts[2], 10);
        if (!Number.isNaN(y) && !Number.isNaN(m) && !Number.isNaN(d)) {
          const existing = new Date(y, m - 1, d);
          initial = existing;
          if (existing.getTime() < startDate.getTime()) {
            startDate = existing;
          }
          if (existing.getTime() > endDate.getTime()) {
            endDate = existing;
          }
        }
      }
    }

    this.getUIContext().showDatePickerDialog({
      start: startDate,
      end: endDate,
      selected: initial,
      onDateAccept: (val: Date) => {
        const y = val.getFullYear();
        const m = `${val.getMonth() + 1}`.padStart(2, '0');
        const d = `${val.getDate()}`.padStart(2, '0');
        this.efExpiresAt = `${y}-${m}-${d}`;
      },
    });
  }

  private addCustomFieldRow(): void {
    this.efCustomRows = [
      ...this.efCustomRows,
      { id: `cf_${Date.now()}_${this.efCustomRows.length}`, key: '', value: '' },
    ];
  }

  private setCustomFieldKey(rowId: string, nextKey: string): void {
    const next: CustomFieldDraft[] = [];
    for (let i = 0; i < this.efCustomRows.length; i++) {
      const r = this.efCustomRows[i];
      if (r.id === rowId) {
        next.push({ id: r.id, key: nextKey, value: r.value });
      } else {
        next.push(r);
      }
    }
    this.efCustomRows = next;
  }

  private setCustomFieldValue(rowId: string, nextVal: string): void {
    const next: CustomFieldDraft[] = [];
    for (let i = 0; i < this.efCustomRows.length; i++) {
      const r = this.efCustomRows[i];
      if (r.id === rowId) {
        next.push({ id: r.id, key: r.key, value: nextVal });
      } else {
        next.push(r);
      }
    }
    this.efCustomRows = next;
  }

  private removeCustomFieldRow(rowId: string): void {
    this.efCustomRows = this.efCustomRows.filter((r: CustomFieldDraft) => r.id !== rowId);
  }

  private handleSave(): void {
    if (this.efTitle.trim().length === 0) {
      vaultStore.showToast(t('请填写标题'), true);
      return;
    }
    if (this.efType === 'login' &&
      this.efUser.trim().length === 0 &&
      this.efPass.length === 0 &&
      this.efUrl.trim().length === 0 &&
      this.efOtp.trim().length === 0) {
      vaultStore.showToast(t('请至少填写账号、密码或网址中的一项'), true);
      return;
    }
    if (this.efType === 'card' && this.efCardNo.trim().length === 0) {
      vaultStore.showToast(t('请填写卡号'), true);
      return;
    }
    if (this.efType === 'note' && this.efNotes.trim().length === 0) {
      vaultStore.showToast(t('请填写加密备忘正文'), true);
      return;
    }
    if (this.efType === 'identity' &&
      this.efIdName.trim().length === 0 &&
      this.efIdEmail.trim().length === 0 &&
      this.efIdPhone.trim().length === 0 &&
      this.efIdAddr.trim().length === 0) {
      vaultStore.showToast(t('请至少填写一项身份信息'), true);
      return;
    }
    let normalizedOtp = this.efOtp.trim();
    if (this.efType === 'login' && normalizedOtp.length > 0) {
      try {
        const lowerOtp = normalizedOtp.toLowerCase();
        if (lowerOtp.startsWith('otpauth://') || lowerOtp.startsWith('steam://')) {
          const parsed = RustCoreBridge.parseOtpauthUri(normalizedOtp);
          normalizedOtp = parsed.secret.trim();
          this.efOtp = normalizedOtp;
        }
        RustCoreBridge.generateTotp(normalizedOtp);
      } catch (_) {
        vaultStore.showToast(t('两步验证密钥格式无效，请检查后重试'), true);
        return;
      }
    }
    const editingId = this.editItem ? this.editItem.id : '';
    const cfMap: Record<string, string> = {};
    for (let i = 0; i < this.efCustomRows.length; i++) {
      const rk = this.efCustomRows[i].key.trim();
      const rv = this.efCustomRows[i].value;
      if (rk.length === 0 && rv.trim().length === 0) {
        continue;
      }
      if (rk.length === 0 || rv.trim().length === 0) {
        vaultStore.showToast(t('请完整填写自定义字段的名称和值'), true);
        return;
      }
      if (cfMap[rk] !== undefined) {
        vaultStore.showToast(t('自定义字段名称不能重复'), true);
        return;
      }
      cfMap[rk] = rv;
    }
    const draft: VaultItem = {
      id: editingId || `item_${Date.now()}`,
      type: this.efType,
      title: this.efTitle.trim(),
      folder: normalizeFolderName(this.efFolder),
      username: this.efUser,
      password: this.efPass,
      url: this.efUrl,
      otpSecret: normalizedOtp,
      cardName: this.efCardName,
      cardNumber: this.efCardNo,
      cardExpiry: this.efCardExp,
      cardCvv: this.efCardCvv,
      identityName: this.efIdName,
      identityEmail: this.efIdEmail,
      identityPhone: this.efIdPhone,
      identityAddress: this.efIdAddr,
      notes: this.efNotes,
      expiresAt: this.efExpiresAt.trim(),
      customFields: cfMap,
      updatedAt: '',
    };
    const saved = vaultStore.upsertItem(draft, editingId);
    vaultStore.showToast(t('已加密保存'));
    this.onSaved(saved);
  }

  @Builder
  QuickGenInlineModal() {
    Stack({ alignContent: Alignment.Center }) {
      Column({ space: 14 }) {
        Row() {
          Text(t('快速生成密码'))
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.p().fgMain)
          Text(t('换一个'))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().brand)
            .onClick(() => {
              this.regenQuickPwd();
            })
        }.width('100%').justifyContent(FlexAlign.SpaceBetween)

        Row() {
          Text() {
            ForEach(
              colorizePasswordSegments(this.quickGenPwd, vaultStore.theme === 'dark'),
              (seg: ColoredCharSegment) => {
                Span(seg.text).fontColor(seg.color).fontSize(15).fontFamily('monospace')
              },
              (seg: ColoredCharSegment, idx: number) => `${idx}_${seg.text}_${seg.color}`
            )
          }
          .width('100%')
          .lineHeight(22)
          .wordBreak(WordBreak.BREAK_ALL)
        }
        .width('100%')
        .padding(16)
        .borderRadius(14)
        .backgroundColor(vaultStore.theme === 'dark' ? '#0B0F19' : this.p().bgSub)
        .border({ width: 0.8, color: this.p().border })

        Row({ space: 10 }) {
          Button(t('取消'), { type: ButtonType.Normal })
            .layoutWeight(1)
            .height(42)
            .borderRadius(12)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().bgSub)
            .fontColor(this.p().fgMain)
            .border({ width: 0.8, color: this.p().border, radius: 12 })
            .onClick(() => {
              this.showQuickGen = false;
            })
          Button(t('使用此密码'), { type: ButtonType.Normal })
            .layoutWeight(1)
            .height(42)
            .borderRadius(12)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.p().brand)
            .fontColor('#FFFFFF')
            .onClick(() => {
              if (this.quickGenPwd.length === 0) {
                return;
              }
              this.efPass = this.quickGenPwd;
              this.showQuickGen = false;
              vaultStore.showToast(t('已填入生成的随机密码'));
            })
        }.width('100%')
      }
      .width('88%')
      .constraintSize({ maxWidth: 340 })
      .padding(18)
      .borderRadius(20)
      .backgroundColor(this.p().bgCard)
      .border({ width: 0.8, color: this.p().border })
      .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
      .onClick(() => {
        // Consume tap inside modal card
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#66000000')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onClick(() => {
      this.showQuickGen = false;
    })
  }

  @Builder
  FormInputBox(
    label: string,
    placeholder: string,
    val: string,
    onValChange: (v: string) => void,
    isMono: boolean = false,
    isPassword: boolean = false,
    inputType: InputType = InputType.Normal
  ) {
    Column({ space: 6 }) {
      Text(label)
        .fontSize(12)
        .fontColor(this.p().fgMain)
        .opacity(0.6)
        .padding({ left: 4 })
        .width('100%')
      Row() {
        TextInput({ placeholder: placeholder, text: val })
          .type(isPassword ? InputType.Password : inputType)
          .showPasswordIcon(false)
          .fontSize(14)
          .fontFamily(isMono && val.length > 0 ? 'monospace' : '')
          .fontColor(this.p().fgMain)
          .placeholderColor(this.p().placeholder)
          .placeholderFont({ size: 14 })
          .padding({ left: 0, right: 0 })
          .backgroundColor(Color.Transparent)
          .width('100%')
          .height('100%')
          .onChange((v: string) => {
            onValChange(v);
          })
      }
      .width('100%')
      .height(46)
      .padding({ left: 14, right: 14 })
      .borderRadius(12)
      .backgroundColor(this.p().bgCard)
      .border({ width: 1, color: this.p().border })
    }
  }

  build() {
    Stack() {
      Column() {
        // Sheet Header
      Stack({ alignContent: Alignment.Center }) {
        Text(this.editItem ? t('编辑凭证') : t('新建凭证'))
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
          Text(t('保存'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().brand)
            .onClick(() => {
              this.handleSave();
            })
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
        Column({ space: 12 }) {
          // Segmented Control with Animated Sliding Thumb (~180ms)
          Stack({ alignContent: Alignment.Start }) {
            // Sliding thumb (25% width)
            Row()
              .width('25%')
              .height(30)
              .borderRadius(9)
              .backgroundColor(this.p().segThumb)
              .shadow({ radius: 4, color: '#14000000', offsetY: 1 })
              .translate({ x: `${this.segIndex() * 100}%` })
              .animation({ duration: 180, curve: Curve.EaseInOut })

            Row() {
              ForEach(TYPE_OPTIONS, (opt: ItemTypeOption) => {
                Text(t(opt.label))
                  .layoutWeight(1)
                  .height(30)
                  .textAlign(TextAlign.Center)
                  .fontSize(12)
                  .fontWeight(this.efType === opt.type ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.efType === opt.type ? this.p().segThumbText : this.p().fgMain)
                  .opacity(this.efType === opt.type ? 1 : 0.65)
                  .onClick(() => {
                    this.efType = opt.type;
                  })
              })
            }
            .width('100%')
            .height(30)
          }
          .width('100%')
          .height(36)
          .padding(3)
          .borderRadius(12)
          .backgroundColor(this.p().segTrack)

          // Title (inline so placeholder reacts to efType changes)
          Column({ space: 6 }) {
            Text(t('标题 *'))
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
              .padding({ left: 4 })
              .width('100%')
            Row() {
              TextInput({ placeholder: this.titlePlaceholder(), text: this.efTitle })
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height('100%')
                .onChange((v: string) => {
                  this.efTitle = v;
                })
            }
            .width('100%')
            .height(46)
            .padding({ left: 14, right: 14 })
            .borderRadius(12)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })
          }

          // Folder Chips
          Column({ space: 6 }) {
            Text(t('文件夹'))
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
              .padding({ left: 4 })
              .width('100%')

            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.folderChoices(), (f: string) => {
                  Text(f === DEFAULT_FOLDER ? t('默认') : f)
                    .fontSize(11)
                    .fontWeight(this.efFolder === f ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.efFolder === f ? this.p().brand : this.p().fgMain)
                    .opacity(this.efFolder === f ? 1 : 0.7)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(10)
                    .backgroundColor(this.efFolder === f ? this.p().brandSoft : this.p().bgCard)
                    .border({
                      width: 1,
                      color: this.efFolder === f ? this.p().brand : this.p().border,
                    })
                    .onClick(() => {
                      this.efFolder = f;
                    })
                })
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .align(Alignment.Start)
            .width('100%')
          }

          // Type-specific fields (stable minHeight to prevent jumpy sheet)
          Column({ space: 12 }) {
            if (this.efType === 'login') {
              this.FormInputBox(
                t('账号 / 邮箱'),
                t('输入登录账号或邮箱'),
                this.efUser,
                (v: string) => {
                  this.efUser = v;
                }
              )

              // Password with Quick Gen + Eye toggle
              Column({ space: 6 }) {
                Row() {
                  Text(t('密码')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
                  Text(t('生成强密码'))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.p().brand)
                    .onClick(() => {
                      this.regenQuickPwd();
                      this.showQuickGen = true;
                    })
                }.width('100%').padding({ left: 4, right: 4 }).justifyContent(FlexAlign.SpaceBetween)

                Row({ space: 6 }) {
                  TextInput({ placeholder: t('输入登录密码'), text: this.efPass })
                    .type(this.efShowPass ? InputType.Normal : InputType.Password)
                    .showPasswordIcon(false)
                    .fontSize(14)
                    .fontFamily(this.efPass.length > 0 ? 'monospace' : '')
                    .fontColor(this.p().fgMain)
                    .placeholderColor(this.p().placeholder)
                    .placeholderFont({ size: 14 })
                    .padding({ left: 0, right: 0 })
                    .backgroundColor(Color.Transparent)
                    .layoutWeight(1)
                    .height('100%')
                    .onChange((v: string) => {
                      this.efPass = v;
                    })
                  SymbolGlyph(this.efShowPass ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                    .fontSize(17)
                    .fontColor([this.p().fgMain])
                    .opacity(0.5)
                    .padding({ left: 6, right: 4 })
                    .onClick(() => {
                      this.efShowPass = !this.efShowPass;
                    })
                }
                .width('100%')
                .height(46)
                .padding({ left: 14, right: 12 })
                .borderRadius(12)
                .backgroundColor(this.p().bgCard)
                .border({ width: 1, color: this.p().border })
              }

              this.FormInputBox(t('网址 / 域名（可选）'), 'https://...', this.efUrl, (v: string) => {
                this.efUrl = v;
              }, false, false, InputType.URL)

              // 2FA Secret with QR scan link
              Column({ space: 6 }) {
                Row() {
                  Text(t('两步验证密钥（可选）')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6)
                  Text(t('相机扫码'))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.p().brand)
                    .onClick(() => {
                      this.scanOtpForEdit();
                    })
                }.width('100%').padding({ left: 4, right: 4 }).justifyContent(FlexAlign.SpaceBetween)

                Row() {
                  TextInput({ placeholder: t('输入两步验证密钥'), text: this.efOtp })
                    .fontSize(14)
                    .fontFamily(this.efOtp.length > 0 ? 'monospace' : '')
                    .fontColor(this.p().fgMain)
                    .placeholderColor(this.p().placeholder)
                    .placeholderFont({ size: 14 })
                    .padding({ left: 0, right: 0 })
                    .backgroundColor(Color.Transparent)
                    .width('100%')
                    .height('100%')
                    .onChange((v: string) => {
                      this.efOtp = v;
                    })
                }
                .width('100%')
                .height(46)
                .padding({ left: 14, right: 14 })
                .borderRadius(12)
                .backgroundColor(this.p().bgCard)
                .border({ width: 1, color: this.p().border })
              }
            } else if (this.efType === 'card') {
              this.FormInputBox(
                t('持卡人姓名'),
                t('卡片上的姓名拼音或中文'),
                this.efCardName,
                (v: string) => {
                  this.efCardName = v;
                }
              )
              this.FormInputBox(
                t('卡号 *'),
                t('输入银行卡号'),
                this.efCardNo,
                (v: string) => {
                  this.efCardNo = v;
                },
                true
              )
              Row({ space: 10 }) {
                Column({ space: 6 }) {
                  Text(t('有效期')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
                  Row() {
                    TextInput({ placeholder: 'MM/YY', text: this.efCardExp })
                      .fontSize(14)
                      .fontFamily(this.efCardExp.length > 0 ? 'monospace' : '')
                      .fontColor(this.p().fgMain)
                      .placeholderColor(this.p().placeholder)
                      .placeholderFont({ size: 14 })
                      .padding({ left: 0, right: 0 })
                      .backgroundColor(Color.Transparent)
                      .width('100%')
                      .height('100%')
                      .onChange((v: string) => {
                        this.efCardExp = v;
                      })
                  }
                  .width('100%').height(46).padding({ left: 14, right: 14 })
                  .borderRadius(12).backgroundColor(this.p().bgCard)
                  .border({ width: 1, color: this.p().border })
                }.layoutWeight(1)

                Column({ space: 6 }) {
                  Text(t('安全码 CVV')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
                  Row({ space: 4 }) {
                    TextInput({ placeholder: t('3-4 位数字'), text: this.efCardCvv })
                      .type(this.efShowCvv ? InputType.Number : InputType.NUMBER_PASSWORD)
                      .showPasswordIcon(false)
                      .fontSize(14)
                      .fontFamily(this.efCardCvv.length > 0 ? 'monospace' : '')
                      .fontColor(this.p().fgMain)
                      .placeholderColor(this.p().placeholder)
                      .placeholderFont({ size: 14 })
                      .padding({ left: 0, right: 0 })
                      .backgroundColor(Color.Transparent)
                      .layoutWeight(1)
                      .height('100%')
                      .onChange((v: string) => {
                        this.efCardCvv = v;
                      })
                    SymbolGlyph(this.efShowCvv ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                      .fontSize(16)
                      .fontColor([this.p().fgMain])
                      .opacity(0.5)
                      .padding({ left: 4, right: 2 })
                      .onClick(() => {
                        this.efShowCvv = !this.efShowCvv;
                      })
                  }
                  .width('100%').height(46).padding({ left: 14, right: 10 })
                  .borderRadius(12).backgroundColor(this.p().bgCard)
                  .border({ width: 1, color: this.p().border })
                }.layoutWeight(1)
              }.width('100%')
            } else if (this.efType === 'note') {
              this.NotesTextarea(
                t('加密备忘正文 *'),
                t('输入需要加密保存的文本、助记信息或密钥片段...'),
                112,
                220
              )
            } else {
              this.FormInputBox(
                t('姓名'),
                t('真实姓名或常用昵称'),
                this.efIdName,
                (v: string) => {
                  this.efIdName = v;
                }
              )
              this.FormInputBox(t('邮箱'), 'name@example.com', this.efIdEmail, (v: string) => {
                this.efIdEmail = v;
              }, false, false, InputType.Email)
              this.FormInputBox(
                t('手机号'),
                t('手机号码'),
                this.efIdPhone,
                (v: string) => {
                  this.efIdPhone = v;
                },
                true,
                false,
                InputType.PhoneNumber
              )
              this.FormInputBox(
                t('地址 / 证件信息'),
                t('居住地址、身份证号或密保问题'),
                this.efIdAddr,
                (v: string) => {
                  this.efIdAddr = v;
                }
              )
            }
          }
          .width('100%')

          // Expiration Date (Optional, aligned with Desktop)
          Column({ space: 6 }) {
            Text(t('到期日（可选）'))
              .fontSize(12)
              .fontColor(this.p().fgMain)
              .opacity(0.6)
              .padding({ left: 4 })
              .width('100%')

            Row({ space: 8 }) {
              Text(this.efExpiresAt.length > 0 ? this.efExpiresAt : t('选择到期日期'))
                .fontSize(14)
                .fontFamily(this.efExpiresAt.length > 0 ? 'monospace' : '')
                .fontColor(this.efExpiresAt.length > 0 ? this.p().fgMain : this.p().placeholder)
                .layoutWeight(1)

              if (this.efExpiresAt.length > 0) {
                SymbolGlyph($r('sys.symbol.xmark_circle'))
                  .fontSize(16)
                  .fontColor([this.p().fgMain])
                  .opacity(0.45)
                  .padding(4)
                  .onClick(() => {
                    this.efExpiresAt = '';
                  })
              } else {
                Text('›')
                  .fontSize(18)
                  .fontColor(this.p().fgMain)
                  .opacity(0.35)
              }
            }
            .width('100%')
            .height(46)
            .padding({ left: 14, right: 14 })
            .borderRadius(12)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.pickExpiresDate();
            })
          }

          // Custom Fields (Optional, unified full-width card matching all inputs)
          Column({ space: 6 }) {
            Row() {
              Text(t('自定义字段（可选）'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.6)
              if (this.efCustomRows.length > 0) {
                Text(t('+ 添加字段'))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().brand)
                  .onClick(() => {
                    this.addCustomFieldRow();
                  })
              }
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
            .justifyContent(FlexAlign.SpaceBetween)

            if (this.efCustomRows.length === 0) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(13)
                  .fontColor([this.p().brand])
                Text(t('添加自定义字段'))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().brand)
              }
              .width('100%')
              .height(44)
              .borderRadius(12)
              .backgroundColor(this.p().bgCard)
              .border({
                width: 1,
                color: this.p().border,
                style: BorderStyle.Dashed,
                radius: 12,
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.addCustomFieldRow();
              })
            } else {
              Column({ space: 8 }) {
                ForEach(this.efCustomRows, (row: CustomFieldDraft) => {
                  Row({ space: 8 }) {
                    TextInput({ placeholder: t('字段名'), text: row.key })
                      .fontSize(14)
                      .fontColor(this.p().fgMain)
                      .placeholderColor(this.p().placeholder)
                      .placeholderFont({ size: 13.5 })
                      .padding({ left: 0, right: 0 })
                      .backgroundColor(Color.Transparent)
                      .width('35%')
                      .height('100%')
                      .onChange((v: string) => {
                        this.setCustomFieldKey(row.id, v);
                      })

                    Row()
                      .width(0.8)
                      .height(18)
                      .backgroundColor(this.p().divider)

                    TextInput({ placeholder: t('字段值'), text: row.value })
                      .fontSize(14)
                      .fontColor(this.p().fgMain)
                      .placeholderColor(this.p().placeholder)
                      .placeholderFont({ size: 13.5 })
                      .padding({ left: 0, right: 0 })
                      .backgroundColor(Color.Transparent)
                      .layoutWeight(1)
                      .height('100%')
                      .onChange((v: string) => {
                        this.setCustomFieldValue(row.id, v);
                      })

                    SymbolGlyph($r('sys.symbol.xmark_circle'))
                      .fontSize(16)
                      .fontColor([this.p().fgMain])
                      .opacity(0.4)
                      .padding({ left: 2 })
                      .onClick(() => {
                        this.removeCustomFieldRow(row.id);
                      })
                  }
                  .width('100%')
                  .height(46)
                  .padding({ left: 14, right: 12 })
                  .borderRadius(12)
                  .backgroundColor(this.p().bgCard)
                  .border({ width: 1, color: this.p().border })
                  .alignItems(VerticalAlign.Center)
                }, (row: CustomFieldDraft) => row.id)
              }
              .width('100%')
            }
          }

          // Notes at the very bottom for non-note types (clean short-fields -> long-text flow)
          if (this.efType !== 'note') {
            this.NotesTextarea(t('备注（可选）'), t('补充安全提示或恢复说明...'), 84, 160)
          }
        }
        .padding({ left: 16, right: 16, top: 16, bottom: 16 })
      }
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.p().bgPage)

      if (this.showQuickGen) {
        this.QuickGenInlineModal()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.p().bgPage)
  }

  @Builder
  NotesTextarea(label: string, placeholder: string, minH: number, maxH: number) {
    Column({ space: 6 }) {
      Text(label)
        .fontSize(12)
        .fontColor(this.p().fgMain)
        .opacity(0.6)
        .padding({ left: 4 })
        .width('100%')
      TextArea({ placeholder: placeholder, text: this.efNotes })
        .fontSize(14)
        .fontColor(this.p().fgMain)
        .placeholderColor(this.p().placeholder)
        .placeholderFont({ size: 14 })
        .backgroundColor(this.p().bgCard)
        .borderRadius(12)
        .border({ width: 1, color: this.p().border })
        .constraintSize({ minHeight: minH, maxHeight: maxH })
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .onChange((v: string) => {
          this.efNotes = v;
        })
    }
  }
}

@ComponentV2
export struct FolderManagerSheet {
  @Param onClose: () => void = () => {};
  @Param onRequestConfirm: (req: ConfirmDialogRequest) => void = () => {};
  @Local newFolderInput: string = '';

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private totalActiveCount(): number {
    let c = 0;
    for (let i = 0; i < vaultStore.items.length; i++) {
      if (!vaultStore.items[i].deletedAt) {
        c += 1;
      }
    }
    return c;
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Text(t('文件夹管理'))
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
          Text(t('完成'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().brand)
            .onClick(() => {
              this.onClose();
            })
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
          Row({ space: 8 }) {
            Row() {
              TextInput({ placeholder: t('输入新文件夹名称...'), text: this.newFolderInput })
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height('100%')
                .onChange((v: string) => {
                  this.newFolderInput = v;
                })
            }
            .layoutWeight(1)
            .height(46)
            .padding({ left: 14, right: 14 })
            .borderRadius(12)
            .backgroundColor(this.p().bgCard)
            .border({ width: 1, color: this.p().border })

            Button(t('新建'), { type: ButtonType.Normal })
              .height(46)
              .padding({ left: 16, right: 16 })
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .borderRadius(12)
              .backgroundColor(this.p().brand)
              .fontColor('#FFFFFF')
              .onClick(() => {
                if (vaultStore.addCustomFolder(this.newFolderInput)) {
                  this.newFolderInput = '';
                }
              })
          }.width('100%')

          Column() {
            // All credentials row
            Row() {
              Text(t('全部凭证'))
                .fontSize(14)
                .fontWeight(vaultStore.activeFolder === ALL_FOLDER_FILTER ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(vaultStore.activeFolder === ALL_FOLDER_FILTER ? this.p().brand : this.p().fgMain)
                .layoutWeight(1)
              Text(`${this.totalActiveCount()}`)
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.55)
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              vaultStore.activeFolder = ALL_FOLDER_FILTER;
              this.onClose();
            })

            Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })

            // Default folder row (not deletable)
            Row() {
              Text(t('默认'))
                .fontSize(14)
                .fontWeight(vaultStore.activeFolder === DEFAULT_FOLDER ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(vaultStore.activeFolder === DEFAULT_FOLDER ? this.p().brand : this.p().fgMain)
                .layoutWeight(1)
              Text(`${vaultStore.countItemsInFolder(DEFAULT_FOLDER)}`)
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.55)
            }
            .width('100%')
            .height(48)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              vaultStore.activeFolder = DEFAULT_FOLDER;
              this.onClose();
            })

            // Custom folders
            ForEach(vaultStore.folders, (f: string) => {
              Divider().strokeWidth(0.5).color(this.p().divider).margin({ left: 16 })
              Row({ space: 10 }) {
                Text(f)
                  .fontSize(14)
                  .fontWeight(vaultStore.activeFolder === f ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(vaultStore.activeFolder === f ? this.p().brand : this.p().fgMain)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .onClick(() => {
                    vaultStore.activeFolder = f;
                    this.onClose();
                  })
                Text(`${vaultStore.countItemsInFolder(f)}`)
                  .fontSize(12)
                  .fontColor(this.p().fgMain)
                  .opacity(0.55)
                Text(t('删除'))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.p().danger)
                  .padding({ left: 6, top: 4, bottom: 4 })
                  .onClick(() => {
                    const cnt = vaultStore.countItemsInFolder(f);
                    this.onRequestConfirm({
                      title: t('删除文件夹？'),
                      message: tf(
                        '该文件夹内的 {n} 条凭证将自动移入「默认」文件夹，不会丢失数据。',
                        '{n} credentials in this folder will be moved to "Default". No data will be lost.',
                        { 'n': cnt }
                      ),
                      confirmLabel: t('确认删除'),
                      isDanger: true,
                      onConfirm: () => {
                        vaultStore.deleteCustomFolder(f);
                      },
                    });
                  })
              }
              .width('100%')
              .height(48)
              .padding({ left: 16, right: 16 })
            }, (f: string) => f)
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor(this.p().bgCard)
          .border({ width: 1, color: this.p().border })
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
export struct TrashSheet {
  @Param onClose: () => void = () => {};
  @Param onRequestConfirm: (req: ConfirmDialogRequest) => void = () => {};

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private trashedItems(): VaultItem[] {
    return vaultStore.items.filter((i: VaultItem) => !!i.deletedAt);
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Text(`${t('回收站')} (${this.trashedItems().length})`)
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
          if (this.trashedItems().length > 0) {
            Text(t('清空'))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.p().danger)
              .onClick(() => {
                this.onRequestConfirm({
                  title: t('清空回收站？'),
                  message: t('回收站内所有凭证将被永久销毁且无法恢复。'),
                  confirmLabel: t('确认清空'),
                  isDanger: true,
                  onConfirm: () => {
                    vaultStore.emptyTrash();
                  },
                });
              })
          }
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
        Column({ space: 10 }) {
          if (this.trashedItems().length === 0) {
            Column({ space: 8 }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(20)
                  .fontColor([this.p().fgMain])
                  .opacity(0.45)
              }
              .width(44)
              .height(44)
              .borderRadius(22)
              .backgroundColor(this.p().bgCard)
              .border({ width: 0.8, color: this.p().border })

              Text(t('回收站为空'))
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.p().fgMain)
                .opacity(0.75)

              Text(t('移入回收站的凭证会保留 30 天，期间可随时恢复'))
                .fontSize(12)
                .fontColor(this.p().fgMain)
                .opacity(0.45)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
          } else {
            Text(t('移入回收站的凭证将在 30 天后自动彻底清理'))
              .fontSize(11.5)
              .fontColor(this.p().fgMain)
              .opacity(0.5)
              .width('100%')
              .padding({ left: 4, bottom: 2 })

            ForEach(this.trashedItems(), (item: VaultItem) => {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(item.title)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.p().fgMain)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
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
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)

                Button(t('恢复'))
                  .height(30)
                  .fontSize(12)
                  .borderRadius(10)
                  .backgroundColor(this.p().successSoft)
                  .fontColor(this.p().success)
                  .onClick(() => {
                    vaultStore.restoreFromTrash(item.id);
                  })
                Button(t('删除'))
                  .height(30)
                  .fontSize(12)
                  .borderRadius(10)
                  .backgroundColor(this.p().dangerSoft)
                  .fontColor(this.p().danger)
                  .onClick(() => {
                    this.onRequestConfirm({
                      title: tf('彻底删除「{name}」？', 'Permanently delete "{name}"?', { 'name': item.title }),
                      message: t('删除后将无法恢复，请确认不再需要此凭证。'),
                      confirmLabel: t('彻底删除'),
                      isDanger: true,
                      onConfirm: () => {
                        vaultStore.purgeItem(item.id);
                      },
                    });
                  })
              }
              .width('100%')
              .padding(14)
              .borderRadius(16)
              .backgroundColor(this.p().bgCard)
              .border({ width: 1, color: this.p().border })
            }, (item: VaultItem) => item.id)
          }
        }
        .width('100%')
        .constraintSize({ minHeight: this.trashedItems().length === 0 ? 0 : 168 })
        .padding({
          left: 16,
          right: 16,
          top: this.trashedItems().length === 0 ? 24 : 14,
          bottom: 16,
        })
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
export struct AddTotpSheet {
  @Param editTotp: StandaloneTotp | null = null;
  @Param onClose: () => void = () => {};
  @Param onBatchDetected: (batch: BatchTotpImportResult) => void = () => {};
  @Local mtIssuer: string = '';
  @Local mtAccount: string = '';
  @Local mtSecret: string = '';

  aboutToAppear(): void {
    if (this.editTotp) {
      this.mtIssuer = this.editTotp.issuer;
      this.mtAccount = this.editTotp.account;
      this.mtSecret = this.editTotp.secret;
    }
  }

  private p(): ThemePalette {
    return getPalette(vaultStore.theme);
  }

  private async scanStandaloneQr(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const raw = await SecurityService.scanQrCode(ctx);
    if (!raw) {
      return;
    }
    try {
      if (raw.trim().toLowerCase().startsWith('otpauth-migration://')) {
        const batch = RustCoreBridge.parseBatchTotpImport(raw.trim());
        this.onClose();
        this.onBatchDetected(batch);
        return;
      }
      const parsed = RustCoreBridge.parseOtpauthUri(raw);
      const ok = vaultStore.addStandaloneTotp(parsed.issuer, parsed.account, parsed.secret);
      if (ok) {
        vaultStore.showToast(t('已扫码添加动态令牌'));
        this.onClose();
      }
    } catch (_) {
      vaultStore.showToast(t('无法识别该二维码，请扫描有效的两步验证二维码'), true);
    }
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Text(this.editTotp ? t('编辑动态令牌') : t('添加动态令牌'))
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
          Text(t('保存'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.p().brand)
            .onClick(() => {
              let issuer = this.mtIssuer.trim();
              let account = this.mtAccount.trim();
              let secret = this.mtSecret.trim();
              const lowerSecret = secret.toLowerCase();
              if (lowerSecret.startsWith('otpauth://') || lowerSecret.startsWith('steam://')) {
                try {
                  const parsed = RustCoreBridge.parseOtpauthUri(secret);
                  secret = parsed.secret.trim();
                  if (issuer.length === 0 && parsed.issuer.trim().length > 0) {
                    issuer = parsed.issuer.trim();
                  }
                  if (account.length === 0 && parsed.account.trim().length > 0) {
                    account = parsed.account.trim();
                  }
                } catch (_) {
                  vaultStore.showToast(t('两步验证密钥格式无效，请检查后重试'), true);
                  return;
                }
              }
              if (issuer.length === 0 || secret.length === 0) {
                vaultStore.showToast(t('请填写服务名称和密钥'), true);
                return;
              }
              try {
                RustCoreBridge.generateTotp(secret);
              } catch (_) {
                vaultStore.showToast(t('两步验证密钥格式无效，请检查后重试'), true);
                return;
              }
              if (this.editTotp) {
                vaultStore.updateStandaloneTotp(this.editTotp.id, issuer, account, secret);
                vaultStore.showToast(t('已更新动态令牌'));
                this.onClose();
              } else {
                const ok = vaultStore.addStandaloneTotp(issuer, account, secret);
                if (ok) {
                  vaultStore.showToast(t('已添加动态令牌'));
                  this.onClose();
                }
              }
            })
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
          if (!this.editTotp) {
            // Gradient QR Scan Card
            Row({ space: 12 }) {
              Stack() {
                Circle({ width: 40, height: 40 }).fill('#26FFFFFF')
                SymbolGlyph($r('sys.symbol.line_viewfinder'))
                  .fontSize(18)
                  .fontColor(['#FFFFFF'])
              }
              Column({ space: 2 }) {
                Text(t('扫描二维码快速添加'))
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                Text(t('对准服务商二维码自动识别'))
                  .fontSize(12)
                  .fontColor('#FFFFFF')
                  .opacity(0.8)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(15)
                .fontColor(['#FFFFFF'])
                .opacity(0.85)
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .linearGradient({
              angle: 90,
              colors: [['#4F46E5', 0.0], ['#7C3AED', 1.0]],
            })
            .onClick(() => {
              this.scanStandaloneQr();
            })

            // Divider "手动输入密钥"
            Row({ space: 10 }) {
              Divider().layoutWeight(1).strokeWidth(0.5).color(this.p().border)
              Text(t('手动输入密钥'))
                .fontSize(11)
                .fontColor(this.p().fgMain)
                .opacity(0.5)
              Divider().layoutWeight(1).strokeWidth(0.5).color(this.p().border)
            }.width('100%').padding({ left: 8, right: 8 })
          }

          // 3 fields
          Column({ space: 6 }) {
            Text(t('服务 / 令牌名称 *')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
            Row() {
              TextInput({ placeholder: t('例如：GitHub、Steam、Apple'), text: this.mtIssuer })
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height('100%')
                .onChange((v: string) => {
                  this.mtIssuer = v;
                })
            }.width('100%').height(46).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })
          }

          Column({ space: 6 }) {
            Text(t('备注账号或说明（可选）')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
            Row() {
              TextInput({ placeholder: 'name@example.com', text: this.mtAccount })
                .fontSize(14)
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height('100%')
                .onChange((v: string) => {
                  this.mtAccount = v;
                })
            }.width('100%').height(46).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })
          }

          Column({ space: 6 }) {
            Text(t('动态密钥 *')).fontSize(12).fontColor(this.p().fgMain).opacity(0.6).padding({ left: 4 }).width('100%')
            Row() {
              TextInput({ placeholder: t('输入两步验证密钥或粘贴二维码链接'), text: this.mtSecret })
                .fontSize(14)
                .fontFamily(this.mtSecret.length > 0 ? 'monospace' : '')
                .fontColor(this.p().fgMain)
                .placeholderColor(this.p().placeholder)
                .placeholderFont({ size: 14 })
                .padding({ left: 0, right: 0 })
                .backgroundColor(Color.Transparent)
                .width('100%')
                .height('100%')
                .onChange((v: string) => {
                  this.mtSecret = v;
                })
            }.width('100%').height(46).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor(this.p().bgCard).border({ width: 1, color: this.p().border })
          }

          Text(t('适用于仅需动态验证码的场景；若需与账号密码绑定，可在「保险箱」内编辑配置。'))
            .fontSize(11)
            .lineHeight(17)
            .fontColor(this.p().fgMain)
            .opacity(0.5)
            .padding({ left: 4, right: 4 })
            .width('100%')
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
