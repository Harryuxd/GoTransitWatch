/** Stable public station URLs shared by directory links, search and generated pages. */
export function stationSlug(station) {
  const code = String(station?.code || '').trim().toLowerCase();
  if (!/^[a-z]{2,4}$/.test(code)) return '';
  const name = String(station?.name || code).replace(/ GO$/, '').normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
  return `${name || 'station'}-${code}`;
}
export function stationPath(station) {
  const slug = stationSlug(station);
  return slug ? `/stations/${slug}/` : '/stations/';
}
