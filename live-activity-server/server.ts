/**
 * Local dev HTTP entry. Production runs the api/* handlers on Vercel, with an
 * external cron hitting /api/cron/poll. Locally, hit that path yourself to poll.
 */

import http from "node:http";
import announcementsHandler from "./api/announcements/index.js";
import type { IncomingMessage, ServerResponse } from "node:http";
import alertSubscriptionsHandler from "./api/alert-subscriptions/index.js";
import dataIssuesHandler from "./api/data-issues/index.js";
import stationWeatherHandler from "./api/station-weather/index.js";
import mapsTokenHandler from "./api/maps-token/index.js";
import stationsHandler from "./api/stations/index.js";
import closuresHandler from "./api/closures/index.js";
import sessionsHandler from "./api/sessions/index.js";
import scheduledStartsHandler from "./api/scheduled-starts/index.js";
import pollHandler from "./api/cron/poll.js";
import qaReportHandler from "./api/qa/report.js";
import { sendJson } from "./lib/auth.js";

const port = Number(process.env.PORT ?? "8080");

function route(
  req: IncomingMessage,
  res: ServerResponse,
  pathname: string
): Promise<void> | void {
  if (pathname === "/health" || pathname === "/") {
    sendJson(res, 200, {
      ok: true,
      service: "go-tracker-live-activity",
      scheduler: "external-cron",
    });
    return;
  }
  if (pathname === "/api/alert-subscriptions") {
    return alertSubscriptionsHandler(req, res);
  }
  if (pathname === "/api/announcements") return announcementsHandler(req, res);
  if (pathname === "/api/data-issues") {
    return dataIssuesHandler(req, res);
  }
  if (pathname === "/api/station-weather") return stationWeatherHandler(req, res);
  if (pathname === "/api/maps-token") return mapsTokenHandler(req, res);
  if (pathname === "/api/stations") { return stationsHandler(req, res); }
  if (pathname === "/api/closures") return closuresHandler(req, res);
  if (pathname === "/api/sessions") {
    return sessionsHandler(req, res);
  }
  if (pathname === "/api/scheduled-starts") {
    return scheduledStartsHandler(req, res);
  }
  if (pathname === "/api/cron/poll") {
    return pollHandler(req, res);
  }
  if (pathname === "/api/qa/report") return qaReportHandler(req, res);
  sendJson(res, 404, { error: "Not found" });
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url ?? "/", `http://${req.headers.host ?? "localhost"}`);
  Promise.resolve(route(req, res, url.pathname)).catch((error) => {
    console.error("[server] unhandled", error);
    if (!res.headersSent) {
      sendJson(res, 500, { error: "Internal error" });
    }
  });
});

server.listen(port, () => {
  console.log(`[server] listening on :${port}`);
});
