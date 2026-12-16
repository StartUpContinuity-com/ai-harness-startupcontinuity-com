# ai-harness.startupcontinuity.com

Landing page and agent install instructions for COS Kit, the shared local business
kit for DeepSeek, OpenCode, Claude, Codex and Gemini.

Static site deployed to Cloudflare Workers as worker `ai-harness-startupcontinuity-com`.

- Site source: `public/` (served as-is)
- Worker config: `wrangler.jsonc`
- Deploy: `npx wrangler deploy --config wrangler.jsonc` (needs a `wrangler login`)

Agent-facing entry points served from this site: `/llms.txt` (summary for AI
assistants) and `/install.txt` (plain-text install steps). Downloads resolve from the
GitHub releases of github.com/StartUpContinuity-com/cos-kit.
