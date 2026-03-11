# Symphony Elixir Architecture

This document explains how the current Elixir implementation is assembled, how the main runtime
components interact, and where the system is designed to be extended.

The descriptions below are grounded in the modules under `elixir/lib/` today, not just the
language-agnostic [`SPEC.md`](../../SPEC.md).

## Runtime at a glance

```mermaid
flowchart TD
  CLI["CLI / Runtime boot<br/>SymphonyElixir.CLI"] --> APP["OTP application<br/>SymphonyElixir.Application"]
  WF["WORKFLOW.md"] --> WFS["Workflow + WorkflowStore"]
  WFS --> CFG["Config + Config.Schema"]
  CFG --> ORCH["Orchestrator"]
  APP --> WFS
  APP --> TS["Task.Supervisor"]
  APP --> ORCH
  APP --> HTTP["HttpServer / Phoenix Endpoint"]
  APP --> DASH["StatusDashboard"]

  ORCH --> TRACKER["Tracker behaviour"]
  TRACKER --> LADAPTER["Linear.Adapter"]
  LADAPTER --> LCLIENT["Linear.Client"]
  LCLIENT --> LINEAR["Linear GraphQL API"]

  ORCH --> SNAP["Runtime snapshot + refresh"]
  SNAP --> DASH
  SNAP --> HTTP

  ORCH --> RUNNER["AgentRunner"]
  RUNNER --> WS["Workspace"]
  WS --> FS["Per-issue workspace root<br/>hooks.after_create / before_run / after_run / before_remove"]
  RUNNER --> PROMPT["PromptBuilder"]
  PROMPT --> WFS

  RUNNER --> CODEX["Codex.AppServer"]
  CODEX --> APPSERVER["codex app-server subprocess"]
  CODEX --> DTOOL["Codex.DynamicTool"]
  DTOOL --> LCLIENT

  HTTP --> LIVE["DashboardLive"]
  HTTP --> API["ObservabilityApiController"]
  API --> PRES["Presenter"]
  PRES --> SNAP
```

## Main responsibilities

| Area | Primary modules | Responsibility |
| --- | --- | --- |
| Boot and supervision | `SymphonyElixir.CLI`, `SymphonyElixir.Application` | Resolve the workflow path, start the OTP app, and supervise the long-lived workers. |
| Workflow and typed config | `Workflow`, `WorkflowStore`, `Config`, `Config.Schema` | Load `WORKFLOW.md`, keep the last known good config, and expose typed runtime settings. |
| Coordination | `Orchestrator` | Own the polling loop, eligibility decisions, retry scheduling, runtime state, and reconciliation. |
| Tracker integration | `Tracker`, `Linear.Adapter`, `Linear.Client`, `Linear.Issue` | Fetch candidate issues, normalize tracker data, and perform tracker writes when the runtime itself needs them. |
| Workspace lifecycle | `Workspace`, `PathSafety` | Create isolated workspace directories, enforce path safety, and run lifecycle hooks around issue execution. |
| Agent execution | `AgentRunner`, `PromptBuilder`, `Codex.AppServer` | Build prompts, start Codex sessions, run turns, stream updates, and continue active work across turns. |
| In-session tools | `Codex.DynamicTool` | Expose client-side tools such as `linear_graphql` to the Codex app-server session. |
| Observability | `StatusDashboard`, `HttpServer`, `SymphonyElixirWeb.*`, `Presenter` | Project runtime state into the terminal dashboard, LiveView UI, and JSON API. |

## How the system starts

1. `SymphonyElixir.CLI` parses flags, resolves the `WORKFLOW.md` path, and stores runtime overrides
   such as logs root or server port.
2. `Application.ensure_all_started(:symphony_elixir)` starts the OTP application defined in
   `mix.exs`.
3. `SymphonyElixir.Application` starts the supervised children:
   - `Phoenix.PubSub`
   - `Task.Supervisor`
   - `WorkflowStore`
   - `Orchestrator`
   - `HttpServer`
   - `StatusDashboard`
4. `WorkflowStore` loads the current workflow and keeps polling the file so future config changes can
   apply without a process restart.
5. `Orchestrator` reads typed settings through `Config.settings!/0`, performs terminal workspace
   cleanup, and schedules the first poll tick immediately.
6. `HttpServer` optionally boots the Phoenix endpoint when `server.port` or `--port` is set.
7. `StatusDashboard` starts rendering a terminal-oriented snapshot if dashboard rendering is enabled.

The result is a single in-memory runtime that treats the orchestrator as the source of truth for
what is running, retrying, claimed, or complete.

## How a Linear issue becomes a Codex run

```mermaid
sequenceDiagram
  participant Linear as Linear API
  participant Orchestrator as Orchestrator
  participant Tracker as Linear.Adapter / Client
  participant Workspace as Workspace
  participant Agent as AgentRunner
  participant Prompt as PromptBuilder
  participant Codex as Codex.AppServer
  participant AppServer as codex app-server
  participant Dashboard as Dashboard/API

  Orchestrator->>Tracker: fetch_candidate_issues()
  Tracker->>Linear: GraphQL query for active project issues
  Linear-->>Tracker: issue payloads
  Tracker-->>Orchestrator: normalized Issue structs
  Orchestrator->>Workspace: create_for_issue(issue)
  Workspace->>Workspace: ensure directory + run after_create hook once
  Orchestrator->>Agent: start supervised issue task
  Agent->>Workspace: run_before_run_hook(...)
  Agent->>Prompt: build_prompt(issue)
  Prompt-->>Agent: rendered workflow prompt
  Agent->>Codex: start_session(workspace)
  Codex->>AppServer: initialize + thread/start
  Agent->>Codex: run_turn(prompt, issue)
  Codex->>AppServer: turn/start
  AppServer-->>Codex: events, usage, tool calls, turn result
  Codex-->>Orchestrator: codex_worker_update messages
  Orchestrator-->>Dashboard: notify_update()
  Codex->>Tracker: optional linear_graphql via DynamicTool
  Agent->>Workspace: run_after_run_hook(...)
  Orchestrator->>Tracker: refresh issue state for continuation/retry decisions
```

### Execution details

1. `Orchestrator.maybe_dispatch/1` pulls candidate issues through the `Tracker` boundary.
2. The tracker layer currently resolves to `Linear.Adapter`, which delegates reads to
   `Linear.Client` and normalizes responses into `Linear.Issue` structs.
3. The orchestrator chooses issues according to concurrency limits, claim state, and retry state.
4. Each selected issue gets an isolated workspace path derived from the issue identifier.
5. `AgentRunner` executes one issue at a time inside that workspace:
   - it runs workspace hooks,
   - builds a prompt from the issue plus `WORKFLOW.md`,
   - starts a Codex app-server session,
   - runs one or more turns until the issue leaves an active state or `agent.max_turns` is reached.
6. `Codex.AppServer` translates between Symphony's runtime and the JSON-RPC-like stdio protocol
   exposed by `codex app-server`.
7. As Codex emits events, the app-server client forwards structured updates back to the orchestrator,
   which updates token counters, last event metadata, and retry state.
8. When a turn ends normally and the issue is still active, `AgentRunner` starts a continuation turn
   with a shorter continuation prompt instead of rebuilding the entire session from scratch.
9. When a worker crashes, stalls, or exits abnormally, the orchestrator schedules a retry with
   exponential backoff.
10. When an issue moves to a terminal state, the orchestrator stops tracking it and cleans up the
    matching workspace.

## Observability model

The observability features are projections of orchestrator state. They do not own scheduling or
execution decisions.

- `StatusDashboard` renders a terminal UI for active sessions, retry pressure, token usage, and
  runtime health.
- `HttpServer` boots the Phoenix endpoint only when a port is configured.
- `DashboardLive` serves the browser dashboard at `/`.
- `ObservabilityApiController` serves the JSON API at `/api/v1/state`, `/api/v1/:issue_identifier`,
  and `/api/v1/refresh`.
- `Presenter` converts orchestrator snapshots into stable payloads for both the LiveView and API.
- `ObservabilityPubSub` lets the terminal dashboard and Phoenix surfaces react to orchestrator
  updates without duplicating runtime bookkeeping.

This split keeps the write path simple: only the orchestrator mutates runtime state, while the
dashboard and API stay read-mostly consumers.

## Extension points

### 1. Workflow policy and runtime tuning

The easiest extension point is `WORKFLOW.md`.

- Front matter is parsed by `Workflow` and typed by `Config.Schema`.
- Prompt body is rendered by `PromptBuilder` with strict variable/filter handling.
- Poll intervals, active states, concurrency limits, workspace hooks, Codex command, sandbox policy,
  and server settings can all be changed without editing the orchestrator itself.
- `WorkflowStore` reloads the file and preserves the last known good workflow when reloads fail.

Use this path when you want to change behavior for a repo deployment without adding code.

### 2. Tracker backends

`Tracker` is the adapter boundary for issue tracker reads and writes.

- The current implementation switches between `Linear.Adapter` and `Tracker.Memory`.
- A new backend should implement the `Tracker` callbacks and normalize external data into the same
  internal issue shape the orchestrator already expects.
- `Config.validate!/0` and `Tracker.adapter/0` are the narrow places where a new tracker kind would
  plug in.

Use this path when Symphony needs to orchestrate work from something other than Linear.

### 3. Workspace lifecycle hooks

`Workspace` is intentionally hook-driven.

- `after_create` bootstraps a fresh workspace once.
- `before_run` and `after_run` wrap every execution attempt.
- `before_remove` runs before a workspace is deleted.
- `PathSafety` and canonicalization checks keep hooks constrained to the configured workspace root.

Use this path when a repo needs cloning, dependency setup, cleanup, or per-run setup logic.

### 4. Client-side tools available to Codex

`Codex.DynamicTool` is the runtime-owned tool registry advertised during `thread/start`.

- Today it exposes `linear_graphql`.
- Adding another tool means extending `tool_specs/0`, validating the incoming arguments, and
  implementing the execution path in `execute/3`.
- Because tools run on the Symphony side of the session boundary, they can reuse local auth and
  services that are not directly accessible inside the Codex sandbox.

Use this path when the agent needs trusted capabilities that should not be reimplemented in the
prompt.

### 5. Observability outputs

The runtime already separates state collection from presentation.

- `Orchestrator.snapshot/2` and `request_refresh/1` expose the raw state used by observers.
- `Presenter` is the lowest-friction place to add or reshape API payloads.
- `StatusDashboard` is where terminal visualization changes belong.
- The Phoenix modules under `SymphonyElixirWeb` are the place to add routes, LiveView behavior, or
  static assets for the browser dashboard.

Use this path when operators need a different view of the same orchestration state.

## Design constraints worth keeping

- The orchestrator is the only place that should own dispatch, retry, and claim state.
- Per-issue workspace isolation is a core invariant; new features should not bypass `Workspace`.
- The app-server client is a transport boundary, not a policy engine. Policy should stay in
  `WORKFLOW.md`, typed config, or orchestrator decisions.
- Observability consumers should derive from snapshots instead of mutating runtime state directly.
- Tracker payloads should stay normalized before they reach orchestration logic.

Keeping those boundaries intact makes the implementation easier to reason about, test, and port to
other runtimes later.
