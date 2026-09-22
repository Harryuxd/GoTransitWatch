const allowedOrigins = new Set([
  'https://gotrainwatch.ca',
  'https://www.gotrainwatch.ca',
  'https://alive-orchid-139333.framer.app',
]);

export function applyCors(req, res) {
  const origin = req.headers?.origin;
  if (origin && allowedOrigins.has(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Accept');
}
