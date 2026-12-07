import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  makeTestUser,
  openApp,
} from '../helpers/live.mjs';

async function openDisplaySettingsOnViewport(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (await bar.isVisible().catch(() => false)) {
    return;
  }
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'visible', timeout: 10_000 });
}

async function closeDisplaySettingsOnViewport(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (!(await bar.isVisible().catch(() => false))) {
    return;
  }
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'hidden', timeout: 10_000 });
}

async function openAccountModalOnViewport(page) {
  const pillBtn = page.locator('.tt-header .tt-user-pill-btn');
  if (await pillBtn.isVisible().catch(() => false)) {
    await pillBtn.click();
  } else {
    await page.locator('.tt-header').getByRole('button', { name: 'メニュー' }).click();
    const panel = page.locator('.tt-header .tt-overflow-panel.tt-overflow-open');
    await expect(panel).toBeVisible();
    await panel.locator('.tt-user-pill-btn').click();
  }
  await expect(page.locator('.tt-modal-card')).toContainText('アカウント設定');
}

test.describe('MT-58: Password Visibility Toggle across Auth & Account Forms (M44)', () => {
  test('toggles per-field visibility, preserves values and attributes, resets automatically, and fits 360px/320px compact & standard 44px layouts', async ({
    browser,
  }) => {
    const api = new LiveApiClient();

    const mobileCtx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await mobileCtx.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);

    try {
      // 1. Auth screen (login & register): default masked, safe DOM props, label focus, independent toggles, auto-reset
      await openApp(page);
      await page.locator('.tt-auth-card').waitFor({ state: 'visible', timeout: 20_000 });

      const authPwInput = page.locator('#tt-auth-password');
      const authPwToggle = page.locator('.tt-auth-form').getByRole('button', { name: 'パスワードを表示' });
      await expect(authPwInput).toHaveAttribute('type', 'password');
      await expect(authPwInput).toHaveAttribute('autocomplete', 'current-password');
      await expect(authPwInput).toHaveAttribute('autocapitalize', 'none');
      await expect(authPwToggle).toHaveAttribute('type', 'button');
      await expect(authPwToggle).toHaveAttribute('aria-pressed', 'false');

      const loginDomProps = await authPwInput.evaluate((el) => ({
        spellcheck: el.spellcheck,
        autocorrect: 'autocorrect' in el ? el.autocorrect : null,
      }));
      expect(loginDomProps.spellcheck).toBe(false);
      if (loginDomProps.autocorrect !== null) {
        expect(loginDomProps.autocorrect).toBe(false);
      }

      // Clicking <label for="tt-auth-password"> focuses the input without triggering the toggle
      await page.locator('label[for="tt-auth-password"]').click();
      await expect(authPwInput).toBeFocused();
      await expect(authPwInput).toHaveAttribute('type', 'password');

      await authPwInput.fill('Secret-M44-Pass!');
      await authPwToggle.click();
      await expect(authPwInput).toHaveAttribute('type', 'text');
      await expect(authPwInput).toHaveValue('Secret-M44-Pass!');

      const authPwHide = page.locator('.tt-auth-form').getByRole('button', { name: 'パスワードを隠す' });
      await expect(authPwHide).toHaveAttribute('aria-pressed', 'true');
      await expect(authPwHide).toHaveClass(/tt-password-toggle-btn-active/);

      // Manual Hide toggle returns to masked while preserving input value (works regardless of ALLOW_REGISTRATION)
      await authPwHide.click();
      await expect(authPwInput).toHaveAttribute('type', 'password');
      await expect(authPwInput).toHaveValue('Secret-M44-Pass!');
      await expect(authPwToggle).toHaveAttribute('aria-pressed', 'false');
      await expect(authPwToggle).not.toHaveClass(/tt-password-toggle-btn-active/);

      // Register tab (when enabled): switching mode resets visibility; both password fields toggle independently
      const regTab = page.locator('.tt-auth-card').getByRole('tab', { name: '新規登録' });
      const hasRegTab = await regTab.isVisible().catch(() => false);
      if (hasRegTab) {
        await authPwToggle.click();
        await expect(authPwInput).toHaveAttribute('type', 'text');
        await regTab.click();
        await expect(page.locator('#tt-auth-password-confirm')).toBeVisible();
        await expect(authPwInput).toHaveAttribute('type', 'password');
        await expect(authPwInput).toHaveAttribute('autocomplete', 'new-password');

        const confirmInput = page.locator('#tt-auth-password-confirm');
        const confirmToggle = page.locator('.tt-auth-form').getByRole('button', { name: 'パスワード（確認）を表示' });
        await expect(confirmInput).toHaveAttribute('type', 'password');
        await expect(confirmInput).toHaveAttribute('autocomplete', 'new-password');
        await expect(confirmToggle).toHaveAttribute('aria-pressed', 'false');

        await confirmInput.fill('Confirm-M44-Pass!');
        await confirmToggle.click();
        await expect(confirmInput).toHaveAttribute('type', 'text');
        await expect(confirmInput).toHaveValue('Confirm-M44-Pass!');
        await expect(authPwInput).toHaveAttribute('type', 'password');
      }

      // Measure compact 360px and 320px auth layout (on register form when available, or login form when ALLOW_REGISTRATION=false)
      const measureAuth = async () =>
        await page.evaluate(() => {
          const card = document.querySelector('.tt-auth-card');
          const input = document.querySelector('#tt-auth-password');
          const btn = document.querySelector('.tt-auth-form .tt-password-toggle-btn');
          return {
            cardOverflowX: card ? card.scrollWidth - card.clientWidth : 0,
            inputHeight: input ? input.getBoundingClientRect().height : 0,
            inputWidth: input ? input.getBoundingClientRect().width : 0,
            btnHeight: btn ? btn.getBoundingClientRect().height : 0,
            btnWidth: btn ? btn.getBoundingClientRect().width : 0,
          };
        });

      const authCompact360 = await measureAuth();
      expect(authCompact360.cardOverflowX).toBeLessThanOrEqual(2);
      expect(authCompact360.btnHeight).toBeGreaterThan(0);
      expect(authCompact360.btnHeight).toBeLessThan(40);
      expect(Math.abs(authCompact360.btnHeight - authCompact360.inputHeight)).toBeLessThanOrEqual(4);
      expect(authCompact360.inputWidth).toBeGreaterThanOrEqual(140);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(150);
      const authCompact320 = await measureAuth();
      expect(authCompact320.cardOverflowX).toBeLessThanOrEqual(2);
      expect(authCompact320.btnHeight).toBeLessThan(40);
      expect(authCompact320.inputWidth).toBeGreaterThanOrEqual(120);
      expect(authCompact320.btnWidth).toBeLessThanOrEqual(authCompact360.btnWidth);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(150);

      if (hasRegTab) {
        // Switching back to login tab resets both password fields to masked
        await page.locator('.tt-auth-card').getByRole('tab', { name: 'ログイン' }).click();
        await expect(page.locator('#tt-auth-password-confirm')).toHaveCount(0);
        await expect(authPwInput).toHaveAttribute('type', 'password');
      }

      // Standard density restores >= 44px touch targets on auth password toggle & input
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');
      const authStandard = await page.evaluate(() => {
        const input = document.querySelector('#tt-auth-password');
        const btn = document.querySelector('.tt-auth-form .tt-password-toggle-btn');
        return {
          inputHeight: input ? input.getBoundingClientRect().height : 0,
          btnHeight: btn ? btn.getBoundingClientRect().height : 0,
        };
      });
      expect(authStandard.inputHeight).toBeGreaterThanOrEqual(44);
      expect(authStandard.btnHeight).toBeGreaterThanOrEqual(44);

      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '自動' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'auto');
      await closeDisplaySettingsOnViewport(page);

      // Enter key in password input submits form (does not trigger toggle) and resets visibility to masked.
      // Use a per-run unique nonexistent username so repeated live runs never accumulate login:<user>:<ip> 429 limits.
      const nonexistentUser = makeTestUser('noauth');
      await page.locator('input[name="username"]').fill(nonexistentUser.username);
      await authPwInput.fill('wrong-password-123');
      await page.locator('.tt-auth-form').getByRole('button', { name: 'パスワードを表示' }).click();
      await expect(authPwInput).toHaveAttribute('type', 'text');
      await authPwInput.focus();
      await page.keyboard.press('Enter');
      await expect(page.locator('.tt-auth-error')).toBeVisible({ timeout: 15_000 });
      await expect(authPwInput).toHaveAttribute('type', 'password');

      // 2. Account settings modal: 3 independent fields, label focus, modal close reset, submit reset, compact/standard layout
      const { creds: user, usingExisting } = await loginOrRegisterShared(page, api, 'm44');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }

      await openAccountModalOnViewport(page);

      const curInput = page.locator('#tt-account-current-password');
      const newInput = page.locator('#tt-account-new-password');
      const newConfirmInput = page.locator('#tt-account-new-password-confirm');
      const modal = page.locator('.tt-modal-card');

      await expect(curInput).toHaveAttribute('type', 'password');
      await expect(newInput).toHaveAttribute('type', 'password');
      await expect(newConfirmInput).toHaveAttribute('type', 'password');
      await expect(curInput).toHaveAttribute('autocomplete', 'current-password');
      await expect(newInput).toHaveAttribute('autocomplete', 'new-password');
      await expect(newConfirmInput).toHaveAttribute('autocomplete', 'new-password');

      const accDomProps = await newInput.evaluate((el) => ({
        spellcheck: el.spellcheck,
        autocorrect: 'autocorrect' in el ? el.autocorrect : null,
      }));
      expect(accDomProps.spellcheck).toBe(false);
      if (accDomProps.autocorrect !== null) {
        expect(accDomProps.autocorrect).toBe(false);
      }

      // Label click focuses new password input without toggling
      await modal.locator('label[for="tt-account-new-password"]').click();
      await expect(newInput).toBeFocused();
      await expect(newInput).toHaveAttribute('type', 'password');

      await curInput.fill('wrong-current-pass');
      await newInput.fill('NewStrongPass-123!');
      await newConfirmInput.fill('NewStrongPass-123!');

      // Toggle only the middle ("新しいパスワード") field
      await modal.getByRole('button', { name: '新しいパスワードを表示' }).click();
      await expect(curInput).toHaveAttribute('type', 'password');
      await expect(newInput).toHaveAttribute('type', 'text');
      await expect(newInput).toHaveValue('NewStrongPass-123!');
      await expect(newConfirmInput).toHaveAttribute('type', 'password');
      await expect(modal.getByRole('button', { name: '新しいパスワードを隠す' })).toHaveAttribute('aria-pressed', 'true');

      // Measure compact 360px and 320px modal layout (including 359px safeguard)
      const measureModalPw = async () =>
        await page.evaluate(() => {
          const card = document.querySelector('.tt-modal-card');
          const input = document.querySelector('#tt-account-new-password');
          const btn = document.querySelector('.tt-modal-card .tt-password-toggle-btn');
          return {
            cardOverflowX: card ? card.scrollWidth - card.clientWidth : 0,
            inputHeight: input ? input.getBoundingClientRect().height : 0,
            inputWidth: input ? input.getBoundingClientRect().width : 0,
            btnHeight: btn ? btn.getBoundingClientRect().height : 0,
            btnWidth: btn ? btn.getBoundingClientRect().width : 0,
          };
        });

      const accCompact360 = await measureModalPw();
      expect(accCompact360.cardOverflowX).toBeLessThanOrEqual(2);
      expect(accCompact360.btnHeight).toBeGreaterThan(0);
      expect(accCompact360.btnHeight).toBeLessThan(38);
      expect(Math.abs(accCompact360.btnHeight - accCompact360.inputHeight)).toBeLessThanOrEqual(4);
      expect(accCompact360.inputWidth).toBeGreaterThanOrEqual(120);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(150);
      const accCompact320 = await measureModalPw();
      expect(accCompact320.cardOverflowX).toBeLessThanOrEqual(2);
      expect(accCompact320.btnHeight).toBeLessThan(38);
      expect(accCompact320.inputWidth).toBeGreaterThanOrEqual(110);
      expect(accCompact320.btnWidth).toBeLessThanOrEqual(accCompact360.btnWidth);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(150);

      // Closing and reopening modal clears inputs and resets all 3 visibility flags
      await modal.getByRole('button', { name: '閉じる' }).click();
      await expect(modal).toHaveCount(0);
      await openAccountModalOnViewport(page);
      await expect(curInput).toHaveAttribute('type', 'password');
      await expect(newInput).toHaveAttribute('type', 'password');
      await expect(newConfirmInput).toHaveAttribute('type', 'password');
      await expect(curInput).toHaveValue('');
      await expect(newInput).toHaveValue('');
      await expect(newConfirmInput).toHaveValue('');

      // Submitting password change (wrong current_password -> 401 without mutating shared account) resets all 3 fields to masked.
      // In existing-account mode (TT_TEST_USERNAME), stub the 401 response via page.route so repeated runs do not accumulate server pwchange:<user>:<ip> 429 limits.
      const pwRoutePattern = '**/api/auth/password';
      if (usingExisting) {
        await page.route(pwRoutePattern, async (route) => {
          await route.fulfill({
            status: 401,
            contentType: 'application/json',
            body: JSON.stringify({
              error: 'unauthorized',
              message: 'Current password is incorrect',
              field: 'current_password',
            }),
          });
        });
      }
      try {
        await curInput.fill('definitely-wrong-current');
        await newInput.fill('NewStrongPass-123!');
        await newConfirmInput.fill('NewStrongPass-123!');
        await modal.getByRole('button', { name: '現在のパスワードを表示' }).click();
        await modal.getByRole('button', { name: '新しいパスワードを表示' }).click();
        await modal.getByRole('button', { name: '新しいパスワード（確認）を表示' }).click();
        await expect(curInput).toHaveAttribute('type', 'text');
        await expect(newInput).toHaveAttribute('type', 'text');
        await expect(newConfirmInput).toHaveAttribute('type', 'text');

        await modal.getByRole('button', { name: 'パスワードを変更' }).click();
        await expect(modal).toContainText('現在のパスワードが正しくありません', { timeout: 15_000 });
        await expect(curInput).toHaveAttribute('type', 'password');
        await expect(newInput).toHaveAttribute('type', 'password');
        await expect(newConfirmInput).toHaveAttribute('type', 'password');
      } finally {
        if (usingExisting) {
          await page.unroute(pwRoutePattern);
        }
      }

      await modal.getByRole('button', { name: '閉じる' }).click();
      await expect(modal).toHaveCount(0);

      // Standard density restores >= 44px touch targets inside account modal
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');
      await closeDisplaySettingsOnViewport(page);

      await openAccountModalOnViewport(page);
      const accStandard = await measureModalPw();
      expect(accStandard.inputHeight).toBeGreaterThanOrEqual(44);
      expect(accStandard.btnHeight).toBeGreaterThanOrEqual(44);
      await modal.getByRole('button', { name: '閉じる' }).click();

      // Restore Auto density before finishing
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '自動' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'auto');
      await closeDisplaySettingsOnViewport(page);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await mobileCtx.close();
    }
  });
});
