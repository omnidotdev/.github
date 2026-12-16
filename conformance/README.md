# Fleet conformance

`check.sh` holds what every Omni repo of a kind must share. The reusable PR
checks workflow runs it on every pull request as `checks / conformance`, so a
new or forgotten repo cannot quietly drift from the rest of the fleet.

| Rule | Applies to | What it asks |
|---|---|---|
| `seo/robots` | TanStack Start apps | `src/routes/robots[.]txt.ts` built with `createRobotsHandler` from `@omnidotdev/providers/seo` |
| `seo/sitemap` | TanStack Start apps open to search | `src/routes/sitemap[.]xml.ts` built with `createSitemapHandler` (skipped when robots sets `indexable: false`) |
| `seo/static-files` | TanStack Start apps | no `public/robots.txt` or `public/sitemap.xml` shadowing the routes |
| `seo/json-ld` | TanStack Start apps | the root route of a searchable site uses `jsonLdScript` (or says why not with `conformance-ignore: seo/json-ld`), and no source writes a raw `application/ld+json` script |
| `net/ssrf` | web apps and APIs | no hand-rolled private-address blacklist; fetch user-supplied URLs with `@omnidotdev/providers/net` |

`template-tanstack-start` passes every rule, so a repo started from it begins
conformant.

## Running it

One repo:

```sh
conformance/check.sh ~/projects/omni/blink-stack/services/blink-app
```

The whole local fleet:

```sh
cd ~/projects/omni
find . -maxdepth 4 -name .git -not -path '*/node_modules/*' | sed 's|/.git$||' |
  while read -r repo; do
    [ -f "$repo/package.json" ] || continue
    printf '%s: ' "$repo"; ~/projects/omni/.github/conformance/check.sh "$repo" | tail -1
  done
```

## Exceptions

A line that must break a rule on purpose carries a comment naming the rule
and why, for example `// conformance-ignore: net/ssrf (cluster CIDRs, not a
user-supplied URL)`. Comment lines themselves never count.

## Adding a rule

Add it to `check.sh` with a message that names the shared code to use, run it
across the fleet, and land the fixes before the rule merges, so no unrelated
pull request turns red on a rule it did not break.
