// Support for several changelog entries in one commit. Extra Conventional
// Commit headers in the trailing paragraphs of a commit body each become
// their own entry (the same convention release-please uses):
//
//   feat(keyboard): add the keyboard extension
//
//   Prose about the change.
//
//   feat(keyboard): long-press keys for accents and symbols
//
//   fix(emoji): find flags by country code
//
// Shared by the semantic-release plugin (conventional-commits.mjs) and the
// in-app changelog generator (changelog.mjs), so the GitHub release notes and
// the app list the same entries. No dependencies, so the generator runs
// without `npm ci`.

const HEADER = /^(feat|fix|perf|revert|refactor|docs|test|build|ci|chore|style)(\([\w.-]+\))?!?: \S/;

export function expandCommits(commits) {
  return commits.flatMap((commit) => {
    const paragraphs = (commit.body ?? "").trim().split(/\n\s*\n/).filter(Boolean);
    const extras = [];
    while (paragraphs.length && HEADER.test(paragraphs.at(-1).trim())) {
      extras.unshift(paragraphs.pop().trim());
    }
    if (!extras.length) return [commit];
    const body = paragraphs.join("\n\n");
    return [
      { ...commit, body, message: body ? `${commit.subject}\n\n${body}` : commit.subject },
      ...extras.map((message) => {
        const [subject, ...rest] = message.split("\n");
        return { ...commit, subject, body: rest.join("\n"), message };
      }),
    ];
  });
}

const REVERT = /^(?:Revert|revert:)\s"?([\s\S]+?)"?\s*This reverts commit (\w+)\./i;

function revertOf(commit) {
  const match = `${commit.subject}\n\n${commit.body ?? ""}`.match(REVERT);
  return match && { header: match[1].trim(), hash: match[2] };
}

function reverts(revert, commit) {
  return revert.header === commit.subject.trim() && revert.hash.length >= 7 && commit.hash.startsWith(revert.hash);
}

/// Drops commits that are reverted in the same range, together with their
/// reverts (a revert of a revert brings the original back). Same pairing as
/// conventional-commits-filter, which the release notes use, but run before
/// expandCommits so a reverted multi-entry commit loses all of its entries.
/// `commits` must be newest first (git log order).
export function filterRevertedCommits(commits) {
  const result = [];
  const held = [];
  let pendingReverts = 0;
  for (const commit of commits) {
    const index = held.findIndex((h) => h.revert && reverts(h.revert, commit));
    if (index >= 0) {
      held.splice(index, 1);
      pendingReverts--;
      continue;
    }
    const revert = revertOf(commit);
    if (revert) {
      held.push({ commit, revert });
      pendingReverts++;
    } else if (pendingReverts > 0) {
      held.push({ commit });
    } else {
      result.push(...held.splice(0).map((h) => h.commit), commit);
    }
  }
  return [...result, ...held.map((h) => h.commit)];
}
