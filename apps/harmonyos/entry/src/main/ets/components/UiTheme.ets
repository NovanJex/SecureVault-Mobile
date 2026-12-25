import { display } from '@kit.ArkUI';
import { ThemeMode } from '../models/VaultModels';

/**
 * Absolute (vp) max height for the inner Scroll of a FIT_CONTENT bindSheet.
 * Percentage maxHeight does NOT resolve correctly inside SheetSize.FIT_CONTENT
 * (the sheet has no definite height during measurement), so we compute it from
 * the physical screen. The system caps a FIT_CONTENT sheet noticeably below the
 * full screen (status bar + top gap + bottom indicator; measured ~680vp of usable
 * sheet height on an 809vp Mate 80), so the whole sheet is kept at 75% of the
 * screen, minus `reserveVp` for header (44) / drag bar (~24) / sticky footer.
 */
export function sheetScrollMaxHeight(reserveVp: number = 68): number {
  let screenVp = 800;
  try {
    const d = display.getDefaultDisplaySync();
    if (d.densityPixels > 0 && d.height > 0) {
      screenVp = d.height / d.densityPixels;
    }
  } catch (_) {
    // keep fallback
  }
  return Math.max(240, Math.floor(screenVp * 0.75 - reserveVp));
}

export interface ThemePalette {
  bgPage: string;
  bgCard: string;
  bgSub: string;
  fgMain: string;
  fgSub: string;
  placeholder: string;
  border: string;
  divider: string;
  brand: string;
  brandSoft: string;
  danger: string;
  dangerSoft: string;
  success: string;
  successSoft: string;
  warn: string;
  warnSoft: string;
  segTrack: string;
  segThumb: string;
  segThumbText: string;
}

const LIGHT_PALETTE: ThemePalette = {
  bgPage: '#F2F2F7',
  bgCard: '#FFFFFF',
  bgSub: '#F8FAFC',
  fgMain: '#0F172A',
  fgSub: '#64748B',
  placeholder: '#660F172A',
  border: '#140F172A',
  divider: '#1F0F172A',
  brand: '#4F46E5',
  brandSoft: '#1A4F46E5',
  danger: '#E11D48',
  dangerSoft: '#1AE11D48',
  success: '#059669',
  successSoft: '#1A059669',
  warn: '#D97706',
  warnSoft: '#1AD97706',
  segTrack: '#1864748B',
  segThumb: '#FFFFFF',
  segThumbText: '#4F46E5',
};

const DARK_PALETTE: ThemePalette = {
  bgPage: '#0B0F19',
  bgCard: '#111827',
  bgSub: '#1E293B',
  fgMain: '#F8FAFC',
  fgSub: '#94A3B8',
  placeholder: '#66F8FAFC',
  border: '#1EFFFFFF',
  divider: '#24FFFFFF',
  brand: '#6366F1',
  brandSoft: '#266366F1',
  danger: '#FB7185',
  dangerSoft: '#26FB7185',
  success: '#34D399',
  successSoft: '#2634D399',
  warn: '#FBBF24',
  warnSoft: '#26FBBF24',
  segTrack: '#2694A3B8',
  segThumb: '#334155',
  segThumbText: '#FFFFFF',
};

export function getPalette(theme: ThemeMode): ThemePalette {
  return theme === 'dark' ? DARK_PALETTE : LIGHT_PALETTE;
}

export const MOBILE_WEBSITE_URL: string = 'https://novanjex.github.io/SecureVault-Mobile/';
export const DESKTOP_WEBSITE_URL: string = 'https://novanjex.github.io/SecureVault/';
export const MOBILE_REPO_URL: string = 'https://github.com/NovanJex/SecureVault-Mobile';
export const MOBILE_ISSUES_URL: string = 'https://github.com/NovanJex/SecureVault-Mobile/issues';
export const MOBILE_RELEASES_API_URL: string = 'https://api.github.com/repos/NovanJex/SecureVault-Mobile/releases/latest';
export const FEEDBACK_EMAIL: string = 'NovanJex@gmail.com';

export interface ColoredCharSegment {
  text: string;
  color: string;
}

export function colorizePasswordSegments(pwd: string, isDark: boolean = true): ColoredCharSegment[] {
  const out: ColoredCharSegment[] = [];
  const letterColor = isDark ? '#FFFFFF' : '#0F172A';
  const digitColor = isDark ? '#38BDF8' : '#0284C7';
  const symColor = isDark ? '#FBBF24' : '#D97706';
  for (let i = 0; i < pwd.length; i++) {
    const ch = pwd.charAt(i);
    let color = letterColor;
    if (ch >= '0' && ch <= '9') {
      color = digitColor;
    } else if (!((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z'))) {
      color = symColor;
    }
    if (out.length > 0 && out[out.length - 1].color === color) {
      out[out.length - 1].text += ch;
    } else {
      out.push({ text: ch, color: color });
    }
  }
  return out;
}
