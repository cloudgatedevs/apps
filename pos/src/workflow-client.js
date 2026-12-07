import { createGatewayClient } from '@cloudgatedevs/cloudgate-client-react/platform';

// Public actions are an explicit allowlist, never a fallback for a failed private request.
// Both transports use the SDK's current app/environment and session refresh behavior.
export function createWorkflowClient(platform, publicRoutes = []) {
  const { gatewayUrl, projectPath, tenancyName } = platform.config;
  const publicActions = new Set(publicRoutes);
  const options = { auth: platform.auth, gatewayUrl, resolveAppIdentity: platform.resolveAppIdentity, timeoutMs: 20000 };
  const publicGateway = createGatewayClient(options);
  const privateGateway = createGatewayClient({ ...options, resolveGateway: async scope => {
    if (!tenancyName || !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(scope?.webAppId || '') || /^0{8}-0{4}-0{4}-0{4}-0{12}$/.test(scope.webAppId))
      throw new Error('Configure this Cloudgate web app and enable its API proxy before using private actions.');
    return { gatewayUrl: new URL(`/api/app-proxy/${encodeURIComponent(tenancyName)}/${scope.webAppId}`, gatewayUrl).href, proxyEnabled: true };
  } });
  const request = (path, options = {}) => {
    const route = String(path).replace(/^\//, '');
    if (!/^[a-zA-Z0-9_-]+$/.test(route) || !/^[a-zA-Z0-9_-]+$/.test(projectPath))
      throw new Error('Invalid Cloudgate action or controller path.');
    const gateway = publicActions.has(route) ? publicGateway : privateGateway;
    return gateway.request(`/${projectPath}/${route}`, options);
  };
  return {
    request,
    get: (path, options = {}) => request(path, { ...options, method: 'GET' }),
    post: (path, body, options = {}) => request(path, { ...options, method: 'POST', body }),
    put: (path, body, options = {}) => request(path, { ...options, method: 'PUT', body }),
    delete: (path, options = {}) => request(path, { ...options, method: 'DELETE' }),
  };
}
