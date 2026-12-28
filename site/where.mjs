// Where the site is served: on GitHub Pages under /Agate until it has a
// domain of its own. SITE_URL and SITE_BASE change it for a build.
export const site = process.env.SITE_URL ?? 'https://zakblf.github.io';
export const base = (process.env.SITE_BASE ?? '/Agate').replace(/\/$/, '');
export const root = `${site}${base}/`;
