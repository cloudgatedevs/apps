import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { ArrowLeft, Bell, Inbox, RefreshCw } from 'lucide-react';
import { RequireAuth, useAuthContext, useCloudgate } from '@cloudgatedevs/cloudgate-client-react/react';
import { browserAlerts } from './webPush';

export const inboxNavigation = { to: '/inbox', label: 'Inbox & alerts', group: 'Account', icon: Inbox };

export function InboxPage({ admin = false }) {
  const { currentUser } = useAuthContext();
  const id = currentUser?.user?.id;
  return <RequireAuth>{id != null && <Messages key={id} userId={id} admin={admin} />}</RequireAuth>;
}

function BrowserAlerts({ userId, client }) {
  const alerts = browserAlerts(client);
  const [settings, setSettings] = useState(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    let active = true;
    alerts.check(userId).then(result => { if (active) setSettings(result); });
    return () => { active = false; };
  }, [alerts, userId]);

  async function update(action) {
    setBusy(true);
    try {
      if (action === 'enable') setSettings(await alerts.enable(userId, settings.key));
      else {
        if (action === 'disable') await alerts.disable(userId);
        setSettings(await alerts.check(userId));
      }
    } catch {
      setSettings({ ...settings, retry: true, message: 'Could not update alerts. Check notification permissions and try again.' });
    } finally { setBusy(false); }
  }

  return <section aria-label="Browser alerts" className="card space-y-3 p-5">
    <h2 className="flex items-center gap-2 text-base font-semibold"><Bell size={18} aria-hidden="true" />Browser alerts</h2>
    <p className="text-sm text-mist-muted" role="status">{settings?.message || (!settings ? 'Checking availability…' : settings.enabled
      ? 'Alerts are on for this browser. Signing out turns them off.'
      : 'Get a short alert on this device when a message arrives. Message details stay in your inbox.')}</p>
    <div className="flex flex-wrap gap-2">
      {settings?.enabled
        ? <button type="button" disabled={busy} className="btn-ghost" onClick={() => update('disable')}>Turn off alerts</button>
        : settings?.key && <button type="button" disabled={busy} className="btn-primary" onClick={() => update('enable')}>Turn on alerts</button>}
      {settings?.retry && <button type="button" disabled={busy} className="btn-ghost" onClick={() => update('retry')}>Try again</button>}
    </div>
  </section>;
}

const pageSize = 10;
function Messages({ userId, admin }) {
  const { client, metadata } = useCloudgate();
  const api = client.notifications;
  const [page, setPage] = useState(0);
  const [inbox, setInbox] = useState(null);
  const [error, setError] = useState('');
  const [reading, setReading] = useState(false);
  const [revision, setRevision] = useState(0);
  const refresh = () => setRevision(value => value + 1);
  useEffect(() => {
    const receive = event => { if (event.data?.type === 'REFRESH_INBOX') refresh(); };
    window.addEventListener('focus', refresh);
    navigator.serviceWorker?.addEventListener('message', receive);
    return () => {
      window.removeEventListener('focus', refresh);
      navigator.serviceWorker?.removeEventListener('message', receive);
    };
  }, []);
  useEffect(() => {
    let active = true;
    setError('');
    api.list({ skip: page * pageSize, take: pageSize }).then(result => {
      if (!Array.isArray(result?.items)) throw new Error('Invalid inbox');
      if (active) setInbox(result);
    }).catch(() => { if (active) setError('Could not load your messages. Try refreshing the inbox.'); });
    return () => { active = false; };
  }, [api, page, revision]);

  async function markRead(id) {
    setReading(true);
    try { await api.read(id); refresh(); }
    catch { setError('Could not mark this message as read. Please try again.'); }
    finally { setReading(false); }
  }
  function changePage(next) { setInbox(null); setPage(next); }
  return <div className="mx-auto w-full max-w-2xl space-y-5 px-4 py-8 text-mist">
    <Link to={admin ? '/admin' : '/'} className="inline-flex items-center gap-2 text-sm text-accent"><ArrowLeft size={16} aria-hidden="true" />{admin ? 'Back office' : metadata.name}</Link>
    <div className="flex items-center justify-between gap-2">
      <h1 className="text-2xl font-semibold">Your inbox</h1>
      <button type="button" className="btn-ghost" aria-label="Refresh inbox" onClick={refresh}><RefreshCw size={17} /></button>
    </div>
    <BrowserAlerts userId={userId} client={client} />
    {error && <p role="alert" className="text-sm">{error}</p>}
    {!error && !inbox && <p role="status">Loading your inbox…</p>}
    {inbox?.items.length === 0 && <p className="text-mist-muted">No messages yet.</p>}
    {inbox?.items.map(item => <article key={item.id} className="card space-y-2 break-words p-5">
      <div className="flex flex-wrap items-center gap-2 text-xs text-mist-muted">
        {!item.isRead && <span className="font-semibold text-accent">Unread</span>}
        {item.creationTime && <time dateTime={item.creationTime}>{new Date(item.creationTime).toLocaleString()}</time>}
      </div>
      <h2 className="font-semibold">{item.title}</h2>
      <p className="whitespace-pre-wrap text-sm">{item.body}</p>
      {!item.isRead && <button type="button" className="btn-ghost" disabled={reading} onClick={() => markRead(item.id)}>Mark as read</button>}
    </article>)}
    {(page > 0 || inbox?.totalCount > pageSize) && <div className="flex justify-between gap-2">
      <button type="button" disabled={!page} className="btn-ghost" onClick={() => changePage(page - 1)}>Newer</button>
      <button type="button" disabled={!inbox || (page + 1) * pageSize >= inbox.totalCount} className="btn-ghost" onClick={() => changePage(page + 1)}>Older</button>
    </div>}
  </div>;
}
