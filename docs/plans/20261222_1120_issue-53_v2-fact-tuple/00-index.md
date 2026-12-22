# v2 fact tuple adoption (#53) — Index

**Issue:** docs/issues/53.md

Sub-plans (execution order):

- [x] 01-spec-vendor — vendor the 2.0.0 OpenAPI snapshot from 4sp1/vipo-go and regenerate the API client
- [x] 02-fact-tuple — `FactTuple`/`TimerStatus` domain model + API↔domain mapper, round-trip tested

Concurrent-eligible batches: none — `02` imports generated `TimerState`/`TimerStatus`, so it strictly follows `01`.

Why this order and split: the domain work in `02` cannot compile before the regenerated client exists; the vendor step (`01`) is the only task with tooling prerequisites (openapi-generator + JDK). Each sub-plan is its own reviewable unit.
