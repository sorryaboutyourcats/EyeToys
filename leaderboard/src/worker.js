/**
 * Cloudflare Worker API for Steam Frame Eyes (Lane Racer) online leaderboard.
 */

const BOARDS = {
  level1c: { mode: "time", minTime: 25.0, maxTime: 1800.0, raceLen: 3300.0 },
  level2c: { mode: "time", minTime: 25.0, maxTime: 1800.0, raceLen: 3400.0 },
  level3d: { mode: "nip", minTime: 28.0, maxTime: 1800.0, raceLen: 3950.0, crashNip: 100, maxNip: 8500 },
};

const BOARD_VIEWS = {
  level1c: {
    a: { id: "auto", title: "Fastest (Auto)", rule: "time + 10 s / crash", sort: "time", manualFilter: 0 },
    b: { id: "manual", title: "Fastest (Manual)", rule: "time + 10 s / crash", sort: "time", manualFilter: 1 },
  },
  level2c: {
    a: { id: "time", title: "Fastest Time", rule: "time + 10 s / crash", sort: "time" },
    b: { id: "leaps", title: "Most Leaps", rule: "leaps, then time", sort: "leaps" },
  },
  level3d: {
    a: { id: "nip", title: "Most Catnip", rule: "catnip - 100 m / crash", sort: "nip" },
    b: { id: "time", title: "Fastest Time", rule: "time + 10 s / crash", sort: "time_nip" },
  },
};

const MAX_BODY_BYTES = 16 * 1024;
const MAX_RUN_AGE_MS = 45 * 60 * 1000;
const RUN_PRUNE_AGE_MS = 2 * 60 * 60 * 1000;
const RATE_WINDOW_MS = 10 * 60 * 1000;
const MAX_STARTS_PER_WINDOW = 20;
const MAX_SCORES_PER_WINDOW = 10;
const MAX_SPLIT_SPEED_MPS = 135.0;
const WALL_CLOCK_SLACK_S = 1.5;

const enc = new TextEncoder();

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
    },
  });
}

function logInfo(message, extra = {}) {
  console.log(JSON.stringify({ level: "info", message, ...extra }));
}

function logError(message, extra = {}) {
  console.error(JSON.stringify({ level: "error", message, ...extra }));
}

async function sha256Bytes(text) {
  const digest = await crypto.subtle.digest("SHA-256", enc.encode(text));
  return new Uint8Array(digest);
}

async function sha256Hex(text) {
  const bytes = await sha256Bytes(text);
  let out = "";
  for (let i = 0; i < bytes.length; i++) {
    out += bytes[i].toString(16).padStart(2, "0");
  }
  return out;
}

async function timingSafeEqualStr(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length === 0 || b.length === 0) {
    return false;
  }
  const [da, db] = await Promise.all([sha256Bytes(a), sha256Bytes(b)]);
  let diff = 0;
  for (let i = 0; i < da.length; i++) {
    diff |= da[i] ^ db[i];
  }
  return diff === 0;
}

async function hashIp(request, salt) {
  const ip = request.headers.get("CF-Connecting-IP") || request.headers.get("x-forwarded-for") || "0.0.0.0";
  return sha256Hex(`${salt || "local-salt"}:${ip}`);
}

async function readJsonBounded(request) {
  const lenHeader = request.headers.get("content-length");
  if (lenHeader !== null) {
    const parsedLen = Number(lenHeader);
    if (!Number.isFinite(parsedLen) || parsedLen < 0 || parsedLen > MAX_BODY_BYTES) {
      return { error: "payload_too_large", status: 413 };
    }
  }
  if (!request.body) {
    return { error: "invalid_json", status: 400 };
  }
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > MAX_BODY_BYTES) {
      await reader.cancel();
      return { error: "payload_too_large", status: 413 };
    }
    chunks.push(value);
  }
  const combined = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    combined.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    const data = JSON.parse(new TextDecoder().decode(combined));
    if (!data || typeof data !== "object" || Array.isArray(data)) {
      return { error: "invalid_json_object", status: 400 };
    }
    return { data };
  } catch {
    return { error: "invalid_json", status: 400 };
  }
}

function formatEntry(row) {
  return {
    id: row.id,
    name: row.name,
    time: Number(row.time_s),
    crashes: Number(row.crashes),
    total: Number(row.total_s),
    nip: Number(row.nip),
    score: Number(row.score),
    manual: Boolean(row.manual),
    leaps: Number(row.leaps),
    style: row.style || "",
    date: new Date(Number(row.created_at)).toISOString(),
  };
}

function viewOrderSql(sortKind) {
  switch (sortKind) {
    case "leaps":
      return "leaps DESC, total_s ASC, time_s ASC, created_at ASC";
    case "nip":
      return "score DESC, time_s ASC, created_at ASC";
    case "time_nip":
      return "total_s ASC, score DESC, time_s ASC, created_at ASC";
    default:
      return "total_s ASC, time_s ASC, created_at ASC";
  }
}

async function queryView(db, board, view, limit) {
  const whereExtra = view.manualFilter !== undefined ? " AND manual = ?" : "";
  const baseParams = view.manualFilter !== undefined ? [board, view.manualFilter] : [board];
  const orderBy = viewOrderSql(view.sort);
  const [rowsRes, countRes] = await Promise.all([
    db.prepare(
      `SELECT id, name, time_s, crashes, total_s, nip, score, manual, leaps, style, created_at
       FROM scores
       WHERE board = ? AND hidden = 0${whereExtra}
       ORDER BY ${orderBy}
       LIMIT ?`
    ).bind(...baseParams, limit).all(),
    db.prepare(`SELECT COUNT(*) AS cnt FROM scores WHERE board = ? AND hidden = 0${whereExtra}`).bind(...baseParams).first(),
  ]);
  return {
    id: view.id,
    title: view.title,
    rule: view.rule,
    sort: view.sort,
    entries: (rowsRes.results || []).map(formatEntry),
    total_count: Number(countRes?.cnt || 0),
  };
}

async function computeViewRank(db, board, view, row) {
  if (view.manualFilter !== undefined && Number(row.manual) !== view.manualFilter) {
    return 0;
  }
  const whereExtra = view.manualFilter !== undefined ? " AND manual = ?" : "";
  const prefix = view.manualFilter !== undefined ? [board, view.manualFilter] : [board];
  let condSql = "";
  let condParams = [];
  if (view.sort === "leaps") {
    condSql = "(leaps > ? OR (leaps = ? AND (total_s < ? OR (total_s = ? AND (time_s < ? OR (time_s = ? AND created_at < ?))))))";
    condParams = [row.leaps, row.leaps, row.total_s, row.total_s, row.time_s, row.time_s, row.created_at];
  } else if (view.sort === "nip") {
    condSql = "(score > ? OR (score = ? AND (time_s < ? OR (time_s = ? AND created_at < ?))))";
    condParams = [row.score, row.score, row.time_s, row.time_s, row.created_at];
  } else if (view.sort === "time_nip") {
    condSql = "(total_s < ? OR (total_s = ? AND (score > ? OR (score = ? AND (time_s < ? OR (time_s = ? AND created_at < ?))))))";
    condParams = [row.total_s, row.total_s, row.score, row.score, row.time_s, row.time_s, row.created_at];
  } else {
    condSql = "(total_s < ? OR (total_s = ? AND (time_s < ? OR (time_s = ? AND created_at < ?))))";
    condParams = [row.total_s, row.total_s, row.time_s, row.time_s, row.created_at];
  }
  const res = await db.prepare(
    `SELECT COUNT(*) + 1 AS rank FROM scores WHERE board = ? AND hidden = 0${whereExtra} AND ${condSql}`
  ).bind(...prefix, ...condParams).first();
  return Number(res?.rank || 1);
}

function validateSplits(splits, raceLen, timeS) {
  if (splits === undefined || splits === null) return { ok: true };
  if (!Array.isArray(splits)) return { ok: false, reason: "splits_not_array" };
  if (splits.length === 0) return { ok: true };
  if (splits.length > 32) return { ok: false, reason: "splits_too_long" };

  let prevD = 0.0;
  let prevT = 0.0;
  for (let i = 0; i < splits.length; i++) {
    const item = splits[i];
    if (!Array.isArray(item) || item.length !== 2) {
      return { ok: false, reason: "splits_bad_tuple" };
    }
    const d = Number(item[0]);
    const t = Number(item[1]);
    if (!Number.isFinite(d) || !Number.isFinite(t) || d < 0 || t <= 0) {
      return { ok: false, reason: "splits_bad_number" };
    }
    if (d <= prevD || t <= prevT) {
      return { ok: false, reason: "splits_not_monotonic" };
    }
    const segSpeed = (d - prevD) / Math.max(t - prevT, 0.05);
    if (segSpeed > MAX_SPLIT_SPEED_MPS) {
      return { ok: false, reason: "splits_speed_exceeded" };
    }
    prevD = d;
    prevT = t;
  }
  if (prevD < raceLen - 5.0 || prevD > raceLen + 500.0) {
    return { ok: false, reason: "splits_finish_distance_invalid" };
  }
  if (prevT > timeS + 0.5) {
    return { ok: false, reason: "splits_time_mismatch" };
  }
  return { ok: true };
}

async function handleGetScores(url, env) {
  const board = url.searchParams.get("board") || "level1c";
  const cfg = BOARDS[board];
  const views = BOARD_VIEWS[board];
  if (!cfg || !views) return json({ ok: false, error: "invalid_board" }, 400);

  const rawLimit = Number(url.searchParams.get("limit") || 10);
  const limit = Math.min(50, Math.max(1, Number.isFinite(rawLimit) ? Math.trunc(rawLimit) : 10));
  const [resA, resB] = await Promise.all([
    queryView(env.DB, board, views.a, limit),
    queryView(env.DB, board, views.b, limit),
  ]);

  let me = null;
  const highlightId = url.searchParams.get("id");
  if (highlightId) {
    const row = await env.DB.prepare(
      `SELECT id, name, time_s, crashes, total_s, nip, score, manual, leaps, style, created_at
       FROM scores WHERE id = ? AND board = ? AND hidden = 0`
    ).bind(highlightId, board).first();
    if (row) {
      const [rankA, rankB] = await Promise.all([
        computeViewRank(env.DB, board, views.a, row),
        computeViewRank(env.DB, board, views.b, row),
      ]);
      me = { rank: rankA > 0 ? rankA : rankB, rank_a: rankA, rank_b: rankB, entry: formatEntry(row) };
    }
  }

  return json({
    ok: true,
    board,
    mode: cfg.mode,
    entries: resA.entries,
    total_count: resA.total_count,
    boards: { a: resA, b: resB },
    ...(me ? { me } : {}),
  });
}

async function handleRunStart(request, env, nowMs) {
  const clientKey = request.headers.get("X-Game-Key") || "";
  if (!(await timingSafeEqualStr(clientKey, env.CLIENT_KEY))) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  const parsed = await readJsonBounded(request);
  if (parsed.error) return json({ ok: false, error: parsed.error }, parsed.status);

  const board = String(parsed.data.board || "");
  if (!BOARDS[board]) return json({ ok: false, error: "invalid_board" }, 400);

  const ipHash = await hashIp(request, env.IP_SALT);
  const recent = await env.DB.prepare(
    "SELECT COUNT(*) AS cnt FROM runs WHERE ip_hash = ? AND issued_at >= ?"
  ).bind(ipHash, nowMs - RATE_WINDOW_MS).first();
  if (Number(recent?.cnt || 0) >= MAX_STARTS_PER_WINDOW) {
    return json({ ok: false, error: "rate_limited" }, 429);
  }

  await env.DB.prepare("DELETE FROM runs WHERE issued_at < ?").bind(nowMs - RUN_PRUNE_AGE_MS).run();

  const runId = crypto.randomUUID();
  await env.DB.prepare(
    "INSERT INTO runs (run_id, board, issued_at, ip_hash, used) VALUES (?, ?, ?, ?, 0)"
  ).bind(runId, board, nowMs, ipHash).run();

  logInfo("run_started", { board, run_id: runId });
  return json({ ok: true, run_id: runId, issued_at: nowMs });
}

async function handlePostScore(request, env, nowMs) {
  const clientKey = request.headers.get("X-Game-Key") || "";
  if (!(await timingSafeEqualStr(clientKey, env.CLIENT_KEY))) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  const parsed = await readJsonBounded(request);
  if (parsed.error) return json({ ok: false, error: parsed.error }, parsed.status);
  const d = parsed.data;

  const board = String(d.board || "");
  const cfg = BOARDS[board];
  if (!cfg) return json({ ok: false, error: "invalid_board" }, 400);

  const name = String(d.name || "").trim().toUpperCase();
  if (!/^[A-Z]{1,3}$/.test(name)) {
    return json({ ok: false, error: "invalid_name" }, 400);
  }

  const timeS = Math.round(Number(d.time) * 100) / 100;
  if (!Number.isFinite(timeS) || timeS < cfg.minTime || timeS > cfg.maxTime) {
    return json({ ok: false, error: "invalid_time" }, 400);
  }

  const crashes = Number(d.crashes);
  if (!Number.isInteger(crashes) || crashes < 0 || crashes > 50) {
    return json({ ok: false, error: "invalid_crashes" }, 400);
  }

  let nip = 0;
  if (cfg.mode === "nip") {
    nip = Number(d.nip);
    if (!Number.isInteger(nip) || nip < 0 || nip > cfg.maxNip) {
      return json({ ok: false, error: "invalid_nip" }, 400);
    }
  }

  const splitCheck = validateSplits(d.splits, cfg.raceLen, timeS);
  if (!splitCheck.ok) {
    return json({ ok: false, error: splitCheck.reason }, 400);
  }

  const runId = String(d.run_id || "").trim();
  if (!runId) return json({ ok: false, error: "missing_run_id" }, 400);

  const ipHash = await hashIp(request, env.IP_SALT);
  const recentScores = await env.DB.prepare(
    "SELECT COUNT(*) AS cnt FROM scores WHERE ip_hash = ? AND created_at >= ?"
  ).bind(ipHash, nowMs - RATE_WINDOW_MS).first();
  if (Number(recentScores?.cnt || 0) >= MAX_SCORES_PER_WINDOW) {
    return json({ ok: false, error: "rate_limited" }, 429);
  }

  const runRow = await env.DB.prepare(
    "SELECT run_id, board, issued_at, used FROM runs WHERE run_id = ?"
  ).bind(runId).first();
  if (!runRow) return json({ ok: false, error: "unknown_run_id" }, 400);
  if (runRow.board !== board) return json({ ok: false, error: "run_board_mismatch" }, 400);
  if (Number(runRow.used) !== 0) return json({ ok: false, error: "run_already_submitted" }, 409);

  const elapsedMs = nowMs - Number(runRow.issued_at);
  if (elapsedMs > MAX_RUN_AGE_MS) {
    return json({ ok: false, error: "run_expired" }, 400);
  }
  if (elapsedMs / 1000.0 < timeS - WALL_CLOCK_SLACK_S) {
    return json({ ok: false, error: "elapsed_time_too_short" }, 400);
  }

  const claimRes = await env.DB.prepare(
    "UPDATE runs SET used = 1 WHERE run_id = ? AND used = 0"
  ).bind(runId).run();
  if (!claimRes?.meta || claimRes.meta.changes !== 1) {
    return json({ ok: false, error: "run_already_submitted" }, 409);
  }

  const totalS = Math.round((timeS + 10.0 * crashes) * 100) / 100;
  const score = cfg.mode === "nip" ? Math.max(0, nip - cfg.crashNip * crashes) : 0;
  const manual = d.manual ? 1 : 0;
  const leaps = Number.isInteger(Number(d.leaps)) ? Math.max(0, Math.min(999, Number(d.leaps))) : 0;
  const style = String(d.style || "").slice(0, 24);
  const version = String(d.version || "").slice(0, 24);
  const id = crypto.randomUUID();

  await env.DB.prepare(
    `INSERT INTO scores (id, board, name, time_s, crashes, total_s, nip, score, manual, leaps, style, version, ip_hash, hidden, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)`
  ).bind(id, board, name, timeS, crashes, totalS, nip, score, manual, leaps, style, version, ipHash, nowMs).run();

  const rowMeta = { total_s: totalS, time_s: timeS, score, leaps, manual, created_at: nowMs };
  const views = BOARD_VIEWS[board];
  const [rankA, rankB, resA, resB] = await Promise.all([
    computeViewRank(env.DB, board, views.a, rowMeta),
    computeViewRank(env.DB, board, views.b, rowMeta),
    queryView(env.DB, board, views.a, 10),
    queryView(env.DB, board, views.b, 10),
  ]);
  const primaryRank = rankA > 0 ? rankA : rankB;
  const primaryRes = rankA > 0 ? resA : resB;

  logInfo("score_submitted", { board, id, name, rank: primaryRank, rank_a: rankA, rank_b: rankB, total_s: totalS, score, crashes, leaps, manual });
  return json({
    ok: true,
    id,
    rank: primaryRank,
    entries: primaryRes.entries,
    total_count: primaryRes.total_count,
    boards: {
      a: { ...resA, rank: rankA },
      b: { ...resB, rank: rankB },
    },
  });
}

async function checkAdminAuth(request, env) {
  const auth = request.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return false;
  return timingSafeEqualStr(auth.slice(7).trim(), env.ADMIN_TOKEN);
}

async function handleAdminGetScores(request, url, env) {
  if (!(await checkAdminAuth(request, env))) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  const board = url.searchParams.get("board") || "level1c";
  const cfg = BOARDS[board];
  if (!cfg) return json({ ok: false, error: "invalid_board" }, 400);

  const rawLimit = Number(url.searchParams.get("limit") || 50);
  const limit = Math.min(200, Math.max(1, Number.isFinite(rawLimit) ? Math.trunc(rawLimit) : 50));
  const orderBy = cfg.mode === "nip" ? "score DESC, time_s ASC" : "total_s ASC, time_s ASC";
  const res = await env.DB.prepare(
    `SELECT id, board, name, time_s, crashes, total_s, nip, score, manual, leaps, style, version, hidden, created_at
     FROM scores WHERE board = ? ORDER BY ${orderBy} LIMIT ?`
  ).bind(board, limit).all();
  return json({ ok: true, board, entries: res.results || [] });
}

async function handleAdminDeleteScore(request, scoreId, env) {
  if (!(await checkAdminAuth(request, env))) {
    return json({ ok: false, error: "unauthorized" }, 401);
  }
  const res = await env.DB.prepare("UPDATE scores SET hidden = 1 WHERE id = ?").bind(scoreId).run();
  if (!res?.meta || res.meta.changes === 0) {
    return json({ ok: false, error: "not_found" }, 404);
  }
  logInfo("score_hidden", { id: scoreId });
  return json({ ok: true, id: scoreId, hidden: true });
}

export default {
  async fetch(request, env) {
    try {
      const url = new URL(request.url);
      const nowMs = Date.now();

      if (request.method === "GET" && url.pathname === "/health") {
        return json({ ok: true, boards: Object.keys(BOARDS) });
      }
      if (request.method === "GET" && url.pathname === "/scores") {
        return await handleGetScores(url, env);
      }
      if (request.method === "POST" && url.pathname === "/run/start") {
        return await handleRunStart(request, env, nowMs);
      }
      if (request.method === "POST" && url.pathname === "/scores") {
        return await handlePostScore(request, env, nowMs);
      }
      if (request.method === "GET" && url.pathname === "/admin/scores") {
        return await handleAdminGetScores(request, url, env);
      }
      if (request.method === "DELETE" && url.pathname.startsWith("/admin/scores/")) {
        const id = decodeURIComponent(url.pathname.slice("/admin/scores/".length));
        return await handleAdminDeleteScore(request, id, env);
      }
      return json({ ok: false, error: "not_found" }, 404);
    } catch (err) {
      logError("unhandled_error", { error: err instanceof Error ? err.message : String(err) });
      return json({ ok: false, error: "internal_error" }, 500);
    }
  },
};
