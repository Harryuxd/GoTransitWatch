#!/usr/bin/env python3
"""Read the public GO station pages and record source/amenity coverage for review.

Usage: python3 scripts/audit-station-details.py --output /tmp/station-audit
The JSON snapshots preserve public source data for tests; no rider data or API keys.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
HEADER = {'User-Agent': 'GOTransitWatch/1.3 (iOS; station details audit)'}


def audit(station):
    code = station['code']
    url = f'https://www.gotransit.com/en/find-a-station/{code.lower()}/' + station.get('sourcePath', 'station-details')
    result = {'code': code, 'name': station['name'], 'url': url}
    for attempt in range(2):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=HEADER), timeout=30) as response:
                html = response.read().decode('utf-8')
                result['httpStatus'] = response.status
                result['resolvedURL'] = response.url
            match = re.search(r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>', html, re.S)
            if not match:
                result['status'] = 'missing-page-data'
                return result
            raw = json.loads(match[1])
            props = raw.get('props', {}).get('pageProps', {})
            details = props.get('stationDetails') or {}
            info = details.get('StationInfo') or {}
            facilities = props.get('facilities')
            result.update(sourceCode=info.get('Code'), sourceName=info.get('Name'), isFallback=raw.get('isFallback', False),
                          address=info.get('Address'), busAccessible=info.get('IsBussAccessible'), trainAccessible=info.get('IsTrainAccessible'),
                          parkingLots=details.get('ParkingInfo') or [], sourceAmenities=details.get('Amenities') or [],
                          facilitiesPresent=isinstance(facilities, dict),
                          facilityFlags=facilities or {}, contacts=details.get('StationContactDetails') or [],
                          staffedHours=details.get('TicketSale') or [], connectingTransit=details.get('ConnectingTransit') or [])
            result['availableFacilityKeys'] = sorted(k for k, v in (facilities or {}).items()
                if (v.get('Value') if isinstance(v, dict) else v) is True)
            result['status'] = 'ok' if str(info.get('Code', '')).upper() == code else 'wrong-station' if info.get('Code') else 'empty-page-data'
            result['snapshot'] = {'props': {'pageProps': {k: props.get(k) for k in ['stationCode', 'stationDetails', 'facilities']}},
                                  'isFallback': raw.get('isFallback', False)}
            return result
        except urllib.error.HTTPError as error:
            result.update(status='http-error', httpStatus=error.code)
            # No retries or alternate routes around access restrictions.
            if error.code in (401, 403, 404):
                return result
        except Exception as error:
            result.update(status='fetch-error', error=type(error).__name__)
        if attempt == 0:
            time.sleep(1)
    return result


def audit_with_fallback(station):
    primary = audit(station)
    if primary['status'] not in ('missing-page-data', 'empty-page-data', 'wrong-station'):
        return primary
    fallback = audit({**station, 'sourcePath': 'facilities-services-fare-sales'})
    fallback['primaryURL'] = primary['url']
    fallback['primaryStatus'] = primary['status']
    return fallback


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    stations = json.loads((ROOT / 'live-activity-server/fixtures/station-catalog.json').read_text())
    stations.append({'code': 'PA', 'name': 'Pearson Airport (UP Express)'})
    rows = []
    with ThreadPoolExecutor(max_workers=3) as pool:
        for row in pool.map(audit_with_fallback, stations):
            snapshot = row.pop('snapshot', None)
            if snapshot:
                (args.output / (row['code'] + '.json')).write_text(json.dumps(snapshot, ensure_ascii=False, indent=2) + '\n')
            rows.append(row)
            print(row['code'], row['status'], len(row.get('availableFacilityKeys', [])), flush=True)
    report = {'checkedAt': datetime.now(timezone.utc).isoformat(), 'stations': rows}
    (args.output / 'report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print('SUMMARY', json.dumps({s: sum(r['status'] == s for r in rows) for s in sorted({r['status'] for r in rows})}), flush=True)


if __name__ == '__main__':
    main()
