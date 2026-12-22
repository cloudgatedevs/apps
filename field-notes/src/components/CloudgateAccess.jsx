/** Uses the SDK's existing owner route, so customer sessions never gain owner tools. */
export function CloudgateAccess({ floating = false }) {
  return <a className={'cloudgate-access' + (floating ? ' cloudgate-access--floating' : '')}
    href="/backoffice" aria-label="Cloudgate owner access" title="Open Cloudgate owner tools">
    <img src="/icon.svg" width="18" height="24" alt=""/>
    <span className={floating ? 'sr-only' : undefined}>Cloudgate</span>
  </a>;
}
