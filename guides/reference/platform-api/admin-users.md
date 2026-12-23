# Platform API Admin Users

Status: live Platform API resource.

Administration is Human-owned. These endpoints let an active Human owner or
administrator inspect per-user aggregate model usage, set or clear independent
per-user cost limits (`monthly` or `total`), and remove members. For browser
management, open **Administration → Users** or **Administration → Usage**.

## Routes

```http
GET /api/v1/admin/users
GET /api/v1/admin/users/{public_id}
PUT /api/v1/admin/users/{user_public_id}/cost_limit
POST /api/v1/admin/users/{user_public_id}/removal
```

## List Human users and usage

### Endpoint

```http
GET /api/v1/admin/users
```

Returns Human members in keyset order (`limit`, `after`), including each
account's aggregate consumption (covering the Human and all Agents they
steward) for the current UTC calendar month, last 7 days, and all-time total,
alongside their configured `cost_limit` and `cost_limit_period`
(`monthly | total`). Conversation content is never exposed.

## Read a Human user and usage

### Endpoint

```http
GET /api/v1/admin/users/{public_id}
```

Returns `{ "user": { public_id, kind, handle, display_name, email, role, status, cost_limit, cost_limit_period, cost_limit_reached, usage, created_at } }`.

## Update a Human user's cost limit

### Endpoint

```http
PUT /api/v1/admin/users/{user_public_id}/cost_limit
```

Sets or clears the user's independent spend ceiling:

```json
{
  "cost_limit": {
    "amount": "50.0",
    "period": "monthly"
  }
}
```

Pass `"amount": null` to clear the limit (`unlimited`). `period` accepts
`"monthly"` (resets automatically at `00:00 UTC` on the first of each month) or
`"total"` (cumulative lifetime cap). Only the Account `owner` can modify the
owner's own cost limit (`403 installation_owner_protected` otherwise). Setting a
non-null amount before configuring the Account cost unit returns
`422 cost_unit_unconfigured`.

## Remove a member

### Endpoint

```http
POST /api/v1/admin/users/{user_public_id}/removal
```

`{user_public_id}` is the target member's UUIDv7 public id. The target may be a
Human or Agent User in the authenticated Human's Account; the synthetic
system User is never reachable. Note: typed SDK resources intentionally omit
this administrative removal endpoint (`cmctl` owns it).

### Authentication

Accepts an API-kind Session bearer (`sk-cybros-session-v1-*`) or a Human
platform-plane AccessToken. The authenticated principal must be a live Human
`owner` or `admin`. Agent members, executor/task credentials, member-plane
tokens, and demoted platform-token bearers are `401`; unsafe requests never
fall back to a browser cookie.

### Status mapping

| Condition | HTTP |
| --- | --- |
| removed | `200` with `{"user": {public_id, kind, role, status, display_name}}` |
| non-Human, executor, member-plane, or demoted bearer | `401 unauthorized` |
| authenticated Human without a live owner/admin role | `403 administrator_required` |
| non-owner administrator targets themself | `403 user_not_administrable` |
| another administrator targets the Account owner | `403 installation_owner_protected` |
| Account owner targets themself | `409 installation_owner` |
| target still owns a non-tombstoned Workspace | `409 workspace_ownership_transfer_required` |
| removal would strand administration | `409 last_active_admin` |
| target already removed | `409 user_not_active` |
| target outside the scoped Account | `404 not_found` |

The command takes no `Idempotency-Key`: it is a state-based lifecycle command
whose typed outcomes define retry behavior.
