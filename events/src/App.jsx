import { lazy, Suspense } from 'react';
import { BrowserRouter, Route } from 'react-router-dom';
import { CloudgateBackoffice } from '@cloudgatedevs/cloudgate-client-react/react';
import { cloudgate, preview } from './events/platform';
import { EVENT_PAGES, eventNavigation } from './events/navigation';
import metadata from '../template.json';
import { InboxPage, inboxNavigation } from './Inbox';
import { installBrowserAlerts } from './webPush';

installBrowserAlerts(cloudgate);
const navigation = [...eventNavigation, inboxNavigation];
const EventsPage = lazy(() => import('./events/main'));

export function App() {
  return <BrowserRouter future={{ v7_startTransition: true, v7_relativeSplatPath: true }}>
    <Suspense fallback={<p className="p-8">Opening Events…</p>}>
      <CloudgateBackoffice client={cloudgate} metadata={metadata} navigation={navigation}
        fallback="/" basePath="/admin" developerMode={!preview} publicHome={<EventsPage />}
        publicRoutes={<>
          <Route path="/account/inbox" element={<InboxPage />} />
          <Route path="/event" element={<EventsPage />} />
          <Route path="/account" element={<EventsPage section="account" />} />
        </>}>
        <Route path="inbox" element={<InboxPage admin />} />
        <Route index element={<EventsPage section="admin" />} />
        {EVENT_PAGES.filter(([page]) => page !== 'overview').map(([page]) =>
          <Route key={page} path={page} element={<EventsPage section="admin" page={page} />} />)}
      </CloudgateBackoffice>
    </Suspense>
  </BrowserRouter>;
}
