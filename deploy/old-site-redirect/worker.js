// Runs on the OLD company Cloudflare account (bloodbank-app.atlassoftware12.workers.dev).
// Old app versions check this site for updates: tell them 1.3.0 exists, and send every page to the new site.
const NEW_SITE = 'https://bloodbank-app.bloodbanknepal.workers.dev';
export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/downloads/version.json') {
      const r = await fetch(NEW_SITE + '/downloads/version.json', { cf: { cacheTtl: 300 } });
      return new Response(r.body, { status: r.status, headers: { 'content-type': 'application/json', 'access-control-allow-origin': '*' } });
    }
    return Response.redirect(NEW_SITE + url.pathname + url.search, 301);
  },
};
