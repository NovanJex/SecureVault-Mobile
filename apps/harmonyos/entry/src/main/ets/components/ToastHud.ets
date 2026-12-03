import { ComponentContent, UIContext } from '@kit.ArkUI';

export type ToastLevel = 'success' | 'warning' | 'error';

/**
 * Native mobile top pill Toast HUD (iOS Dynamic Island / HarmonyOS Live View style):
 * - Top center below status bar (never obscures bottom sheet buttons or keyboard)
 * - Deep charcoal frosted pill (#EB111827) · full rounded · subtle 1px light rim · soft shadow
 * - Crisp semantic leading icon (emerald / amber / rose) + pure white 13fp medium text
 * - Non-modal custom dialog so it always renders above bindSheet overlays
 */
class ToastParams {
  msg: string = '';
  level: ToastLevel = 'success';

  constructor(msg: string, level: ToastLevel) {
    this.msg = msg;
    this.level = level;
  }
}

function pillIconColor(level: ToastLevel): string {
  if (level === 'error') {
    return '#FB7185';
  }
  if (level === 'warning') {
    return '#FBBF24';
  }
  return '#34D399';
}

@Builder
function toastHudBuilder(params: ToastParams) {
  Row({ space: 8 }) {
    if (params.level === 'error') {
      SymbolGlyph($r('sys.symbol.xmark_circle'))
        .fontSize(16)
        .fontColor([pillIconColor(params.level)])
    } else if (params.level === 'warning') {
      SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
        .fontSize(16)
        .fontColor([pillIconColor(params.level)])
    } else {
      SymbolGlyph($r('sys.symbol.checkmark_circle'))
        .fontSize(16)
        .fontColor([pillIconColor(params.level)])
    }

    Text(params.msg)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .lineHeight(18)
      .fontColor('#FFFFFF')
      .maxLines(2)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .constraintSize({ maxWidth: 268 })
  }
  .padding({ left: 14, right: 16, top: 10, bottom: 10 })
  .borderRadius(999)
  .backgroundColor('#EB111827')
  .border({ width: 0.8, color: '#24FFFFFF' })
  .shadow({
    radius: 20,
    color: '#38000000',
    offsetX: 0,
    offsetY: 6,
  })
  .alignItems(VerticalAlign.Center)
}

export class ToastHud {
  private static uiContext: UIContext | null = null;
  private static content: ComponentContent<ToastParams> | null = null;
  private static timer: number = -1;

  static attach(ctx: UIContext): void {
    ToastHud.uiContext = ctx;
  }

  static isReady(): boolean {
    return ToastHud.uiContext !== null;
  }

  static show(msg: string, level: ToastLevel, _isDark: boolean = false): void {
    void _isDark;
    const ctx = ToastHud.uiContext;
    if (!ctx) {
      return;
    }
    const params = new ToastParams(msg, level);
    if (ToastHud.timer !== -1) {
      clearTimeout(ToastHud.timer);
      ToastHud.timer = -1;
    }
    const prev = ToastHud.content;
    if (prev) {
      ToastHud.content = null;
      ctx.getPromptAction().closeCustomDialog(prev).catch(() => {});
    }
    const next = new ComponentContent(ctx, wrapBuilder(toastHudBuilder), params);
    ToastHud.content = next;
    ctx.getPromptAction().openCustomDialog(next, {
      isModal: false,
      autoCancel: false,
      alignment: DialogAlignment.Top,
      offset: { dx: 0, dy: 52 },
      maskColor: Color.Transparent,
      transition: TransitionEffect.OPACITY.animation({ duration: 200 })
        .combine(TransitionEffect.translate({ y: -12 }))
        .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 })),
    }).catch(() => {
      if (ToastHud.content === next) {
        ToastHud.content = null;
      }
    });
    ToastHud.timer = setTimeout(() => {
      ToastHud.dismiss();
    }, 2300);
  }

  static dismiss(): void {
    const ctx = ToastHud.uiContext;
    const content = ToastHud.content;
    ToastHud.content = null;
    ToastHud.timer = -1;
    if (ctx && content) {
      ctx.getPromptAction().closeCustomDialog(content).catch(() => {});
    }
  }
}
