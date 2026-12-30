import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect } from '@playwright/test';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const LAST_RUN_FILE = path.join(__dirname, '..', '.last-run-users.json');

export function getBaseUrl() {
  const raw = (process.env.TT_BASE_URL || '').trim().replace(/\/+$/, '');
  if (!raw) {
    throw new Error('TT_BASE_URL environment variable is required (e.g. https://example.com/editor)');
  }
  return raw;
}

export function getRunPrefix() {
  if (process.env.TT_RUN_PREFIX) {
    return process.env.TT_RUN_PREFIX;
  }
  const basePrefix = (process.env.TT_USER_PREFIX || 'tt_e2e_').trim().toLowerCase();
  if (!/^[a-z0-9][a-z0-9_-]{3,17}$/.test(basePrefix)) {
    throw new Error(`Invalid TT_USER_PREFIX: ${basePrefix}`);
  }
  const runId = crypto.randomBytes(3).toString('hex');
  const computed = `${basePrefix}${runId}_`;
  process.env.TT_RUN_PREFIX = computed;
  return computed;
}

function getSharedUserPath() {
  return path.join(os.tmpdir(), `tt-e2e-shared-${getRunPrefix()}.json`);
}

function getSharedSecondaryUserPath() {
  return path.join(os.tmpdir(), `tt-e2e-shared-secondary-${getRunPrefix()}.json`);
}

export function saveSharedTestUser(creds) {
  fs.writeFileSync(
    getSharedUserPath(),
    JSON.stringify({ username: creds.username, password: creds.password }) + '\n',
    { encoding: 'utf8', mode: 0o600 }
  );
}

export function loadSharedTestUser() {
  const p = getSharedUserPath();
  if (!fs.existsSync(p)) return null;
  try {
    const parsed = JSON.parse(fs.readFileSync(p, 'utf8'));
    if (parsed && typeof parsed.username === 'string' && typeof parsed.password === 'string') {
      return parsed;
    }
  } catch {
    // ignore corrupted temp file
  }
  return null;
}

export function saveSharedSecondaryUser(creds) {
  fs.writeFileSync(
    getSharedSecondaryUserPath(),
    JSON.stringify({ username: creds.username, password: creds.password }) + '\n',
    { encoding: 'utf8', mode: 0o600 }
  );
}

export function loadSharedSecondaryUser() {
  const p = getSharedSecondaryUserPath();
  if (!fs.existsSync(p)) return null;
  try {
    const parsed = JSON.parse(fs.readFileSync(p, 'utf8'));
    if (parsed && typeof parsed.username === 'string' && typeof parsed.password === 'string') {
      return parsed;
    }
  } catch {
    // ignore corrupted temp file
  }
  return null;
}

function getSharedSessionCachePath() {
  return path.join(os.tmpdir(), `tt-e2e-sessions-${getRunPrefix()}.json`);
}

function loadCachedSessionCookies(username) {
  const p = getSharedSessionCachePath();
  if (!fs.existsSync(p)) return null;
  try {
    const parsed = JSON.parse(fs.readFileSync(p, 'utf8'));
    const entry = parsed && parsed[String(username || '').toLowerCase()];
    if (Array.isArray(entry) && entry.length > 0) {
      return entry;
    }
  } catch {
    // ignore corrupted cache
  }
  return null;
}

function saveCachedSessionCookies(username, cookies) {
  if (!username || !Array.isArray(cookies) || cookies.length === 0) return;
  const p = getSharedSessionCachePath();
  let map = {};
  if (fs.existsSync(p)) {
    try {
      const parsed = JSON.parse(fs.readFileSync(p, 'utf8'));
      if (parsed && typeof parsed === 'object') map = parsed;
    } catch {
      map = {};
    }
  }
  map[String(username).toLowerCase()] = cookies;
  fs.writeFileSync(p, JSON.stringify(map) + '\n', { encoding: 'utf8', mode: 0o600 });
}

function clearCachedSessionCookies(username) {
  if (!username) return;
  const p = getSharedSessionCachePath();
  if (!fs.existsSync(p)) return;
  try {
    const parsed = JSON.parse(fs.readFileSync(p, 'utf8'));
    if (parsed && typeof parsed === 'object') {
      delete parsed[String(username).toLowerCase()];
      fs.writeFileSync(p, JSON.stringify(parsed) + '\n', { encoding: 'utf8', mode: 0o600 });
    }
  } catch {
    // ignore corrupted cache
  }
}

async function tryReuseCachedUiSession(page, username) {
  const cached = loadCachedSessionCookies(username);
  if (!cached) return false;
  await page.context().addCookies(cached);
  await openApp(page);
  const ok = await page.locator('.tt-shell').isVisible().catch(() => false);
  if (!ok) {
    await page.context().clearCookies();
    clearCachedSessionCookies(username);
  }
  return ok;
}

/**
 * Authenticate the browser page using either:
 * 1) Supplied existing credentials (TT_TEST_USERNAME / TT_TEST_PASSWORD),
 * 2) Shared user registered earlier in this E2E run (reusing its active session cookie
 *    when still valid so rapid sequential E2E specs stay well below the server's 15/min
 *    per-user Argon2id burst cap, and keeping total registrations <= 2), or
 * 3) A freshly registered user (when running a single spec standalone).
 */
export async function loginOrRegisterShared(page, api, fallbackSuffix = 'shared') {
  const existing = getExistingCredentials();
  if (existing) {
    if (!(await tryReuseCachedUiSession(page, existing.username))) {
      await loginViaUi(page, existing.username, existing.password);
    }
    return { creds: existing, usingExisting: true };
  }
  const shared = loadSharedTestUser();
  if (shared) {
    if (!(await tryReuseCachedUiSession(page, shared.username))) {
      await loginViaUi(page, shared.username, shared.password);
    }
    return { creds: shared, usingExisting: false };
  }
  const health = await api.health();
  if (!health.registration_enabled) {
    return { creds: null, usingExisting: true };
  }
  const fresh = makeTestUser(fallbackSuffix);
  await registerViaUi(page, fresh.username, fresh.password, 'E2E 共通ユーザー');
  saveSharedTestUser(fresh);
  return { creds: fresh, usingExisting: false };
}

export function recordCreatedUser(username) {
  let state = { runPrefix: getRunPrefix(), users: [] };
  if (fs.existsSync(LAST_RUN_FILE)) {
    try {
      state = JSON.parse(fs.readFileSync(LAST_RUN_FILE, 'utf8'));
    } catch {
      // ignore corrupted file
    }
  }
  if (!Array.isArray(state.users)) {
    state.users = [];
  }
  if (!state.users.includes(username)) {
    state.users.push(username);
  }
  state.runPrefix = getRunPrefix();
  fs.writeFileSync(LAST_RUN_FILE, JSON.stringify(state, null, 2) + '\n', 'utf8');
}

export function makeTestUser(suffix) {
  const prefix = getRunPrefix();
  const username = `${prefix}${suffix}`.toLowerCase();
  if (username.length > 32) {
    throw new Error(`Generated username exceeds 32 chars: ${username}`);
  }
  const password = `E2ePass-${crypto.randomBytes(6).toString('hex')}!`;
  return { username, password };
}

export function getExtraHeaders() {
  const headers = {
    'Accept-Language': 'ja,ja-JP;q=0.9,en;q=0.8',
  };
  const raw = (process.env.TT_EXTRA_HEADERS || '').trim();
  if (raw) {
    let parsed;
    try {
      parsed = JSON.parse(raw);
    } catch (err) {
      throw new Error(`Invalid TT_EXTRA_HEADERS JSON: ${err.message}`);
    }
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      for (const [k, v] of Object.entries(parsed)) {
        if (k && typeof v === 'string') {
          headers[k] = v;
        }
      }
    }
  }
  return headers;
}

export function getExistingCredentials() {
  const username = (process.env.TT_TEST_USERNAME || '').trim();
  const password = process.env.TT_TEST_PASSWORD || '';
  if (username && password) {
    return { username, password };
  }
  return null;
}

/**
 * Lightweight HTTP API helper (isolated per instance, supports cookies + CSRF).
 */
export class LiveApiClient {
  constructor(baseUrl = getBaseUrl()) {
    this.baseUrl = baseUrl.replace(/\/+$/, '');
    this.cookies = new Map();
    this.csrfToken = null;
  }

  _cookieHeader() {
    if (this.cookies.size === 0) return undefined;
    return Array.from(this.cookies.entries())
      .map(([k, v]) => `${k}=${v}`)
      .join('; ');
  }

  _captureSetCookies(res) {
    const rawList = typeof res.headers.getSetCookie === 'function'
      ? res.headers.getSetCookie()
      : (res.headers.get('set-cookie') ? [res.headers.get('set-cookie')] : []);
    for (const sc of rawList) {
      const firstPart = sc.split(';', 1)[0];
      const eq = firstPart.indexOf('=');
      if (eq > 0) {
        const name = firstPart.slice(0, eq).trim();
        const val = firstPart.slice(eq + 1).trim();
        if (val === '' || /max-age=0/i.test(sc)) {
          this.cookies.delete(name);
        } else {
          this.cookies.set(name, val);
        }
      }
    }
  }

  async request(method, apiPath, { body, includeCsrf = false, headers = {} } = {}) {
    const url = this.baseUrl + (apiPath.startsWith('/') ? apiPath : `/${apiPath}`);
    const reqHeaders = {
      Accept: 'application/json',
      ...getExtraHeaders(),
      ...headers,
    };
    const cookie = this._cookieHeader();
    if (cookie) reqHeaders.Cookie = cookie;
    if (includeCsrf && this.csrfToken) reqHeaders['X-CSRF-Token'] = this.csrfToken;
    let payload;
    if (body !== undefined) {
      reqHeaders['Content-Type'] = 'application/json';
      payload = JSON.stringify(body);
    }
    const res = await fetch(url, {
      method,
      headers: reqHeaders,
      body: payload,
      redirect: 'manual',
    });
    this._captureSetCookies(res);
    const text = await res.text();
    let json = null;
    if (text) {
      try {
        json = JSON.parse(text);
      } catch {
        // non-JSON body
      }
    }
    return { status: res.status, headers: res.headers, text, json };
  }

  async health() {
    const res = await this.request('GET', '/api/health');
    expect(res.status).toBe(200);
    return res.json;
  }

  async register(username, password, displayName = null) {
    const payload = { username, password };
    if (displayName !== null) payload.display_name = displayName;
    const res = await this.request('POST', '/api/auth/register', { body: payload });
    expect(res.status, `register @${username} failed: ${res.text}`).toBe(201);
    recordCreatedUser(username);
    this.csrfToken = res.json.csrf_token;
    return res.json;
  }

  async login(username, password) {
    // Reuse a cached valid session cookie when available so cleanup/helper API calls
    // do not burn the server's per-user Argon2id burst cap during fast E2E runs.
    const cached = loadCachedSessionCookies(username);
    if (cached && this.cookies.size === 0) {
      for (const c of cached) {
        if (c && c.name && c.value) this.cookies.set(c.name, c.value);
      }
      const meRes = await this.request('GET', '/api/me');
      if (
        meRes.status === 200 &&
        meRes.json &&
        meRes.json.user &&
        String(meRes.json.user.username || '').toLowerCase() === String(username).toLowerCase()
      ) {
        this.csrfToken = meRes.json.csrf_token;
        return meRes.json;
      }
      this.cookies.clear();
      clearCachedSessionCookies(username);
    }
    const res = await this.request('POST', '/api/auth/login', {
      body: { username, password },
    });
    expect(res.status, `login @${username} failed: ${res.text}`).toBe(200);
    this.csrfToken = res.json.csrf_token;
    return res.json;
  }

  async createDocument(payload = {}) {
    const res = await this.request('POST', '/api/documents', {
      body: payload,
      includeCsrf: true,
    });
    expect(res.status, `createDocument failed: ${res.text}`).toBe(201);
    return res.json;
  }

  async listDocuments(query = '') {
    const res = await this.request('GET', `/api/documents${query ? `?${query}` : ''}`);
    expect(res.status).toBe(200);
    return res.json;
  }

  async updateDocument(docId, payload) {
    const res = await this.request('PUT', `/api/documents/${docId}`, {
      body: payload,
      includeCsrf: true,
    });
    expect(res.status, `updateDocument failed: ${res.text}`).toBe(200);
    return res.json;
  }

  async softDeleteDocument(docId) {
    const res = await this.request('DELETE', `/api/documents/${docId}`, { includeCsrf: true });
    expect(res.status).toBe(200);
    return res.json;
  }

  async permanentDeleteDocument(docId) {
    const res = await this.request('DELETE', `/api/documents/${docId}/permanent`, { includeCsrf: true });
    expect(res.status).toBe(204);
  }

  async getUserPreferences() {
    const res = await this.request('GET', '/api/me/preferences');
    if (res.status !== 200 || !res.json) return null;
    return res.json;
  }

  _defaultSyncedDisplay() {
    return {
      theme: 'system',
      font_size: 'medium',
      font_family: 'mono',
      line_height: 'normal',
      content_width: 'full',
      show_line_numbers: true,
      line_wrapping: true,
      typewriter_scroll: false,
      show_invisibles: false,
      scroll_sync_enabled: true,
      preview_writing_direction: 'horizontal',
      locale: 'auto',
    };
  }

  _normalizeRestoreSnapshot(cur) {
    if (!cur || !cur.preferences) return null;
    // When version === 0, the server has no persisted row yet and returns a synthetic empty
    // payload with enabled_extensions: []. Restoring that verbatim at version >= 1 would disable
    // all default client extensions for subsequent specs or real accounts.
    if (cur.version === 0) {
      return {
        ...cur.preferences,
        display: this._defaultSyncedDisplay(),
        enabled_extensions: ['markdown-formatter', 'ruby-tools', 'trim-trailing-spaces'],
      };
    }
    return cur.preferences;
  }

  async captureUserPreferencesForRestore() {
    const cur = await this.getUserPreferences();
    return this._normalizeRestoreSnapshot(cur);
  }

  async resetDisplayPreferencesToDefault() {
    const cur = await this.getUserPreferences();
    if (!cur) return null;
    const origPrefs = this._normalizeRestoreSnapshot(cur);
    if (cur.version === 0) {
      return origPrefs;
    }
    const nextPrefs = {
      ...cur.preferences,
      display: this._defaultSyncedDisplay(),
    };
    const putRes = await this.request('PUT', '/api/me/preferences', {
      body: { base_version: cur.version, preferences: nextPrefs },
      includeCsrf: true,
    });
    expect(putRes.status, `resetDisplayPreferencesToDefault failed: ${putRes.text}`).toBe(200);
    return origPrefs;
  }

  async restoreUserPreferences(origPrefs) {
    if (!origPrefs) return;
    const cur = await this.getUserPreferences();
    if (!cur) return;
    await this.request('PUT', '/api/me/preferences', {
      body: { base_version: cur.version, preferences: origPrefs },
      includeCsrf: true,
    });
  }
}

export function isIgnoredConsoleError(text) {
  const s = String(text || '');
  // Expected offline/401/404/409 network errors, intentional external-image CSP block in MT-30,
  // and Safari/WebKit's benign notice for progressive-enhancement viewport interactive-widget (BROWSER_COMPATIBILITY.md §2-1);
  // filter only those expected entries while catching JS/Wasm/LinkError faults.
  return (
    /Failed to load resource: (net::ERR_INTERNET_DISCONNECTED|The Internet connection appears to be offline\.|the server responded with a status of (401|403|404|409))/.test(s) ||
    /Refused to load the image 'https:\/\/example\.com\/logo\.png' because it violates/.test(s) ||
    /Viewport argument key "interactive-widget" not recognized and ignored\./.test(s)
  );
}

export function attachErrorCollectors(page) {
  const pageErrors = [];
  const consoleErrors = [];
  page.on('pageerror', (err) => {
    pageErrors.push(String(err));
  });
  page.on('console', (msg) => {
    if (msg.type() === 'error') {
      const text = msg.text();
      if (!isIgnoredConsoleError(text)) {
        consoleErrors.push(text);
      }
    }
  });
  return { pageErrors, consoleErrors };
}

export async function openApp(page) {
  const url = getBaseUrl() + '/';
  await page.goto(url, { waitUntil: 'domcontentloaded' });
  await page.locator('.tt-app').waitFor({ state: 'visible', timeout: 30_000 });
  // Wait for auth check to settle (either auth form or workspace shell)
  await page.locator('.tt-auth-card:not(.tt-auth-checking), .tt-shell').first().waitFor({
    state: 'visible',
    timeout: 30_000,
  });
}

export async function registerViaUi(page, username, password, displayName = '') {
  await page.getByRole('tab', { name: '新規登録' }).click();
  await page.locator('input[name="password_confirm"]').waitFor({ state: 'visible', timeout: 10_000 });
  await page.locator('input[name="username"]').fill(username);
  if (displayName) {
    await page.locator('input[name="display_name"]').fill(displayName);
  }
  await page.locator('input[name="password"]').fill(password);
  await page.locator('input[name="password_confirm"]').fill(password);
  await page.getByRole('button', { name: 'アカウント作成' }).click();
  await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 20_000 });
  recordCreatedUser(username);
  saveCachedSessionCookies(username, await page.context().cookies([getBaseUrl() + '/']));
}

export async function loginViaUi(page, username, password) {
  const loginTab = page.getByRole('tab', { name: 'ログイン' });
  if (await loginTab.isVisible().catch(() => false)) {
    await loginTab.click();
  }
  await page.locator('input[name="username"]').fill(username);
  await page.locator('input[name="password"]').fill(password);
  await page.locator('.tt-auth-submit').click();
  await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 20_000 });
  saveCachedSessionCookies(username, await page.context().cookies([getBaseUrl() + '/']));
}

export async function createNewDocumentViaUi(page) {
  const newBtn = page.locator('.tt-header').getByRole('button', { name: '新規作成', exact: true });
  const isOffline = await page.locator('.tt-badge-offline').isVisible().catch(() => false);
  if (isOffline) {
    await newBtn.click();
    await page.locator('.tt-title-input').waitFor({ state: 'visible', timeout: 15_000 });
    await page.locator('.tt-editor-toolbar .tt-toolbar-more-btn').waitFor({
      state: 'visible',
      timeout: 15_000,
    });
  } else {
    await Promise.all([
      page.waitForResponse(
        (res) => res.request().method() === 'POST' && res.url().includes('/api/documents') && res.status() === 201,
        { timeout: 20_000 }
      ),
      newBtn.click(),
    ]);
  }
  await page.locator('.tt-title-input').waitFor({ state: 'visible', timeout: 15_000 });
  await expect(page.locator('.tt-title-input')).toHaveValue('', { timeout: 15_000 });
  await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
}

export async function setEditorBody(page, text) {
  const cm = page.locator('.cm-content');
  await cm.waitFor({ state: 'visible' });
  await cm.click();
  await page.keyboard.press('ControlOrMeta+a');
  await page.keyboard.press('Backspace');
  if (text.length > 0) {
    await page.keyboard.insertText(text);
  }
  // Allow 180ms editor debounce to propagate to Miso/Wasm
  await page.waitForTimeout(300);
}

export async function getEditorBody(page) {
  const cm = page.locator('.cm-content');
  await cm.waitFor({ state: 'visible' });
  return await page.evaluate(() => {
    const el = document.querySelector('.cm-content');
    if (!el) return '';
    const lines = Array.from(el.querySelectorAll('.cm-line')).map((line) =>
      line.textContent === '\n' ? '' : (line.textContent || '')
    );
    return lines.join('\n');
  });
}

export async function saveDocumentViaUi(page) {
  const saveBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存', exact: true });
  await expect(saveBtn).toBeEnabled();
  await saveBtn.click();
  await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });
}

export async function waitForDraftSaved(page) {
  await expect(page.locator('.tt-statusbar')).toContainText('ドラフト退避済み', { timeout: 10_000 });
}

/**
 * Open the unified tabbed Settings modal (M78 RF-UI-01) and switch to the requested tab
 * ('display' | 'extensions' | 'shortcuts' | 'account' | 'about').
 */
export async function openSettingsModal(page, tab = 'display') {
  const modal = page.locator('.tt-settings-modal');
  if (!(await modal.isVisible().catch(() => false))) {
    const headerBtn = page.locator('.tt-header .tt-header-settings-btn');
    if (await headerBtn.isVisible().catch(() => false)) {
      await headerBtn.click();
    } else {
      const authFooterBtn = page.locator('.tt-auth-footer-links button').first();
      await authFooterBtn.click();
    }
    await modal.waitFor({ state: 'visible', timeout: 10_000 });
  }
  if (tab) {
    const tabBtn = modal.locator(`#tt-settings-tab-${tab}`);
    if (await tabBtn.isVisible().catch(() => false)) {
      const selected = await tabBtn.getAttribute('aria-selected');
      if (selected !== 'true') {
        await tabBtn.click();
      }
    }
    await modal.locator(`#tt-settings-panel-${tab}`).waitFor({ state: 'visible', timeout: 10_000 });
  }
  return modal;
}

/**
 * Close the unified tabbed Settings modal if it is currently open.
 */
export async function closeSettingsModal(page) {
  const modal = page.locator('.tt-settings-modal');
  if (!(await modal.isVisible().catch(() => false))) {
    return;
  }
  const closeBtn = modal.locator('[data-modal-close="true"]');
  try {
    await closeBtn.click({ timeout: 3_000 });
  } catch (err) {
    // Modal may have auto-closed between the visibility check and click.
    if (await modal.isVisible().catch(() => false)) {
      throw err;
    }
  }
  await modal.waitFor({ state: 'hidden', timeout: 10_000 });
}

/**
 * Open the structured editor toolbar "…" dropdown menu (visible on both desktop and mobile, M78 RF-UI-02).
 */
export async function openToolbarMoreMenu(page) {
  const panel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
  if (await panel.isVisible().catch(() => false)) {
    return panel;
  }
  await page.locator('.tt-editor-toolbar .tt-toolbar-more-btn').click();
  await panel.waitFor({ state: 'visible', timeout: 10_000 });
  return panel;
}

/**
 * Close the editor toolbar "…" dropdown menu if open.
 */
export async function closeToolbarMoreMenu(page) {
  const panel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
  if (!(await panel.isVisible().catch(() => false))) {
    return;
  }
  const backdrop = page.locator('.tt-editor-toolbar .tt-overflow-backdrop');
  if (await backdrop.isVisible().catch(() => false)) {
    await backdrop.click({ position: { x: 10, y: 10 } });
  } else {
    await page.locator('.tt-editor-toolbar .tt-toolbar-more-btn').click();
  }
  await panel.waitFor({ state: 'hidden', timeout: 10_000 });
}

/**
 * Open the unified Document Inspector drawer (M78 RF-UI-03) and select the requested tab
 * ('outline' | 'organize' | 'diagnostics').
 */
export async function openInspectorTab(page, tab = 'outline') {
  const drawer = page.locator('.tt-inspector-drawer');
  if (!(await drawer.isVisible().catch(() => false))) {
    const directBtn = page.locator('.tt-editor-toolbar > .tt-toolbar-group-nav > .tt-inspector-toggle-btn');
    if (await directBtn.isVisible().catch(() => false)) {
      await directBtn.click();
    } else {
      const menu = await openToolbarMoreMenu(page);
      const tabTriggerMap = {
        outline: '.tt-outline-toggle-btn',
        organize: '.tt-metadata-toggle-btn',
        diagnostics: '.tt-lint-toggle-btn',
      };
      const preferredSel = tabTriggerMap[tab] || '.tt-outline-toggle-btn';
      const preferredBtn = menu.locator(preferredSel);
      if (await preferredBtn.isVisible().catch(() => false)) {
        await preferredBtn.click();
      } else {
        await menu.locator('.tt-metadata-toggle-btn, .tt-outline-toggle-btn, .tt-lint-toggle-btn').first().click();
      }
    }
    await drawer.waitFor({ state: 'visible', timeout: 10_000 });
  }
  if (tab) {
    const tabBtn = drawer.locator(`#tt-inspector-tab-${tab}`);
    const selected = await tabBtn.getAttribute('aria-selected');
    if (selected !== 'true') {
      await tabBtn.click();
    }
    await drawer.locator(`#tt-inspector-panel-${tab}`).waitFor({ state: 'visible', timeout: 10_000 });
  }
  return drawer;
}

/**
 * Close the Document Inspector drawer if open.
 */
export async function closeInspector(page) {
  const drawer = page.locator('.tt-inspector-drawer');
  if (!(await drawer.isVisible().catch(() => false))) {
    return;
  }
  await drawer.locator('.tt-inspector-close-btn').click();
  await drawer.waitFor({ state: 'hidden', timeout: 10_000 });
}
