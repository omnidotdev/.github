#!/usr/bin/env bash
# Fleet conformance: things every Omni repo of a kind must share, checked in
# one place so a new or forgotten repo cannot drift from the rest.
#
# Run by the reusable PR checks workflow (`checks / conformance`) against the
# caller's checkout, and locally across the fleet:
#
#   conformance/check.sh <repo-dir>
#
# Each rule names the shared code to use instead. A line that must break a
# rule on purpose carries `conformance-ignore: <rule>` with the reason.
#
# Rules
#   seo/robots        web apps serve robots.txt from a route built with
#                     createRobotsHandler (@omnidotdev/providers/seo)
#   seo/sitemap       web apps that allow search serve /sitemap.xml with
#                     createSitemapHandler
#   seo/static-files  no public/robots.txt or public/sitemap.xml, which would
#                     shadow the routes and keep pointing at old domains
#   seo/json-ld       the root route of a searchable site describes it with
#                     jsonLdScript, and no source writes a raw
#                     application/ld+json script
#   net/ssrf          no hand-rolled private-address blacklist: fetch
#                     user-supplied URLs with @omnidotdev/providers/net
set -uo pipefail

REPO=${1:-.}
cd "$REPO" || exit 2

failures=0

fail() {
  local rule=$1 file=$2 message=$3
  failures=$((failures + 1))
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    echo "::error file=${file},title=${rule}::${message}"
  else
    echo "FAIL ${rule} ${file}: ${message}"
  fi
}

[ -f package.json ] || { echo "conformance: no package.json, nothing to check"; exit 0; }

has_dep() {
  grep -Eq "\"$1\"[[:space:]]*:" package.json
}

# Source files a rule reads: tracked or not, never generated or vendored
source_files() {
  find src -type f \( -name '*.ts' -o -name '*.tsx' \) \
    -not -path '*/node_modules/*' -not -path '*/generated/*' \
    -not -name '*.test.ts' -not -name '*.test.tsx' -not -name '*.spec.ts' \
    -not -name '*.gen.ts' -not -name 'routeTree.gen.ts' 2>/dev/null
}

# Lines matching a pattern, minus comments and lines opting out of the rule
offending_lines() {
  local rule=$1 pattern=$2 file=$3
  grep -nE "$pattern" "$file" 2>/dev/null |
    grep -vE '^[0-9]+:[[:space:]]*(//|/\*|\*)' |
    grep -v "conformance-ignore: ${rule}"
}

is_web_app=false
if has_dep "@tanstack/react-start" && [ -d src/routes ]; then
  is_web_app=true
fi

if $is_web_app; then
  robots="src/routes/robots[.]txt.ts"
  sitemap="src/routes/sitemap[.]xml.ts"
  root="src/routes/__root.tsx"

  if [ ! -f "$robots" ]; then
    fail seo/robots "$robots" "Serve robots.txt from this route with createRobotsHandler from @omnidotdev/providers/seo (see template-tanstack-start)"
  elif ! grep -q "createRobotsHandler" "$robots"; then
    fail seo/robots "$robots" "Build robots.txt with createRobotsHandler from @omnidotdev/providers/seo"
  fi

  # A site closed to search (`indexable: false`) has nothing to list
  if ! grep -Eq "indexable:[[:space:]]*false" "$robots" 2>/dev/null; then
    if [ ! -f "$sitemap" ]; then
      fail seo/sitemap "$sitemap" "Serve /sitemap.xml from this route with createSitemapHandler from @omnidotdev/providers/seo, or set indexable: false in robots.txt for a site search should skip"
    elif ! grep -q "createSitemapHandler" "$sitemap"; then
      fail seo/sitemap "$sitemap" "Build the sitemap with createSitemapHandler from @omnidotdev/providers/seo"
    fi
  fi

  for static in public/robots.txt public/sitemap.xml; do
    if [ -f "$static" ]; then
      fail seo/static-files "$static" "Delete it: the route serves this file, built from the app's configured origin"
    fi
  done

  # A site closed to search has no one to describe itself to, and a root route
  # that cannot describe the site yet says why with the ignore marker
  if [ -f "$root" ] && ! grep -q "jsonLdScript(" "$root" &&
    ! grep -Eq "indexable:[[:space:]]*false" "$robots" 2>/dev/null &&
    ! grep -q "conformance-ignore: seo/json-ld" "$root"; then
    fail seo/json-ld "$root" "Describe the site in head() scripts with jsonLdScript(webSiteJsonLd(...)) from @omnidotdev/providers/seo"
  fi

  while IFS= read -r file; do
    while IFS= read -r line; do
      fail seo/json-ld "$file" "line ${line%%:*}: write JSON-LD with jsonLdScript from @omnidotdev/providers/seo, which escapes it for an inline script"
    done < <(offending_lines seo/json-ld '["'\'']application/ld\+json["'\'']' "$file")
  done < <(source_files)
fi

# Services that fetch on a user's behalf: web apps and APIs. The shared guard
# lives in providers itself
is_service=false
if $is_web_app || has_dep "elysia" || has_dep "hono"; then
  is_service=true
fi
if $is_service && [ -d src ] && ! grep -q '"name": "@omnidotdev/providers"' package.json; then
  while IFS= read -r file; do
    while IFS= read -r line; do
      fail net/ssrf "$file" "line ${line%%:*}: a hand-rolled private-address check; fetch user-supplied URLs with safeFetch from @omnidotdev/providers/net"
    done < <(offending_lines net/ssrf '169\.254\.|100\.64\.|\bfc00::|\bfe80::' "$file")
  done < <(source_files)
fi

if [ "$failures" -gt 0 ]; then
  echo "conformance: ${failures} problem(s)"
  exit 1
fi

echo "conformance: ok"
