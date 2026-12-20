// Single runtime namespace registry (`globalThis.__tamatsuzura`) for all browser bridges.

export function ensureTamatsuzuraNamespace() {
  if (typeof globalThis === "undefined") {
    return { config: {} };
  }
  if (
    !globalThis.__tamatsuzura ||
    typeof globalThis.__tamatsuzura !== "object" ||
    Array.isArray(globalThis.__tamatsuzura)
  ) {
    globalThis.__tamatsuzura = { config: {} };
  } else if (
    !globalThis.__tamatsuzura.config ||
    typeof globalThis.__tamatsuzura.config !== "object"
  ) {
    globalThis.__tamatsuzura.config = {};
  }
  return globalThis.__tamatsuzura;
}

export function getBridge(name) {
  if (typeof globalThis === "undefined" || !globalThis.__tamatsuzura) {
    return null;
  }
  const value = globalThis.__tamatsuzura[name];
  return value !== undefined ? value : null;
}

export function setBridge(name, value) {
  const ns = ensureTamatsuzuraNamespace();
  ns[name] = value;
  return value;
}

export function getConfigValue(key, externalGlobalName = null) {
  if (typeof globalThis === "undefined") {
    return undefined;
  }
  const ns = globalThis.__tamatsuzura;
  if (ns && ns.config && ns.config[key] !== undefined) {
    return ns.config[key];
  }
  if (externalGlobalName && globalThis[externalGlobalName] !== undefined) {
    return globalThis[externalGlobalName];
  }
  return undefined;
}

export function setConfigValue(key, value) {
  const ns = ensureTamatsuzuraNamespace();
  ns.config[key] = value;
  return value;
}
