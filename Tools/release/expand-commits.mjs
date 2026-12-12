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
// in-app changelog generator (changelog.mjs). No dependencies, so the
// generator runs without `npm ci`.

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
