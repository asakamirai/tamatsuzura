// Multi-tab BroadcastChannel event bus and exclusive sync lock coordinator
// (Web Locks API with localStorage lease + heartbeat fallback).

import {
  SYNC_CHANNEL_NAME,
  SYNC_LOCK_HEARTBEAT_MS,
  SYNC_LOCK_LEASE_MS,
  SYNC_LOCK_STORAGE_PREFIX,
  SYNC_WEB_LOCK_PREFIX,
} from "./constants.js";

function generateTabId() {
  try {
    if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
      return crypto.randomUUID();
    }
  } catch (_err) {
    // Fallback below
  }
  return "tab-" + String(Date.now()) + "-" + String(Math.random()).slice(2, 10);
}

class TabSyncCoordinator {
  constructor() {
    this.tabId = generateTabId();
    this.tabEventListeners = new Set();
    this.syncChannel = null;
    this.syncLockRelease = null;
    this.syncLockKey = null;
    this.syncLockAttemptSeq = 0;
    this.syncLockHeartbeatMs = SYNC_LOCK_HEARTBEAT_MS;

    if (typeof BroadcastChannel === "function") {
      try {
        this.syncChannel = new BroadcastChannel(SYNC_CHANNEL_NAME);
        if (typeof this.syncChannel.unref === "function") {
          this.syncChannel.unref();
        }
        this.syncChannel.onmessage = (event) => {
          const data = event && event.data;
          if (!data || typeof data !== "object" || data.senderTabId === this.tabId) {
            return;
          }
          if (typeof data.payload === "string") {
            this.emitTabEvent(data.payload);
          }
        };
      } catch (_err) {
        this.syncChannel = null;
      }
    }
  }

  emitTabEvent(payloadJson) {
    for (const listener of this.tabEventListeners) {
      try {
        listener(payloadJson);
      } catch (err) {
        console.error("[tamatsuzura] Tab sync listener failed:", err);
      }
    }
  }

  subscribeTabEvents(callback) {
    if (typeof callback !== "function") {
      return () => {};
    }
    this.tabEventListeners.add(callback);
    return () => {
      this.tabEventListeners.delete(callback);
    };
  }

  broadcastTabEvent(payloadJson) {
    if (!this.syncChannel || typeof payloadJson !== "string") {
      return;
    }
    try {
      this.syncChannel.postMessage({
        senderTabId: this.tabId,
        payload: payloadJson,
      });
    } catch (_err) {
      // Ignore broadcast errors (e.g. channel closed on unload)
    }
  }

  async acquireSyncLock(ownerId) {
    const key = SYNC_WEB_LOCK_PREFIX + String(ownerId || "default");
    if (this.syncLockKey === key && this.syncLockRelease) {
      return true;
    }
    this.releaseSyncLock();
    const attemptSeq = ++this.syncLockAttemptSeq;

    if (typeof navigator !== "undefined" && navigator.locks && typeof navigator.locks.request === "function") {
      try {
        return await new Promise((resolve) => {
          let settled = false;
          navigator.locks
            .request(key, { ifAvailable: true }, (lock) => {
              if (!lock || attemptSeq !== this.syncLockAttemptSeq) {
                if (!settled) {
                  settled = true;
                  resolve(false);
                }
                return;
              }
              return new Promise((releaseLock) => {
                this.syncLockKey = key;
                this.syncLockRelease = () => {
                  this.syncLockKey = null;
                  this.syncLockRelease = null;
                  releaseLock();
                };
                if (!settled) {
                  settled = true;
                  resolve(true);
                }
              });
            })
            .catch(() => {
              if (!settled) {
                settled = true;
                resolve(true);
              }
            });
        });
      } catch (_err) {
        return true;
      }
    }

    // Fallback lease via localStorage when Web Locks API is unavailable
    try {
      if (typeof localStorage === "undefined") {
        return true;
      }
      const storageKey = SYNC_LOCK_STORAGE_PREFIX + String(ownerId || "default");
      const now = Date.now();
      const raw = localStorage.getItem(storageKey);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (parsed && parsed.tabId !== this.tabId && typeof parsed.expiresAt === "number" && parsed.expiresAt > now) {
          return false;
        }
      }
      const lease = { tabId: this.tabId, expiresAt: now + SYNC_LOCK_LEASE_MS };
      localStorage.setItem(storageKey, JSON.stringify(lease));
      const heartbeatMs =
        typeof this.syncLockHeartbeatMs === "number" && this.syncLockHeartbeatMs > 0
          ? this.syncLockHeartbeatMs
          : SYNC_LOCK_HEARTBEAT_MS;
      let heartbeatTimer = null;
      const stopHeartbeat = () => {
        if (heartbeatTimer !== null) {
          clearInterval(heartbeatTimer);
          heartbeatTimer = null;
        }
      };
      if (typeof setInterval === "function") {
        heartbeatTimer = setInterval(() => {
          if (this.syncLockKey !== key) {
            stopHeartbeat();
            return;
          }
          try {
            const curRaw = localStorage.getItem(storageKey);
            if (!curRaw) {
              stopHeartbeat();
              return;
            }
            const cur = JSON.parse(curRaw);
            if (!cur || cur.tabId !== this.tabId) {
              stopHeartbeat();
              return;
            }
            const refreshed = { tabId: this.tabId, expiresAt: Date.now() + SYNC_LOCK_LEASE_MS };
            localStorage.setItem(storageKey, JSON.stringify(refreshed));
          } catch (_err) {
            stopHeartbeat();
          }
        }, heartbeatMs);
        if (heartbeatTimer && typeof heartbeatTimer.unref === "function") {
          heartbeatTimer.unref();
        }
      }
      this.syncLockKey = key;
      this.syncLockRelease = () => {
        stopHeartbeat();
        try {
          const curRaw = localStorage.getItem(storageKey);
          if (curRaw) {
            const cur = JSON.parse(curRaw);
            if (cur && cur.tabId === this.tabId) {
              localStorage.removeItem(storageKey);
            }
          }
        } catch (_err) {
          // Ignore storage errors
        }
        this.syncLockKey = null;
        this.syncLockRelease = null;
      };
      return true;
    } catch (_err) {
      return true;
    }
  }

  releaseSyncLock() {
    this.syncLockAttemptSeq += 1;
    if (typeof this.syncLockRelease === "function") {
      const fn = this.syncLockRelease;
      this.syncLockRelease = null;
      this.syncLockKey = null;
      try {
        fn();
      } catch (_err) {
        // Ignore release errors
      }
    }
  }

  dispose() {
    if (this.syncChannel && typeof this.syncChannel.close === "function") {
      try {
        this.syncChannel.close();
      } catch (_err) {
        // Ignore close errors
      }
      this.syncChannel = null;
    }
    this.tabEventListeners.clear();
    this.releaseSyncLock();
  }
}

export { TabSyncCoordinator, generateTabId };
