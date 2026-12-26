# Working on GridLess

Read [the roadmap](ROADMAP.md), [coding standards](docs/coding-standards.md) and
[plugin architecture](docs/plugins.md) before changing code. These rules apply to the whole
repository. Keep the package dependency boundaries intact.

## Dependency rules

- Keep the canonical domain independent of plugins, dispatch, HTTP, persistence and CloudKit.
  It must compile and pass tests with zero plugins installed. Never switch on a vendor in core.
- Octopus and Tesla are ordinary plugins. Give each its own SwiftPM target and tests.
  Only the host composition root knows concrete plugins and registers them with the dispatcher.
- Use an opaque, stable plugin discriminator plus a configured source ID for provenance.
  Keep provider identifiers out of device types, physical quantities and unit definitions.
- The dispatcher owns schedules, concurrency limits, cancellation, retry timing, recovery and
  checkpoint coordination. Plugins independently implement supported pull, poll and watch
  operations. Delegate between command adapters only through CommandContext.invoke. Transport plugins never call peers, schedule a private polling loop or write to storage.
- Keep the CLI provider-neutral. Register commands, including directional samples, through CommandAPI. Keep analysis and ML replaceable. Discovery must never execute plugin code.
- Normalise at the plugin boundary. Preserve dimensions, time semantics, provenance and quality.
  Never sum overlapping reports of the same physical flow. See docs/plugins.md for examples.

## Event sourcing

- Only append domain facts. Never update, delete or replace history. Link corrections and
  reversals to the original. Test idempotence, rollback, replay and historical projections.
- Keep static definitions in Swift or versioned configuration. Persist the meaning and unit
  with every sample. Replay must work without a plugin, network, current clock or Keychain.
- Identify measurement points by device and channel. Distinguish cumulative registers, interval
  totals and instantaneous values. A reading is evidence, never an automatic ledger posting.
- Keep the sample to one UTC day. Explicit backfill may cover seven UK days. Limit each manual
  command to one meter and one page per week. Only explicit history batches may fetch up to four weekly pages with 30 seconds between them. Preserve the local cooldown and longer server deadlines.

## Working agreements

- Keep each change small and reviewable. Confirm significant irreversible decisions first.
  Preserve existing data through tested migrations. Record design changes in docs.
- Follow Swift API Design Guidelines, Swift 6 concurrency and the checked-in swift-format defaults.
  Write DocC comments on public APIs. Explain decisions and physical assumptions.
- Add behaviour tests with independently derived expectations. Reproduce defects before fixing.
  Run `make check` before handoff. Report failures or skipped checks accurately.
- Keep integrations read-only. Verify endpoints and costs against official documentation.
  Never wake vehicles or send equipment commands. Use synthetic fixtures and offline tests.
  Use GridLessCredentials for Keychain storage. Inject per-source lookups. Never pass secrets on the command line. Never commit or log credentials, household data or account IDs.
  Keep inference local and deterministic calculations in Swift.
- Update ROADMAP.md when milestones change. Distinguish implemented behaviour from proposals.
  Review the final diff for scope, privacy and compatibility.
