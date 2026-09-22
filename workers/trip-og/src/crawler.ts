const CRAWLER =
  /bot|crawl|spider|preview|facebookexternalhit|Facebot|Twitterbot|WhatsApp|Slackbot|LinkedInBot|Discordbot|TelegramBot|Applebot|Pinterest|Embedly|Quora|vkShare|W3C_Validator/i;

export function isLinkPreviewCrawler(request: Request): boolean {
  const ua = request.headers.get('user-agent') ?? '';
  if (CRAWLER.test(ua)) return true;
  // iMessage and some Apple fetchers send no useful UA; treat HEAD on /trip as crawler-ish.
  if (request.method === 'HEAD' && new URL(request.url).pathname === '/trip') {
    return true;
  }
  return false;
}
