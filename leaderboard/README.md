# Steam Frame Eyes Online Leaderboard (Cloudflare Workers + D1)

This Worker powers the global Lane Racer leaderboard (`level1c`, `level2c`, `level3d`) with single-use run handshakes (`POST /run/start`), server wall-clock & split plausibility checks (`POST /scores`), hashed IP rate limiting, and admin moderation.

## One-Step Deploy

Run from PowerShell (if your Wrangler session expired, it will open `wrangler login` in your browser):

```powershell
powershell -ExecutionPolicy Bypass -File leaderboard/deploy.ps1
```

`deploy.ps1` creates the `steamframeeyes-board` D1 database (if needed), updates `database_id` in `wrangler.jsonc`, applies `schema.sql`, deploys `src/worker.js`, sets `CLIENT_KEY`, `IP_SALT`, and `ADMIN_TOKEN` via `wrangler secret put`, and smoke-tests `/health` and `/scores`.

Save the printed `ADMIN_TOKEN` safely (it is not written to git).

## Moderation

List scores (replace `<ADMIN_TOKEN>` with your saved secret):

```powershell
Invoke-RestMethod -Uri "https://steamframeeyes-board.sorryaboutyourcats.workers.dev/admin/scores?board=level1c&limit=50" -Headers @{ Authorization = "Bearer <ADMIN_TOKEN>" }
```

Hide an entry by ID:

```powershell
Invoke-RestMethod -Method DELETE -Uri "https://steamframeeyes-board.sorryaboutyourcats.workers.dev/admin/scores/<SCORE_ID>" -Headers @{ Authorization = "Bearer <ADMIN_TOKEN>" }
```

## Rotating Secrets

To rotate `ADMIN_TOKEN` or `IP_SALT`:

```powershell
npx --yes wrangler secret put ADMIN_TOKEN
```

If you rotate `CLIENT_KEY`, update `CLIENT_KEY` in `godot/scripts/racer/racer_board.gd` before building the itch.io release and re-run `npx --yes wrangler secret put CLIENT_KEY`.
