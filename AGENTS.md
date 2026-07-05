# AGENTS.md

Guidance for contributing to the PetPocketbook Scheduler. Read this once before touching code; it explains the conventions the repo already follows so you don't reinvent them.

For *what* to build, see [`README.md`](README.md) — this file covers *how*.

## Overview

A Rails 7 API + React 19 SPA in one repo. In production the Rails app serves the built SPA out of `backend/public/frontend/` — one image, one origin. Postgres is the datastore. Schedules are seeded on cache miss from the PetPocketbook upstream API and then persisted locally.

- Backend: Rails 7.0.10, Ruby 3.1.2, `api_only = true` (see `backend/config/application.rb`).
- Frontend: React 19, Vite 8, plain JavaScript, TanStack Query for server state, `@dnd-kit` for drag-and-drop.
- Deploy: Dockerfile builds SPA in a node stage, copies into a Rails stage, Puma serves both. `render.yaml` targets Render.

## Getting started

Two supported workflows:

**Docker (matches production).**

```bash
docker compose up --build
# → http://localhost:3000
```

**Local dev (hot reload for both sides).**

```bash
npm install                # root; installs `concurrently`
npm run dev                # runs Rails on :3000 and Vite on :5173 concurrently
# → http://localhost:5173  (Vite proxies /api and /images to Rails)
```

Postgres must be reachable at `DATABASE_URL` (docker-compose provisions `postgres:16-alpine`; locally, point at your own).

### Required env vars

| Var | Purpose | Default |
| --- | --- | --- |
| `DATABASE_URL` | Postgres connection string | — |
| `SECRET_KEY_BASE` | Rails secret | dev-only placeholder in `docker-compose.yml` |
| `PETPOCKETBOOK_API_KEY` | Upstream API key | hard-coded fallback in `PetPocketbook::Client::DEFAULT_API_KEY` |
| `CORS_ORIGIN` | Allowed browser origin | `http://localhost:5173` |

The Docker healthcheck hits `GET /api/schedule?date=2026-01-01` — a fast way to sanity-check the stack.

## Repository layout

```
├── backend/                  Rails API (Ruby 3.1.2)
│   ├── app/
│   │   ├── controllers/api/  API endpoints — everything under Api:: namespace
│   │   ├── models/           Schedule, Appointment (ActiveRecord)
│   │   └── services/         Domain services + PetPocketbook::Client
│   ├── config/routes.rb      /api/* scope + SPA catch-all
│   └── public/frontend/      BUILD ARTIFACT — Rails serves the SPA from here
├── frontend/                 React SPA (Vite)
│   └── src/
│       ├── api.js            fetch wrapper + `handle(res)` helper
│       ├── components/       Presentational + drop-target components
│       ├── hooks/            useScheduleMutation, useIsMobile
│       └── lib/              Time helpers
├── bin/                      dev + docker + render build scripts
├── docker-compose.yml        Local Docker: postgres + web
├── Dockerfile                Multi-stage: node builds SPA → ruby serves
├── render.yaml               Render deployment
└── package.json              Dev-only orchestrator using `concurrently`
```

## Key patterns to preserve

These are the four conventions worth extra care — new code should extend them, not sidestep them.

1. **`useScheduleMutation` is the mutation contract.** Every server write goes through this hook (see `frontend/src/hooks/useScheduleMutation.js`). It handles cancel-in-flight, snapshot/rollback, cache write on success, and toast feedback. Do not call `useMutation` + `queryClient.setQueryData` directly.
2. **Two-lane error strategy.** Validation returns strings (`ScheduleAppointmentValidator.error_message` — pure, no raises); upstream/domain failures raise subclasses of `StandardError` carrying an HTTP `status` (see `PetPocketbook::Client::UpstreamError`).
3. **Wire / storage / response triad.** Value-shaped models expose `.from_upstream(raw)`, `.from_storage(row)`, and `#to_h`. The upstream JSON shape, the DB row shape, and the API response shape are three different things — keep them separated (see `backend/app/models/appointment.rb`).
4. **Injectable collaborators.** Service objects that talk to the outside world take their client as a keyword arg (`ScheduleSeeder.new(date:, client: PetPocketbook::Client.new)`). This is the seam that makes tests trivial — use it for any new service that hits I/O.

## Backend guidelines

### Controllers

Every action follows the same shape (see `backend/app/controllers/api/schedules_controller.rb`):

```ruby
def show
  date = required_date_param        # private helper; returns nil AND renders on invalid
  return unless date

  schedule = Schedule.find_for_date(date)
  schedule ||= ScheduleSeeder.new(date: date).call

  render json: schedule_payload(schedule)
rescue PetPocketbook::Client::UpstreamError => e
  render json: { error: e.message }, status: e.status
end
```

- Parse and validate params via a **private helper that renders on failure and returns `nil`**. Callers early-return.
- Render success via a private `*_payload(record)` helper — keeps controllers thin and lets tests assert the exact shape.
- `rescue` for **specific** domain errors on the specific action, not a global handler. New rescuable errors should mirror `UpstreamError`: subclass `StandardError`, expose a `status` reader, and let the controller lift it into the JSON body.

### Services

Two shapes are already in use — pick the one that matches:

- **Instance with injected collaborators** for anything with I/O:
  ```ruby
  ScheduleSeeder.new(date: date, client: PetPocketbook::Client.new).call
  ```
  Pass collaborators via keyword args with sensible defaults. Test seams for free.

- **Pure class method** for anything without side effects:
  ```ruby
  ScheduleAppointmentValidator.error_message(appointments) # → String | nil
  ```
  Return values, not exceptions. Fail fast, table-driven — see the class for the pattern.

Services live in `backend/app/services/` and are autoloaded (see `backend/config/application.rb`).

### Models

`Appointment` and `Schedule` are ActiveRecord classes but expose a value-object-ish surface:

- Class methods `.from_upstream(raw)` and `.from_storage(row)` build a record without persisting.
- Instance method `#to_h` produces the API response shape.
- The DB column names (`external_id`, `pet_name`, `pet_type`) do not have to match the API keys (`id`, `pet.name`, `pet.type`) — the triad translates.

New value models should follow the same triad. Cascades use `dependent: :destroy` (see `Schedule.has_many :appointments`). Unique indexes on `schedules.date` and `appointments.external_id` are load-bearing — do not remove without a replacement guard.

### Params & payloads

Nested payloads use `to_unsafe_h` + `deep_stringify_keys` (see `appointments_from_params`) — this is intentional. Strong params doesn't do nested arrays of hashes well, and **the validator is the guard**. Any new nested endpoint MUST run its payload through a validator (`ScheduleAppointmentValidator`-style) before touching the DB.

### Routes

All API endpoints live under `scope :api` in `backend/config/routes.rb`. The `get "*path"` catch-all serves the SPA when `backend/public/frontend/index.html` exists — do not add non-`/api` routes above the catch-all without excluding them from the constraint.

### Performance notes

- `schedule.appointments.map(&:to_h)` is the response shape. If `Appointment` grows an association, add `.includes(...)` on the query to avoid N+1s.
- Persistence *is* the cache — a hit on `Schedule.find_for_date` avoids the upstream call entirely. Don't add a second cache layer unless you have a measurement to justify it.
- Unique indexes cover the two hot lookup paths; check `db/schema.rb` before adding new ones.

### Security notes

- **Never log `PETPOCKETBOOK_API_KEY`.** Prefer `ENV.fetch("PETPOCKETBOOK_API_KEY", DEFAULT_API_KEY)` — the fallback exists for the take-home only; treat production as `ENV.fetch("PETPOCKETBOOK_API_KEY")` (no default).
- `rack-cors` origins come from `CORS_ORIGIN`. Audit the config before allowing a new frontend origin.
- `to_unsafe_h` is safe *because* the validator gates every write. Skip the validator and you've defeated the safety.
- No auth today. If you add it, do it in a `before_action` on `ApplicationController` and confirm the SPA-serving catch-all doesn't get gated.

## Frontend guidelines

### Server state — TanStack Query only

No Redux, no Context for server data, no manual fetch effects. Query keys go through the shared factory:

```js
import { scheduleKey } from './hooks/useScheduleMutation.js';
useQuery({ queryKey: scheduleKey(isoDate), queryFn: () => getSchedule(isoDate) });
```

Global defaults live in `frontend/src/main.jsx`: `staleTime: 30_000`, `retry: 1`, `refetchOnWindowFocus: false`. Preserve them unless you have a specific reason to override per query.

### Mutations must use `useScheduleMutation`

The hook is the mutation contract. Callers supply four things:

```js
const moveMutation = useScheduleMutation({
  isoDate,
  mutationFn:     (date, vars) => saveSchedule(date, vars.next),
  applyOptimistic: (current, vars) => vars.next,
  successMessage: ({ moved })   => `${moved.pet.name} moved to ${moved.time}`,
  errorMessage:   (err, { moved }) =>
    `Couldn't move ${moved?.pet?.name ?? 'appointment'}: ${err.message}`,
});
```

The hook handles: `cancelQueries` before mutating, snapshot the previous cache, apply the optimistic update, roll back on error, write the server response on success, and fire the toast. Do **not** hand-roll `useMutation` + `queryClient.setQueryData` — extend the hook if you need new behavior. See `frontend/src/App.jsx` for the canonical `moveMutation` and `deleteMutation` calls.

### API client

`frontend/src/api.js` is the only module that talks to the backend. Every request goes through `handle(res)`, which reads `body.error` on non-2xx and falls back to `HTTP {status}`. Add new endpoints as sibling `async` functions there — do not `fetch` from components or hooks directly. `encodeURIComponent` all path segments and query values (already done for `date` and `appointmentId`).

### Drag-and-drop

`@dnd-kit/core` with three sensors (see `App.jsx`):

```js
useSensors(
  useSensor(PointerSensor,  { activationConstraint: { distance: 5 } }),
  useSensor(TouchSensor,    { activationConstraint: { delay: 150, tolerance: 8 } }),
  useSensor(KeyboardSensor),
);
```

The 5px / 150ms / 8px thresholds are tuned for touch parity — don't tweak without testing on a real touch device. Drop targets encode their identity in `over.id` (e.g. `'trash'` or an ISO time string); handle new targets in `handleDragEnd` the same way.

### Styling

Plain CSS in `frontend/src/styles.css` using `:root` CSS custom properties (`--accent`, `--danger`, `--bg`, …). No Tailwind, no CSS-in-JS, no CSS modules. If you need a new color or spacing token, add it as a custom property so it's themable.

### Language & component style

JavaScript, not TypeScript. Functional components + hooks only. Component files are `.jsx`. Colocate a component's small helpers in the same file; promote to `lib/` only when reused.

### Vite build contract

`frontend/vite.config.js` sets `base: '/frontend/'` in production so all bundle asset URLs resolve under the Rails static path. The root `npm run build` produces `frontend/dist/` and copies it into `backend/public/frontend/`. Do not change either side of that contract without updating the other and the catch-all route in `backend/config/routes.rb`.

### Performance notes

- Optimistic updates from `useScheduleMutation` are the whole hot-path story — the UI updates before the server responds and rolls back on failure. Preserve this for any new mutation.
- Query cache TTL is 30s. If a new query surfaces stale data during real use, extend the mutation to `queryClient.setQueryData` the fresh response (which is what `useScheduleMutation` already does on success).

### Security notes

- All rendered strings go through JSX — safe by default. **No `dangerouslySetInnerHTML` in this codebase.** Keep it that way.
- `encodeURIComponent` every path segment and query value in `api.js`.
- No secrets belong in the frontend bundle. The upstream API key is server-side only.

## Backend testing (RSpec)

RSpec is wired up. Current coverage: `PetPocketbook::Client#fetch_schedule` and `Appointment.from_upstream`. Everything else is still aspirational — add specs as you implement each task.

### Running

```bash
cd backend
bundle exec rspec                                 # whole suite
bundle exec rspec spec/services/pet_pocketbook    # a subtree
bundle exec rspec spec/models/appointment_spec.rb:12  # a single line
```

If your Postgres isn't reachable at `postgres:postgres@localhost:5432/petpocketbook_test`, override with `DATABASE_TEST_URL`, e.g. `DATABASE_TEST_URL="postgres:///petpocketbook_test?host=/tmp&user=$USER"`. The unit specs currently in the tree don't hit the DB, but `rails_helper` calls `maintain_test_schema!` and needs a connection.

### Layout

```
backend/spec/
├── .rspec              # --require spec_helper, --format documentation, --color
├── spec_helper.rb      # RSpec-only config; loaded by every spec
├── rails_helper.rb     # Rails + WebMock config; require this to touch AR/routes
├── support/            # Auto-required from rails_helper (helpers, matchers)
├── models/             # Model specs (`type: :model` inferred from path)
├── services/           # Service specs; mirror app/services/ tree
└── requests/           # Request specs (aspirational — none yet)
```

Spec files mirror the source path: `app/services/pet_pocketbook/client.rb` → `spec/services/pet_pocketbook/client_spec.rb`. RSpec's `infer_spec_type_from_file_location!` picks the type from the path.

### Idioms — the shape every spec should follow

```ruby
require "rails_helper"

RSpec.describe PetPocketbook::Client do
  subject(:client) { described_class.new }         # give the SUT a name

  let(:upstream_url) { described_class::UPSTREAM_URL }  # lazy, memoized per example

  describe "#fetch_schedule" do                    # method under test
    context "when the upstream returns a valid schedule" do  # a specific state
      before do
        stub_request(:get, upstream_url)
          .with(query: hash_including(:api_key))
          .to_return(status: 200, body: '{"appointments":[]}',
                     headers: { "Content-Type" => "application/json" })
      end

      it "returns an array" do                     # one assertion per behavior
        expect(client.fetch_schedule).to eq([])
      end
    end

    context "when the upstream returns 500" do
      before { stub_request(:get, upstream_url).to_return(status: 500) }

      it "raises UpstreamError with status 502" do
        expect { client.fetch_schedule }
          .to raise_error(described_class::UpstreamError) do |e|
            expect(e.status).to eq(502)
          end
      end
    end
  end
end
```

Conventions:

- `describe` names a class or method (`described_class`, `".class_method"`, `"#instance_method"`).
- `context` names a state or precondition ("when …", "with …", "without …").
- `it` describes an observable behavior in one line. Prefer many small `it`s over one big one.
- `subject(:name) { … }` for the system under test; `let(:name) { … }` for supporting values. Both are lazy and memoized per example.
- `before` for setup that runs before each example. `before(:all)` only when you understand the transactional-fixture implications.
- Assertions use `expect(actual).to matcher(expected)`. Common matchers: `eq`, `be`, `be_a`, `be_new_record`, `include`, `match`, `have_attributes`, `all`, `raise_error`.
- For raised errors: `expect { … }.to raise_error(Klass, /msg regex/)` — or a block form as above to inspect the exception.
- Mocking: `allow(obj).to receive(:method).and_return(value)`. Verify with `expect(obj).to have_received(:method)`. Prefer `instance_double(Klass)` over bare doubles so mistyped method names fail loudly (`verify_partial_doubles = true` is set).
- HTTP: **always** use WebMock — `WebMock.disable_net_connect!(allow_localhost: true)` is on. Real requests to the PetPocketbook API will fail the suite. Match with `stub_request(:verb, url).with(query: …).to_return(…)` and assert with `a_request(:verb, url).with(…).to have_been_made`.
- Randomization is on (`config.order = :random`). Don't rely on ordering between examples.

### What to test where

- **Pure functions / value builders** (e.g., `Appointment.from_upstream`, `ScheduleAppointmentValidator.error_message`) — table-driven `it` blocks with a range of raw inputs. No DB, no HTTP.
- **Services with I/O** (e.g., `PetPocketbook::Client`, `ScheduleSeeder`) — inject a fake collaborator or stub HTTP. Do not hit the real upstream.
- **Models** — associations, validations, and any custom `.from_*` / `#to_h` methods. Keep DB writes minimal; prefer `new_record?` assertions when the behavior doesn't require persistence.
- **Controllers** — request specs (`type: :request`) that hit real routes and assert `response.status`, `response.parsed_body`. Cover the 4xx/5xx paths (`UpstreamError` → 502, validator failure → 400, missing date → 400) as much as the happy path.

## Frontend testing (aspirational)

**Vitest + React Testing Library + MSW.** No suite yet.
- Start with `useScheduleMutation`: assert optimistic apply, rollback on error, and cache write on success.
- Then component tests for the drag-and-drop drop targets using `@dnd-kit`'s testing utilities.

Add the run command to root `package.json` (`npm test`) and to CI when CI lands.

## Linting & formatting (aspirational)

Not configured yet. Recommended:

- **Backend:** `rubocop` + `rubocop-rails` (add `rubocop-rspec` once specs land). Wire as `bundle exec rubocop`.
- **Frontend:** ESLint (`eslint-plugin-react`, `eslint-plugin-react-hooks`) + Prettier. Wire as `npm run lint` from the root package.

## Known incomplete / buggy code

Do **not** cargo-cult from these — they are stubs or known bugs from the README task list:

- `Api::SchedulesController#update` currently writes to `Date.current`, ignoring the viewed date — this is **task 5**, the persistence bug.
- `Api::SchedulesController#destroy` returns `501 Not Implemented` — **task 3**.
- `ScheduleSeeder#call` — **task 2**.
- `Schedule#replace_appointments`, `Schedule#appointment_records` — **task 4**.
- `Appointment.from_storage`, `Appointment#to_h` — remainder of **task 4**.

See the task table in [`README.md`](README.md#heres-what-you-need-to-do) for scope.

## Pull request conventions

- One branch off `main` per task grouping. Push a PR when the branch runs end-to-end (schedule load, drag-to-move persists, delete works after page reload — the README's hint).
- Commit messages: imperative mood, one logical change per commit.
- No CI enforcement today — verify locally: `docker compose up --build` boots, the UI reloads a schedule after a drag, delete removes appointments across a reload.

### PR body must include an AI disclosure

Per [`README.md`](README.md#first-an-ai-usage-disclosure), every PR description must document:

- Which tools you used (IDE-integrated vs. browser/app-based).
- How you used them (plan/ask/agent modes; debugging vs. implementation).
- What you implemented yourself vs. AI-assisted, and the rough percentage.
- Chat transcripts or prompts committed to the branch.

Suggested PR sections: **Summary / Approach / Trade-offs / Testing done / AI disclosure**.
