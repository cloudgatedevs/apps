import { createCloudgatePlatform } from '@cloudgatedevs/cloudgate-app';
import { createWebPush } from './webPush';
const env = import.meta.env;
const supplied = value => !!value && !value.includes('{{');
export const configured = supplied(env.VITE_IDP_BASE_URL) && supplied(env.VITE_IDP_API_URL) && supplied(env.VITE_IDP_TENANCY_NAME);
const platform = createCloudgatePlatform({
  idpBaseUrl: env.VITE_IDP_BASE_URL, apiUrl: env.VITE_IDP_API_URL, tenancyName: env.VITE_IDP_TENANCY_NAME,
  gatewayUrl: env.VITE_CLOUDGATE_API_URL, webAppId: env.VITE_CLOUDGATE_WEB_APP_ID,
  environment: env.VITE_CLOUDGATE_API_ENV || 'sbx', projectPath: env.VITE_CLOUDGATE_API_PROJECT,
});

let registration;
export const registerWorker = import.meta.env.PROD && 'serviceWorker' in navigator
  ? () => registration ??= navigator.serviceWorker.register('/sw.js').catch(error => { registration = null; throw error; })
  : null;
export const webPush = createWebPush(platform, registerWorker);

// Both the customer button and the SDK owner menu sign out through this client.
// Drop the subscription before the SDK clears the bearer. Offline sign-out
// must still clear the session even if the push service is unavailable.
export const cloudgate = {
  ...platform,
  auth: {
    ...platform.auth,
    async logout(options) {
      const id = platform.auth.getUser()?.id;
      if (id) await webPush.disable(id).catch(() => {});
      return platform.auth.logout(options);
    },
  },
};
