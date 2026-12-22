// Framework-independent adapter for Cloudgate's authenticated IdP client.
// One browser subscription belongs to one account on this origin at a time.
const consent = 'cloudgate-web-push-owner-v1';
const removing = 'removing:';

function decodeKey(value) {
  const base64 = value.replace(/-/g, '+').replace(/_/g, '/');
  const bytes = Uint8Array.from(atob(base64.padEnd(Math.ceil(base64.length / 4) * 4, '=')), c => c.charCodeAt(0));
  if (bytes.length !== 65 || bytes[0] !== 4) throw new Error('Invalid application server key');
  return bytes;
}

function serialize(subscription) {
  const { endpoint, keys } = subscription.toJSON();
  return { endpoint, keys: { p256dh: keys.p256dh, auth: keys.auth } };
}

export function createWebPush(client, getWorker) {
  const supported = getWorker && globalThis.isSecureContext && 'PushManager' in globalThis && 'Notification' in globalThis;
  const unavailable = { message: 'Browser alerts need a supported browser and a secure connection. On iPhone or iPad, open the app from your Home Screen.' };
  const blocked = { message: 'Alerts are blocked. Allow notifications in your browser settings to turn them on.' };
  const user = () => String(client.auth.getUser()?.id || '');
  const request = (action, scope, subscription) => client.request('notifications/push/' + action, {
    body: { ...scope, ...(subscription && { subscription: serialize(subscription) }) }, timeoutMs: 5000,
  });
  async function identity(id) {
    const { environment, webAppId } = await client.resolveAppIdentity();
    const env = { prod: 'prod', production: 'prod', sbx: 'sbx', sandbox: 'sbx' }[environment];
    if (!env || !id || user() !== String(id)) throw new Error('Session changed');
    const scope = { platform: 'web', appId: location.hostname.toLowerCase(), environment: env };
    const owner = JSON.stringify([client.config.apiUrl, client.auth.tenancyName, webAppId, scope, user()]);
    return { scope, owner, userId: String(id) };
  }

  // Serialize renewals, account changes and logout, including across tabs.
  let active;
  let pending = Promise.resolve();
  function exclusive(task) {
    if (navigator.locks) return navigator.locks.request(consent, task);
    const result = pending.then(task);
    pending = result.catch(() => {});
    return result;
  }

  async function remove(current, manager, subscription) {
    // Mark removal before any browser or network operation. A failed attempt
    // must be retried without treating the old account as still opted in.
    const stored = localStorage.getItem(consent) || '';
    const owner = stored.startsWith(removing) ? stored.slice(removing.length) : stored;
    active = null;
    const marker = removing + owner;
    localStorage.setItem(consent, marker);
    manager ??= (await navigator.serviceWorker.getRegistration('/'))?.pushManager;
    subscription ??= await manager?.getSubscription();
    if (subscription) {
      // Only the original signed-in owner can unregister on the server.
      const remote = current?.owner === owner && user() === current.userId
        ? request('unregister', current.scope, subscription).catch(() => false) : null;
      if (!await subscription.unsubscribe() && await manager.getSubscription())
        throw new Error('Browser subscription is still active');
      await remote;
    }
    if (localStorage.getItem(consent) === marker) localStorage.removeItem(consent);
  }

  async function register(id, manager, key, optIn) {
    const current = await identity(id);
    const { scope, owner } = current;
    const renewing = localStorage.getItem(consent) === owner;
    if (!optIn && !renewing) return { key };
    let subscription = await manager.getSubscription();
    const oldKey = subscription?.options?.applicationServerKey;
    const sameKey = oldKey && oldKey.byteLength === key.length && new Uint8Array(oldKey).every((b, i) => key[i] === b);
    if (subscription && (!renewing || !sameKey)) {
      await remove(current, manager, subscription);
      subscription = null;
    }
    const created = !subscription;
    subscription ??= await manager.subscribe({ userVisibleOnly: true, applicationServerKey: key });
    try {
      if (user() !== String(id)) throw new Error('Session changed');
      const response = await request('register', scope, subscription);
      if (!response?.registered) throw new Error('Registration failed');
      if (user() !== String(id)) throw new Error('Session changed');
      active = { ...current, subscription };
      localStorage.setItem(consent, owner);
      return { enabled: true, key };
    } catch (error) {
      if (created) await remove(null, manager, subscription);
      throw error;
    }
  }

  async function check(id, showControls) {
    if (!supported) return unavailable;
    const previous = localStorage.getItem(consent);
    if (!previous && !showControls) return;
    const current = id ? await identity(id) : null;
    if (user() !== String(id || '')) throw new Error('Session changed');
    if (previous && previous !== current?.owner) await remove(current);
    if (!current) return;
    const optedIn = previous === current.owner;
    if (Notification.permission === 'denied' || (optedIn && Notification.permission !== 'granted')) {
      if (optedIn) await remove(current);
      if (Notification.permission === 'denied') return blocked;
    }
    if (!showControls && !optedIn) return;
    const registration = await getWorker();
    const manager = registration.pushManager;
    if (!manager) return unavailable;
    if (registration.waiting) {
      return { enabled: optedIn, message: 'Update the app below before setting up browser alerts.' };
    }
    const status = await request('status', current.scope);
    if (!status?.configured || !status.publicKey) {
      return { enabled: localStorage.getItem(consent) === current.owner, message: 'Browser alerts are unavailable for this app.' };
    }
    const key = decodeKey(status.publicKey);
    return register(id, manager, key, false);
  }

  return {
    async check(id, showControls = true) {
      try { return await exclusive(() => check(id, showControls)); }
      catch {
        let enabled = false;
        try {
          const stored = localStorage.getItem(consent);
          if (stored?.startsWith(removing)) return { retry: true, message: 'Could not turn off browser alerts. Please try again.' };
          enabled = stored === (await identity(id)).owner;
        } catch { /* No storage or session. */ }
        return { enabled, retry: true, message: 'Could not check browser alerts. Your inbox is still available.' };
      }
    },
    async enable(id, key) {
      // Ask directly in the button handler, before awaiting network or worker operations.
      const permission = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
      if (permission === 'denied') return blocked;
      if (permission !== 'granted') return { key, message: 'Alerts remain off. You can try again later.' };
      return exclusive(async () => register(id, (await getWorker()).pushManager, key, true));
    },
    beforeLogout() {
      if (!supported) return;
      const stored = localStorage.getItem(consent);
      if (!stored || stored.startsWith(removing)) return;
      localStorage.setItem(consent, removing + stored);
      const entry = active;
      active = null;
      if (!entry || entry.owner !== stored || entry.userId !== user()) return;
      const headers = client.auth.authHeader();
      if (headers.Authorization) {
        const url = client.config.apiUrl + '/api/idp/' + encodeURIComponent(client.auth.tenancyName);
        fetch(url + '/notifications/push/unregister', {
          method: 'POST', credentials: 'omit', redirect: 'error', keepalive: true,
          headers: { ...headers, 'Content-Type': 'application/json' },
          body: JSON.stringify({ ...entry.scope, subscription: serialize(entry.subscription) }),
        }).catch(() => {});
      }
      // Session reconciliation retries if the tab closes before this completes.
      entry.subscription.unsubscribe().catch(() => {});
    },
    async disable(id) {
      return exclusive(async () => {
        if (!supported) return;
        const stored = localStorage.getItem(consent);
        if (!stored) return;
        const current = await identity(id);
        if (stored === current.owner || stored.startsWith(removing)) return remove(current);
      });
    },
  };
}

// The React SDK clears credentials synchronously and some apps navigate on the
// same click. Issue the authenticated unregister before that happens. Retain
// neither the bearer nor the subscription in application storage.
const adapters = new WeakMap();
export function browserAlerts(client) {
  return adapters.get(client);
}

export function installBrowserAlerts(client) {
  if (adapters.has(client)) return;
  let worker;
  const getWorker = import.meta.env.PROD && 'serviceWorker' in navigator && globalThis.isSecureContext
    ? () => worker ??= navigator.serviceWorker.register('/sw.js').then(() => navigator.serviceWorker.ready)
        .catch(error => { worker = null; throw error; })
    : null;
  const alerts = createWebPush(client, getWorker);
  adapters.set(client, alerts);
  if (!getWorker) return;
  getWorker().catch(() => {}); // Do not block sign-in if workers are unavailable.

  let lastUser;
  function reconcile(session) {
    const id = session?.user?.id || '';
    if (lastUser === id) return;
    lastUser = id;
    // The authenticated inbox performs its own check, including renewals.
    if (!id || !['/account/inbox', '/admin/inbox'].includes(location.pathname))
      void alerts.check(id, false);
  }
  const initialize = client.initialize;
  client.initialize = async options => {
    const session = await initialize(options);
    reconcile(session);
    return session;
  };
  client.auth.subscribe(reconcile);
  const logout = client.auth.logout;
  client.auth.logout = options => {
    try { alerts.beforeLogout(); } catch { /* Local sign-out must always succeed. */ }
    return logout(options);
  };
}
