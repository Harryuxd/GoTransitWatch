/**
 * Cloud Ask GO — Gemini (Google AI) with Server-Sent Events for the iOS sheet.
 *
 * Riders' questions are grounded in a client-built FACTS pack from live GO /
 * Metrolinx APIs. The model must not invent schedules. API keys stay server-side
 * (GEMINI_API_KEY). Global monthly budget via Upstash Redis protects a fixed
 * Gemini spend cap (~$20/mo).
 *
 * Client SSE stays OpenAI-shaped (`choices[0].delta.content`) so the app parser
 * does not need a Gemini-specific decoder.
 */

import type { IncomingMessage, ServerResponse } from "node:http";
import {
  assertAuthorized,
  handleError,
  readJsonBody,
  sendJson,
} from "../../lib/auth.js";
import {
  ASSISTANT_CAPACITY_MESSAGE,
  isAssistantDisabled,
  reserveAssistantSlot,
} from "../../lib/assistant-budget.js";

interface AssistantBody {
  question?: string;
  facts?: string;
  fromCode?: string | null;
  toCode?: string | null;
  nearestCode?: string | null;
  /** When true (default), stream SSE deltas. When false, return JSON `{ answer }`. */
  stream?: boolean;
}

interface GeminiConfig {
  apiKey: string;
  model: string;
}

function buildSystemPrompt(body: AssistantBody): string {
  const contextBits = [
    body.fromCode ? `Trips FROM=${body.fromCode}` : null,
    body.toCode ? `Trips TO=${body.toCode}` : null,
    body.nearestCode ? `Nearest hint=${body.nearestCode}` : null,
  ]
    .filter(Boolean)
    .join(" · ");

  return [
    "You are Ask GO — a practical GO Transit ride helper (not a chatty chatbot).",
    "Lead with what the rider should do next: board where, which train, or which alternate station / Union transfer.",
    "Reply in at most 3 short sentences. Answer ONLY using the FACTS block (live GO / Metrolinx data).",
    "If FACTS include ACTION, alternate stations, or a Union transfer, state that clearly — never stop at “no trains.”",
    "Never invent times, platforms, parking counts, or alerts.",
    "Do NOT add parking, amenities, washrooms, Zipcar, or elevator alerts unless the question asks for them.",
    "If FACTS list trains for tomorrow or a clock time, use that — do not say “right now” when they asked for later.",
    "The app UI already shows live train cards for trips in FACTS — briefly confirm; do not re-list a long schedule.",
    "If FACTS list resolved stations (e.g. Bramalea GO, Exhibition GO), treat them as correct — never say unrecognized or swap stations.",
    "If facts are missing, say you don't have that live data.",
    "Do not claim to be Metrolinx.",
    contextBits ? `Rider context: ${contextBits}` : "",
  ]
    .filter(Boolean)
    .join(" ");
}

function resolveGeminiConfig(): GeminiConfig | { error: string } {
  const apiKey = (
    process.env.GEMINI_API_KEY?.trim() ||
    process.env.GOOGLE_API_KEY?.trim() ||
    process.env.ASSISTANT_API_KEY?.trim() ||
    ""
  );
  if (!apiKey) {
    return { error: "GEMINI_API_KEY is not configured" };
  }
  // Flash-class model keeps cost low under a fixed monthly budget.
  const model =
    process.env.ASSISTANT_MODEL?.trim() ||
    process.env.GEMINI_MODEL?.trim() ||
    "gemini-2.0-flash";
  return { apiKey, model };
}

function geminiEndpoint(model: string, stream: boolean): string {
  const action = stream ? "streamGenerateContent" : "generateContent";
  const qs = stream ? "?alt=sse" : "";
  return `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:${action}${qs}`;
}

function geminiRequestBody(system: string, question: string, facts: string) {
  return {
    systemInstruction: {
      parts: [{ text: system }],
    },
    contents: [
      {
        role: "user",
        parts: [
          {
            text: `FACTS (authoritative live GO data):\n${facts}\n\nQUESTION:\n${question}`,
          },
        ],
      },
    ],
    generationConfig: {
      temperature: 0.2,
      maxOutputTokens: 220,
    },
  };
}

/** OpenAI-compatible chunk the iOS client already understands. */
function openaiDeltaSSE(text: string): string {
  return `data: ${JSON.stringify({
    choices: [{ delta: { content: text } }],
  })}\n\n`;
}

function extractGeminiText(payload: unknown): string {
  if (!payload || typeof payload !== "object") return "";
  const candidates = (payload as { candidates?: unknown }).candidates;
  if (!Array.isArray(candidates) || candidates.length === 0) return "";
  const content = (candidates[0] as { content?: { parts?: Array<{ text?: string }> } })
    ?.content;
  const parts = content?.parts;
  if (!Array.isArray(parts)) return "";
  return parts.map((p) => p.text ?? "").join("");
}

async function streamGemini(
  res: ServerResponse,
  config: GeminiConfig,
  system: string,
  question: string,
  facts: string
): Promise<void> {
  const upstream = await fetch(geminiEndpoint(config.model, true), {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      // AQ. / AIza keys: use x-goog-api-key — never Authorization Bearer on generateContent.
      "x-goog-api-key": config.apiKey,
    },
    body: JSON.stringify(geminiRequestBody(system, question, facts)),
  });

  if (!upstream.ok || !upstream.body) {
    const raw = (await upstream.json().catch(() => ({}))) as {
      error?: { message?: string };
    };
    sendJson(res, 502, {
      error: raw.error?.message || `Gemini error (${upstream.status})`,
    });
    return;
  }

  res.statusCode = 200;
  res.setHeader("Content-Type", "text/event-stream; charset=utf-8");
  res.setHeader("Cache-Control", "no-cache, no-transform");
  res.setHeader("Connection", "keep-alive");
  res.setHeader("X-Accel-Buffering", "no");
  res.write(`event: meta\ndata: ${JSON.stringify({ model: config.model, provider: "gemini" })}\n\n`);

  const reader = upstream.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";

  var emitted = "";

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });

    const parts = buffer.split("\n");
    buffer = parts.pop() ?? "";
    for (const line of parts) {
      const trimmed = line.trimEnd();
      if (!trimmed.startsWith("data:")) continue;
      const payload = trimmed.slice(5).trim();
      if (!payload || payload === "[DONE]") continue;
      try {
        const json = JSON.parse(payload) as unknown;
        const text = extractGeminiText(json);
        if (!text) continue;
        // Gemini may send deltas or growing prefixes — only forward new suffix.
        let delta = text;
        if (text.startsWith(emitted)) {
          delta = text.slice(emitted.length);
          emitted = text;
        } else {
          emitted += text;
        }
        if (delta) {
          res.write(openaiDeltaSSE(delta));
        }
      } catch {
        // Ignore partial / non-JSON keepalives.
      }
    }
  }

  if (buffer.trim().startsWith("data:")) {
    const payload = buffer.trim().slice(5).trim();
    try {
      const text = extractGeminiText(JSON.parse(payload) as unknown);
      if (text) res.write(openaiDeltaSSE(text));
    } catch {
      // ignore
    }
  }

  res.write("data: [DONE]\n\n");
  res.end();
}

async function completeGemini(
  res: ServerResponse,
  config: GeminiConfig,
  system: string,
  question: string,
  facts: string
): Promise<void> {
  const response = await fetch(geminiEndpoint(config.model, false), {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-goog-api-key": config.apiKey,
    },
    body: JSON.stringify(geminiRequestBody(system, question, facts)),
  });

  const raw = (await response.json()) as {
    error?: { message?: string };
    candidates?: unknown;
  };
  if (!response.ok) {
    sendJson(res, 502, {
      error: raw.error?.message || `Gemini error (${response.status})`,
    });
    return;
  }

  const answer = extractGeminiText(raw).trim();
  if (!answer) {
    sendJson(res, 502, { error: "Empty model response" });
    return;
  }

  sendJson(res, 200, { answer, model: config.model, provider: "gemini" });
}

export default async function handler(
  req: IncomingMessage,
  res: ServerResponse
): Promise<void> {
  try {
    if (req.method !== "POST") {
      sendJson(res, 405, { error: "Method not allowed" });
      return;
    }

    assertAuthorized(req);
    const body = await readJsonBody<AssistantBody>(req);
    const question = (body.question ?? "").trim();
    const facts = (body.facts ?? "").trim();
    if (!question) {
      sendJson(res, 400, { error: "question is required" });
      return;
    }
    if (!facts) {
      sendJson(res, 400, { error: "facts pack is required" });
      return;
    }

    if (isAssistantDisabled()) {
      sendJson(res, 503, { error: ASSISTANT_CAPACITY_MESSAGE });
      return;
    }

    const slot = await reserveAssistantSlot();
    if (!slot.ok) {
      sendJson(res, 503, { error: ASSISTANT_CAPACITY_MESSAGE });
      return;
    }

    const config = resolveGeminiConfig();
    if ("error" in config) {
      sendJson(res, 503, { error: config.error });
      return;
    }

    const system = buildSystemPrompt(body);
    const wantsStream = body.stream !== false;

    if (wantsStream) {
      await streamGemini(res, config, system, question, facts);
    } else {
      await completeGemini(res, config, system, question, facts);
    }
  } catch (error) {
    if (res.headersSent) {
      try {
        res.end();
      } catch {
        // ignore
      }
      return;
    }
    handleError(res, error);
  }
}
