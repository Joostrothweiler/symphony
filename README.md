# Symphony

Symphony turns project work into isolated implementation runs so teams can steer outcomes instead
of supervising every coding session.

## TL;DR

- Watch a work queue (for example, Linear) for ready tasks.
- Launch one isolated implementation run per task.
- Return reviewer-ready proof (test results, PR feedback, and validation artifacts).
- Land changes safely after approval.

[![Symphony demo video preview](.github/media/symphony-demo-poster.jpg)](.github/media/symphony-demo.mp4)

In this [demo video](.github/media/symphony-demo.mp4), Symphony watches a Linear board, dispatches
one run per task, and returns proof of work such as CI status, PR feedback, and walkthrough
artifacts.

> [!WARNING]
> Symphony is an early engineering preview. Use it only in trusted environments.

## Running Symphony

### Requirements

TL;DR: Symphony works best in repositories that already have
[harness engineering](https://openai.com/index/harness-engineering/).

If your team already runs reliable automation for code changes, Symphony adds task-level
orchestration: intake from a work queue, tracked execution, and reviewer-ready output.

### Option 1. Build your own implementation

TL;DR: Use [SPEC.md](SPEC.md) as the source of truth for a custom implementation.

Use this path when you want full control over runtime behavior and integrations:

1. Read [SPEC.md](SPEC.md) end-to-end.
2. Implement the required orchestration behaviors in your language and stack.
3. Validate the implementation against the scenarios defined in the spec.

### Option 2. Use our experimental reference implementation

TL;DR: This is the fastest path to run Symphony today.

Check out [elixir/README.md](elixir/README.md) for setup and run instructions for the Elixir-based
reference implementation.

---

## License

This project is licensed under the [Apache License 2.0](LICENSE).
