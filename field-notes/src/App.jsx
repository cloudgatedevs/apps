import { useEffect, useState } from 'react';
import { Alarm, BookmarkSimple, Compass, Moon, Mountains, Sun, User } from '@phosphor-icons/react';
import { CloudgateOwnerAccess, CloudgateOwnerBar, useCloudgateApp } from '@cloudgatedevs/cloudgate-app/react';
import { configured, webPush } from './services/cloudgate';
import { CustomerInbox } from './CustomerInbox';
import { InstallApp } from './InstallApp';
import { Modal, Page } from './components/Motion';
import { CloudgateAccess } from './components/CloudgateAccess';
import { Bookmark, Landscape, Shelf, notes } from './Notes';

const tabs = [['explore', 'Explore', Compass], ['saved', 'Saved', BookmarkSimple], ['account', 'Profile', User]];
const readTab = () => tabs.find(([id]) => location.hash === '#' + id)?.[0] || 'explore';

function usePreferences() {
  const [prefs, setPrefs] = useState(() => {
    let data;
    try { data = JSON.parse(localStorage.getItem('field-notes-v1')); } catch { /* storage is optional */ }
    return {
      dark: data?.dark ?? matchMedia('(prefers-color-scheme: dark)').matches,
      saved: notes.map(note => note.id).filter(id => Array.isArray(data?.saved) && data.saved.includes(id)),
    };
  });
  const [persistent, setPersistent] = useState(true);
  useEffect(() => {
    try { localStorage.setItem('field-notes-v1', JSON.stringify(prefs)); }
    catch { setPersistent(false); }
    document.querySelector('meta[name="theme-color"]').content = prefs.dark ? '#172725' : '#faf8f1';
  }, [prefs]);
  return { ...prefs, persistent,
    theme: () => setPrefs(prev => ({ ...prev, dark: !prev.dark })),
    toggle: id => setPrefs(({ dark, saved }) => ({
      dark, saved: saved.includes(id) ? saved.filter(value => value !== id) : [...saved, id],
    })),
  };
}

function Account({ app }) {
  const [error, setError] = useState('');
  async function authenticate() {
    setError('');
    try {
      if (app.profile) await app.signOut();
      else await app.signIn();
    } catch { setError('Could not update your session. Please try again.'); }
  }
  return <>
    <h1 className="title">Profile</h1>
    <section className="panel">
      {app.loading ? <p role="status">Checking your session…</p> : app.profile ? <>
        <h2>{app.profile.name} {app.profile.surname}</h2>
        <p>{app.profile.email}</p>
        <button className="action" onClick={authenticate}>Sign out</button>
      </> : configured ? <>
        <p>Sign in to check your inbox and manage browser alerts.</p>
        <button className="action" onClick={authenticate}>Sign in</button>
      </> : <p>Connect this app to Cloudgate to enable sign-in, your inbox and browser alerts.</p>}
      {(error || app.error) && <p role="alert">{error || app.error.message}</p>}
    </section>
    {app.profile?.id && <CustomerInbox key={app.profile.id} userId={app.profile.id}/>}
  </>;
}

function ReadingReminder() {
  const [show, setShow] = useState(false);
  const [due, setDue] = useState(null);
  const [ready, setReady] = useState(false);
  useEffect(() => {
    if (!due) return;
    const timer = setTimeout(() => { setDue(null); setReady(true); }, due - Date.now());
    return () => clearTimeout(timer);
  }, [due]);
  const tomorrow = new Date();
  tomorrow.setDate(tomorrow.getDate() + 1);
  tomorrow.setHours(9, 0, 0, 0);
  function schedule(value) { setReady(false); setDue(value); }
  return <>
    <button className="round" aria-label="Reading reminder" onClick={() => setShow(true)}>
      <Alarm size={24} weight={due ? 'fill' : 'regular'}/>
    </button>
    {ready && <button className="notice" onClick={() => setReady(false)}><span role="status">Time to read · Dismiss</span></button>}
    <Modal open={show} titleId="alarm-title" onClose={() => setShow(false)}>
      <div className="reader">
        <h2 id="alarm-title">Reading reminder</h2>
        <p>Keep this tab open for an in-app reminder. A new time replaces the previous one.</p>
        <p role="status">{due ? 'Reminder set for ' + new Date(due).toLocaleString() : ready ? 'Time to read.' : 'No reminder set.'}</p>
        <button className="action" onClick={() => schedule(Date.now() + 600000)}>In 10 minutes</button>
        <button className="action" onClick={() => schedule(+tomorrow)}>Tomorrow at 09:00</button>
        {due && <button className="action" onClick={() => schedule(null)}>Cancel reminder</button>}
      </div>
    </Modal>
  </>;
}

export function App() {
  const [tab, setTab] = useState(readTab);
  const [selected, setSelected] = useState(null);
  const { dark, theme, persistent, ...bookmarks } = usePreferences();
  const app = useCloudgateApp();
  const userId = app.profile?.id;
  useEffect(() => {
    if (configured && !app.loading) return app.client.auth.startSessionMonitor();
  }, [app.client, app.loading]);
  useEffect(() => {
    if (!configured || app.loading || app.error) return;
    const renew = () => void webPush.check(userId, false);
    if (readTab() !== 'account' || !userId) renew();
    window.addEventListener('online', renew);
    const interval = setInterval(renew, 24 * 60 * 60 * 1000);
    return () => { window.removeEventListener('online', renew); clearInterval(interval); };
  }, [app.loading, app.error, userId]);
  useEffect(() => {
    const update = () => {
      setTab(readTab());
      setSelected(null);
      window.scrollTo(0, 0);
      document.querySelector('main')?.focus({ preventScroll: true });
    };
    window.addEventListener('hashchange', update);
    return () => window.removeEventListener('hashchange', update);
  }, []);
  if (/^\/backoffice\/?$/.test(location.pathname)) return <CloudgateOwnerAccess/>;
  const owner = import.meta.env.VITE_CLOUDGATE_BUILD_PREVIEW !== 'true' && (app.can('backoffice.developer.access') || app.can('backoffice.agents.access'));
  return <div className={'customer-app' + (owner ? ' has-owner' : '')} data-dark={dark}>
    <a href="#main" className="skip" onClick={event => { event.preventDefault(); document.querySelector('main').focus(); }}>Skip to content</a>
    <header>
      <a className="brand" href="#explore"><Mountains size={34} weight="duotone"/>Field Notes</a>
      <nav className="bottom-nav" aria-label="Main navigation">
        {tabs.map(([id, label, Icon]) => <a key={id} href={'#' + id} aria-current={tab === id ? 'page' : undefined}>
          <Icon weight={tab === id ? 'fill' : 'regular'} size={22}/>{label}
        </a>)}
      </nav>
      <ReadingReminder/>
      <button className="round" aria-label={dark ? 'Use light theme' : 'Use dark theme'} onClick={theme}>
        {dark ? <Sun size={24}/> : <Moon size={24}/>}
      </button>
    </header>
    <main id="main" tabIndex={-1} className={tab === 'account' ? 'profile' : ''}>
      {!persistent && <p>Device storage is unavailable. Preferences and bookmarks last for this visit.</p>}
      {tab === 'account' ? <Account app={app}/> : <Page transitionKey={tab}>
        <Shelf savedOnly={tab === 'saved'} {...bookmarks} open={setSelected} persistent={persistent}/>
      </Page>}
      <InstallApp visible={tab === 'account'}/>
    </main>
    <footer><CloudgateAccess/></footer>
    <CloudgateOwnerBar/>
    <Modal open={!!selected} onClose={() => setSelected(null)} titleId="reader-title">
      {selected && <>
        <Landscape note={selected}/>
        <div className="reader">
          <span className="kicker">{selected.time}</span>
          <h2 id="reader-title">{selected.title}</h2>
          <p>{selected.intro}</p><p>{selected.body}</p>
          <Bookmark note={selected} {...bookmarks} label/>
        </div>
      </>}
    </Modal>
  </div>;
}
