---
name: agent-swarm
description: Design, decompose, orchestrate, and review AI coding agent swarms — multi-agent parallel programming architecture, orchestrator and subagent prompts, DAG task graphs, git-worktree isolation, and handoff protocols. Use when the user mentions an agent swarm, parallel multi-agent development, concurrent Claude Code or Codex runs, main-controller / subagent dispatch, DAG task decomposition, worktree concurrency isolation, or handoff contracts — or when a complex coding task needs a plan for executing it across several agents at once.
---

# Agent Swarm

Decompose a complex software task into a high-concurrency, low-conflict AI coding agent swarm workflow: convert token throughput into shorter end-to-end wall-clock time, while preventing merge disasters and orchestrator context rot.

> **Output language:** answer and write artifacts in the user's own language (match their messages, not the repo's history).

## When to Use

- A complex feature, large refactor, global migration, or gnarly debugging effort needs to be split into a multi-agent task graph (DAG)
- Writing orchestrator and subagent prompts for Claude Code, Codex, or a custom coding agent
- Designing a multi-agent communication protocol (dispatch cards, early-stop handoff files, shared blackboard, convergence summaries)
- Reviewing an existing multi-agent coding setup for concurrency bottlenecks, conflict risk, or wasted tokens

## Steps

Follow the **Pre-Fork → Map → Monitor → Reduce** four-phase loop, and output either an orchestration plan or the actual dispatch instructions.

### 1. Topology and upfront contracts (Pre-Fork)

1. Identify serial coupling boundaries: review task dependencies and mark only context-independent nodes with no read/write conflicts as parallel branches. Strict causal chains stay single-node and serial — synchronization overhead otherwise eats the gains of concurrency.

2. Freeze cross-module contracts first (contract-first): before dispatching, the orchestrator spends a little serial time writing the shared boundary definitions to disk (TypeScript interfaces, Protobuf/OpenAPI schemas, database table structures, or empty stub files), manufacturing the conflict-free conditions concurrency requires.

3. Calibrate task granularity to bandwidth: make sure each task's payoff clearly exceeds the dispatch assembly and handoff communication cost. No one-line micro-tasks; no monoliths that overflow a single node's context budget.

### 2. Scheduling and environment isolation (Map)

1. Read/write separation with sandboxed isolation:
   - Read-only subagents (global search, architecture research, call-chain analysis): many may share one read-only snapshot of the codebase at high concurrency.
   - Write/execute subagents (editing code, installing dependencies, running tests, starting services): give each node its own physical environment (prefer an independent git worktree, an isolated container, or isolated test ports). Never let two nodes write into the same working directory concurrently.

2. Balance load along the critical path: split branches by estimated reasoning and test time so one slow node doesn't drag the whole convergence (the bucket effect). Set a hard global concurrency ceiling to avoid rate limits, and hard-code a maximum recursion depth (default `max_depth = 2` or `3`) to prevent unbounded fan-out.

3. Route heterogeneous compute: send global DAG planning, contract design, and deadlock arbitration to a high-reasoning flagship model; send repository traversal, boilerplate, lint/typecheck fixes, and routine unit tests to a high-throughput low-latency model.

4. Enable competitive speculative dispatch when it pays: for particularly uncertain but objectively verifiable blockers (a weird concurrency bug, core algorithm optimization), dispatch 2–3 subagents holding different technical hypotheses and let the automated test suite or benchmark referee. Keep the winner; early-stop and discard the rest.

### 3. Non-blocking orchestration loop (Monitor)

Once dispatch is done, the orchestrator must not sit idle — keep patrolling:

- Watch load balance and early-stop/re-dispatch: identify nodes drifting off goal, stuck in loops, or badly behind. Issue an early-stop, require them to stop coding and emit a handoff file, then re-plan.

- Inject incremental instructions and defuse cross-cutting conflicts: feed active nodes new constraints as global state changes; the moment two nodes touch the same shared module or duplicate work, step in and redraw the boundary.

- Maintain a global pitfalls blackboard: keep an append-only, read-only-to-others shared file (e.g. `.swarm/discoveries.md`) that collects environment constraints and undocumented interface gotchas any node trips over. The orchestrator distills and broadcasts them to the other active nodes.

- Push peripheral work and re-examine from first principles: use the waiting window to write integration acceptance scripts or update docs, and periodically step out of local implementation to re-judge the plan from the user's perspective, first principles, and engineering best practice — so the swarm doesn't converge on a local optimum.

### 4. Context discipline and convergence (Reduce)

1. Shift verification left and circuit-break upward: every write-type subagent must, before exiting, pass compilation, lint/typecheck, and its relevant unit tests inside its own sandbox. Cap self-repair rounds (default 3 consecutive failures); on breach, trip the breaker immediately, suspend the node, and report a compact diagnosis — never let one node burn tokens in a local loop.

2. Compress return values (context firewall): follow "narrow input, wide execution, extremely narrow output." Subagents must never dump raw search output, long stack traces, or reasoning back to the orchestrator. Detailed logs stay on disk; the return value is strictly the structured summary:

```markdown
## Subagent Summary Artifact
- **Task ID & Worktree**: `<task-id>` (`<worktree-path / branch>`)
- **Modified Files**: list only added/modified paths with a one-line responsibility note each
- **Key Decisions**: implementation trade-offs that deviate from the expected default (None if empty)
- **Verification Gate**: Build [PASS/FAIL] | Lint/Types [PASS/FAIL] | Tests [X/Y passed]
- **Residual Risks / Handoff**: boundary issues the orchestrator or other branches must know (≤100 words)
```
