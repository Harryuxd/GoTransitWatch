// AdSense is configured in Cloudflare Pages, separately from the app's AdMob ID.
export async function onRequest({ request, env, next }) {
  const publisher = env.ADSENSE_PUBLISHER_ID;
  const configured = typeof publisher === 'string' && /^ca-pub-\d{16}$/.test(publisher);
  const path = new URL(request.url).pathname;

  if (path === '/ads.txt' && configured && ['GET', 'HEAD'].includes(request.method)) {
    return new Response(request.method === 'HEAD' ? null : `google.com, ${publisher.slice(3)}, DIRECT, f08c47fec0942fa0\n`, {
      headers: { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'public, max-age=300' },
    });
  }

  const response = await next();
  // Only public content pages earn ads. Keep signup, legal, error and shared-trip pages clear.
  const eligible = path === '/' || path === '/index.html' || /^\/stations(?:\/|$)/.test(path);
  if (!configured || !eligible || response.status !== 200 || request.method !== 'GET' ||
      !response.headers.get('Content-Type')?.includes('text/html')) return response;

  const enabled = env.ADSENSE_AUTO_ADS_ENABLED === 'true';
  const nonce = btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(24))));
  const headers = new Headers(response.headers);
  // A nonce must be unique per response and must not be shared by downstream caches.
  headers.set('Cache-Control', 'no-store');
  headers.delete('ETag');
  headers.delete('Last-Modified');
  headers.delete('Content-Length');
  if (enabled) {
    // Google supports nonce-based strict CSP rather than a fixed ad-domain allowlist.
    headers.set('Content-Security-Policy', `script-src 'nonce-${nonce}' 'unsafe-inline' 'unsafe-eval' 'strict-dynamic' https:; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; frame-ancestors 'self'; form-action 'self'`);
  }
  const html = `<meta name="google-adsense-account" content="${publisher}">` + (enabled
    ? `<script nonce="${nonce}" async src="https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=${publisher}" crossorigin="anonymous"></script>`
    : '');
  const rewriter = new HTMLRewriter().on('head', {
    element(element) { element.append(html, { html: true }); },
  });
  if (enabled) rewriter.on('script', {
    element(element) { element.setAttribute('nonce', nonce); },
  });
  return rewriter.transform(new Response(response.body, { status: response.status, headers }));
}
