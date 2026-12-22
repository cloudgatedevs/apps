import { useEffect, useState } from 'react';
import { registerWorker } from './services/cloudgate';
export function InstallApp({ visible = true }) {
  const [prompt, setPrompt] = useState(null), [waiting, setWaiting] = useState(null), [installed, setInstalled] = useState(false);
  useEffect(() => {
    const install = event => { event.preventDefault(); setPrompt(event); };
    const done = () => { setPrompt(null); setInstalled(true); };
    window.addEventListener('beforeinstallprompt', install); window.addEventListener('appinstalled', done);
    let active = true;
    registerWorker?.().then(registration => {
      if (!active) return;
      if (registration.waiting) setWaiting(registration.waiting);
      registration.addEventListener('updatefound', () => { const worker = registration.installing; worker?.addEventListener('statechange', () => { if (active && worker.state === 'installed' && navigator.serviceWorker.controller) setWaiting(worker); }); });
    }).catch(() => {});
    return () => { active = false; window.removeEventListener('beforeinstallprompt', install); window.removeEventListener('appinstalled', done); };
  }, []);
  return <section className="install-card" hidden={!visible}><h2>Install Field Notes</h2><p>Add Field Notes to your home screen for easy access.</p>{installed ? <p role="status">Added to your device.</p> : prompt ? <button onClick={async () => { await prompt.prompt(); await prompt.userChoice; setPrompt(null); }}>Add to home screen</button> : <p className="subtle">Use your browser’s Install or Add to Home Screen option when available.</p>}{waiting && <button onClick={() => { navigator.serviceWorker.addEventListener('controllerchange', () => location.reload(), { once: true }); waiting.postMessage({ type: 'ACTIVATE_UPDATE' }); }}>Update app</button>}</section>;
}
