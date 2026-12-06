# Link library fixtures

The behaviour of recent links and favourites ([ADR 0014](../../../../docs/decisions/0014-recent-links-and-favorites.md)), tested on Android (`:core`) and iOS (`CastleKit`).

- Normalising keeps every other query parameter exactly as written (same text, same order); only the removed ones go, with their `&`.
- `normalize.json`: `{ input, output }`; `output: null` means the link is not kept.
- `operations.json`: each case starts from empty lists, applies `ops` in order, then checks `expect`. Times are Unix milliseconds supplied by the case. List contents compare by normalised URL in order; listed fields must match.

Operations:

| op | Fields | Effect |
|---|---|---|
| `visit` | `url`, `title?`, `at` | Records a visit (when remembering is on): add at the top or move to the top, `visits` +1, `lastVisitedAt = at`, title replaced only by a non-empty one. Recents beyond 100 drop from the bottom |
| `setRemember` | `on` | Turns recording on or off. Off keeps existing recents |
| `removeRecent` | `url` | Removes it if present |
| `clearRecents` | — | Empties recents |
| `favorite` | `url`, `title?`, `at` | Adds at the end if absent (title from the argument, else the recent's title, else the host); no change if present |
| `unfavorite` | `url` | Removes it if present |
| `rename` | `url`, `name` | Trims; empty restores the title the favourite was saved with (its page title); at most 200 characters (longer is cut) |
| `move` | `url`, `to` | Moves a favourite to index `to`, clamped |

`expect.recentsCount`, `expect.recentsFirst`, `expect.recentsLast`: size and ends of recents. `expect.recents` / `expect.favorites`: arrays of `{ url, title?, visits?, lastVisitedAt? }`. `expect.isFavorite`: map of url → boolean. `expect.error` is never used: invalid input (non-http links) is ignored without error.
