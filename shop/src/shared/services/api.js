// Private workflows use the app API proxy; public actions never receive signing credentials.
import { createWorkflowClient } from '../../workflow-client';
import { cloudgate as platform } from '@/platform';
import { explainApiError } from './api-error';

const trimSlashes = (value) => String(value ?? '').trim().replace(/^\/+|\/+$/g, '');

const GATEWAY_URL = String(import.meta.env.VITE_CLOUDGATE_API_URL ?? '')
  .trim()
  .replace(/\/+$/, '');

/** Publish slot the app is pointed at — "sbx" or "prod". */
export const apiEnv = trimSlashes(import.meta.env.VITE_CLOUDGATE_API_ENV) || 'sbx';

const API_PROJECT = trimSlashes(import.meta.env.VITE_CLOUDGATE_API_PROJECT) || 'shop';

/** Fully composed request base, e.g. https://apps.example.com/sbx/api */
export const apiBaseUrl = GATEWAY_URL ? [GATEWAY_URL, apiEnv, API_PROJECT].join('/') : '';

export const apiConfigured = Boolean(apiBaseUrl);

const cloudgate = apiConfigured ? createWorkflowClient(platform, ["catalog", "pages", "payments", "cart", "checkout", "contact", "newsletter", "payment-status"]) : null;

function ensureConfigured() {
  if (!cloudgate) throw new Error('VITE_CLOUDGATE_API_URL is not configured.');
}

async function withApiErrors(run) {
  try { return await run(); } catch (error) { throw explainApiError(error); }
}

export const api = {
  /** GET {base}{path}?...params -> unwrapped workflow result. */
  async get(path, params, opts) {
    ensureConfigured();
    return withApiErrors(() => cloudgate.get(path, { ...opts, params }));
  },
  /** POST {base}{path} with a JSON body -> unwrapped workflow result. */
  async post(path, body, opts) {
    ensureConfigured();
    return withApiErrors(() => cloudgate.post(path, body, opts));
  },
  /** PUT {base}{path} with a JSON body -> unwrapped workflow result. */
  async put(path, body, opts) {
    ensureConfigured();
    return withApiErrors(() => cloudgate.put(path, body, opts));
  },
  /** DELETE {base}{path} -> unwrapped workflow result. */
  async del(path, opts) {
    ensureConfigured();
    return withApiErrors(() => cloudgate.delete(path, opts));
  },
  /** The app workflow transport, for advanced cases. */
  get client() {
    ensureConfigured();
    return cloudgate;
  },
};
