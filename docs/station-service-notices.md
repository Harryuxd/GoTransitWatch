# Station maintenance and service suspensions

The directory now shows labelled maintenance/suspension chips, and station detail pages show a prominent notice banner above the overview. Both link to the full GO notice. This uses public Metrolinx notices, not rider telemetry.

- An explicit station-scoped notice must say that this station has no GO Transit/train service, name the affected station, or state that the station is closed before it receives a suspension label.
- Elevator, parking, station building and partial platform closures remain maintenance notices. A line notice about a different station cannot close this station.
- Headline dates distinguish upcoming work from work on the advertised date. Day-level dates do not establish exact hours: the banner directs riders to check the full notice for hours. Notices with past headline windows are removed; a construction *starting* date does not expire ongoing work.
- Service notice freshness is stored independently from train observation freshness. A train feed failure must not prevent collecting new notices. When notice checks are over three minutes old, status is labelled “Last reported”; it must not assert a current closure.
- No observations, zero scheduled trains and a clear notice list do not prove that a station is closed or operating normally.

The feed is not a guaranteed complete inventory of all maintenance. Follow station displays and GO announcements. Free-text date extraction is intentionally conservative; complex timing remains in the source notice. Current notices repeat across two feeds; the website deduplicates identical content.

Validation: `node --test tests/station-service-notices.test.mjs`, backend typecheck and notification regression suite.

Published November 12, 2026: backend `dpl_26j74ryUdqYaQKJBsBbrhydgQLR2`; website `ebec2435`. Production notice timestamp verified independently of train observations. Bloor and Downsview Park directory chips and Bloor mobile banner verified against current GO notices. 117 backend tests and 10 website notice tests pass; TypeScript check passes.
