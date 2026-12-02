# Bump Formula/z3store.rb via `brew bump-formula-pr` (TEO-1342).
# Runs under Nu 0.108.0 (pinned in .github/workflows/bump.yml).

const formula = "eugene3dotdev/tap/z3store"

def newer [a: string, b: string] {
  let x = ($a | split row "." | each { into int })
  let y = ($b | split row "." | each { into int })
  for i in 0..2 {
    if ($x | get $i) > ($y | get $i) { return true }
    if ($x | get $i) < ($y | get $i) { return false }
  }
  false
}

let bump_token = ($env.HOMEBREW_TAP_BUMP_TOKEN? | default "" | str trim)
if ($bump_token | is-empty) {
  error make {
    msg: "missing secret HOMEBREW_TAP_BUMP_TOKEN: configure a fine-grained PAT or GitHub App token on Eugene3dotdev/homebrew-tap with Contents: write and Pull requests: write"
  }
}

let repo = ($env.GITHUB_REPOSITORY? | default "" | str trim)
if ($repo | is-empty) {
  error make { msg: "missing GITHUB_REPOSITORY environment variable" }
}

with-env {
  GH_TOKEN: $bump_token
  HOMEBREW_GITHUB_API_TOKEN: $bump_token
} {
  let requested = match ($env.GITHUB_EVENT_NAME? | default "") {
    "repository_dispatch" => ($env.DISPATCH_TAG? | default "")
    "workflow_dispatch" => ($env.INPUT_TAG? | default "")
    _ => ""
  }
  let tag = if ($requested | is-empty) {
    let lc = (^brew livecheck --formula --json $formula | from json | first)
    $"v($lc.version.latest)"
  } else { $requested }

  # Stable tags only: rc tags must never reach the tap formula.
  let parsed = ($tag | parse --regex '^v(?<v>\d+\.\d+\.\d+)$')
  if ($parsed | is-empty) {
    error make { msg: $"refusing tag '($tag)': expected vX.Y.Z" }
  }
  let version = $parsed.0.v
  let claimed = ($env.DISPATCH_VERSION? | default "")
  if ($claimed | is-not-empty) and ($claimed != $version) {
    error make { msg: $"payload version ($claimed) does not match tag ($tag)" }
  }

  let current = (^brew info --json=v2 $formula | from json | get formulae.0.versions.stable)
  if not (newer $version $current) {
    print $"z3store ($current) is current; ($tag) is not newer"
    exit 0
  }

  # Homebrew 7.0.12 pushes `bump-<formula>-<version>` before opening the PR.
  # Skip when an open PR already exists (by head branch or title), and delete
  # any orphaned remote bump branch so a retry does not hit a non-fast-forward
  # push rejection.
  let branch = $"bump-z3store-($version)"

  let open_by_head = (
    ^gh pr list --repo $repo --state open --head $branch --json number
    | from json
  )
  if ($open_by_head | is-not-empty) {
    print $"bump PR for ($version) already open on branch ($branch): #($open_by_head.0.number)"
    exit 0
  }

  let open_by_title = (
    ^gh pr list --repo $repo --state open --search $"z3store ($version) in:title" --json number
    | from json
  )
  if ($open_by_title | is-not-empty) {
    print $"bump PR for ($version) already open: #($open_by_title.0.number)"
    exit 0
  }

  let exact_ref = $"refs/heads/($branch)"
  let existing_refs = (
    ^gh api $"repos/($repo)/git/matching-refs/heads/($branch)"
    | from json
    | where { |entry| ($entry.ref? | default "") == $exact_ref }
  )
  if ($existing_refs | is-not-empty) {
    print $"removing orphaned bump branch ($branch) with no open PR"
    ^gh api --method DELETE $"repos/($repo)/git/refs/heads/($branch)"
  }

  ^brew bump-formula-pr --no-browse --no-fork --version $version $formula
}
