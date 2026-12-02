import type { CapacitorConfig } from '@capacitor/cli';

// Local / exhibition APK: the app page runs on https://localhost but the laptop
// API is plain http://192.168.137.1, which Android blocks as "mixed content"
// unless allowed. Only enabled when syncing with DIASMART_LOCAL=1
// (see docs/local-hosting/web-and-android.md).
const localBuild = process.env.DIASMART_LOCAL === '1';

const config: CapacitorConfig = {
  appId: 'com.diasmart.app',
  appName: 'Dia-Smart',
  webDir: 'dist',
  android: {
    allowMixedContent: localBuild,
  },
};

export default config;
