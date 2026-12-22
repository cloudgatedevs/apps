// Cloudgate extracts one app directory per installation. Keep each distribution
// self-contained and verify it against the reference copy in Shop in CI.
import { copyFile } from 'node:fs/promises';

for (const app of ['pos', 'booking', 'jobs', 'courses', 'events']) {
  for (const file of ['public/sw.js', 'src/webPush.js', 'src/Inbox.jsx']) {
    await copyFile(new URL('../shop/' + file, import.meta.url), new URL('../' + app + '/' + file, import.meta.url));
  }
}
