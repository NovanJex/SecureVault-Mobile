import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { SecurityService } from '../services/SecurityService';
import { ToastHud } from '../components/ToastHud';
import { vaultStore } from '../state/VaultStore';

export default class EntryAbility extends UIAbility {
  private backgroundAt: number = 0;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    void want;
    void launchParam;
    vaultStore.init(this.context.filesDir, this.context.cacheDir);
    vaultStore.setSystemDarkMode(
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK
    );
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      vaultStore.setSystemDarkMode(
        newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK
      );
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    try {
      windowStage.on('windowStageEvent', (eventType: window.WindowStageEventType) => {
        if (
          eventType === window.WindowStageEventType.PAUSED ||
          eventType === window.WindowStageEventType.INACTIVE
        ) {
          if (!SecurityService.isBiometricInProgress()) {
            vaultStore.setPrivacyOverlayVisible(true);
          }
        } else if (eventType === window.WindowStageEventType.HIDDEN) {
          if (!SecurityService.isExternalActivityInProgress()) {
            vaultStore.setPrivacyOverlayVisible(true);
            vaultStore.handleBackgroundEnter();
            if (this.backgroundAt === 0) {
              this.backgroundAt = Date.now();
            }
          }
        } else if (
          eventType === window.WindowStageEventType.RESUMED ||
          eventType === window.WindowStageEventType.ACTIVE
        ) {
          if (this.backgroundAt > 0) {
            const elapsed = Date.now() - this.backgroundAt;
            this.backgroundAt = 0;
            vaultStore.handleForegroundResume(elapsed);
          }
          vaultStore.setPrivacyOverlayVisible(false);
        }
      });
    } catch (_) {
      // Ignore if windowStageEvent listener is unavailable
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        return;
      }
      windowStage.getMainWindow().then((win) => {
        SecurityService.attachWindow(win);
        ToastHud.attach(win.getUIContext());
        SecurityService.setPrivacyMode(vaultStore.privacyMask);
        SecurityService.applyImmersiveSystemBars(vaultStore.theme === 'dark');
      });
    });
  }

  onBackground(): void {
    if (SecurityService.isExternalActivityInProgress()) {
      return;
    }
    vaultStore.setPrivacyOverlayVisible(true);
    vaultStore.handleBackgroundEnter();
    if (this.backgroundAt === 0) {
      this.backgroundAt = Date.now();
    }
  }

  onForeground(): void {
    if (this.backgroundAt > 0) {
      const elapsed = Date.now() - this.backgroundAt;
      this.backgroundAt = 0;
      vaultStore.handleForegroundResume(elapsed);
    }
    vaultStore.setPrivacyOverlayVisible(false);
  }
}
