import { defineConfig } from '@playwright/test';
import { getExtraHeaders } from './helpers/live.mjs';

const baseURL = (process.env.TT_BASE_URL || '').trim().replace(/\/+$/, '');
const insecure = process.env.TT_INSECURE === '1';
const extraHTTPHeaders = getExtraHeaders();

const crossBrowserSmokePattern = /48-m72-cross-browser-smoke\.spec\.mjs/;

export default defineConfig({
  testDir: './tests',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  timeout: 90_000,
  expect: {
    timeout: 15_000,
  },
  reporter: [['list']],
  use: {
    baseURL: baseURL || 'http://127.0.0.1:8080',
    ignoreHTTPSErrors: insecure,
    extraHTTPHeaders,
    viewport: { width: 1280, height: 800 },
    locale: 'ja-JP',
    timezoneId: 'Asia/Tokyo',
    acceptDownloads: true,
    actionTimeout: 15_000,
    navigationTimeout: 30_000,
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  projects: [
    {
      name: 'chromium',
      use: {
        browserName: 'chromium',
        launchOptions: {
          args: [
            '--lang=ja-JP',
            '--accept-lang=ja,ja-JP',
            ...(insecure ? ['--ignore-certificate-errors'] : []),
          ],
        },
      },
    },
    {
      name: 'firefox-smoke',
      testMatch: crossBrowserSmokePattern,
      use: {
        browserName: 'firefox',
      },
    },
    {
      name: 'webkit-smoke',
      testMatch: crossBrowserSmokePattern,
      use: {
        browserName: 'webkit',
      },
    },
    {
      name: 'firefox',
      use: {
        browserName: 'firefox',
      },
    },
    {
      name: 'webkit',
      use: {
        browserName: 'webkit',
      },
    },
  ],
});
